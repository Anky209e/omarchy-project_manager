#!/bin/bash

# Omarchy Project Manager helper.
#
# Scans configured root folders for git repositories, gathers git metadata for
# both discovered repos and explicitly configured projects, and reports which
# external commands are available. Emits a single JSON object on stdout:
#
#   { "projects": [ { "name", "path", "godot": bool, "types": [...],
#                     "tasks": [ {name,command,requires} ],
#                     "git": {branch,dirty,ahead,behind,remote}|null } ],
#     "availableCommands": [ ... ] }
#
# usage:
#   project-manager.sh scan [--depth N] [--exclude a,b,c] \
#     [--root DIR]... [--editor-command CMD]... [-- PROJECT_PATH...]

set -uo pipefail

MAX_MANIFEST_BYTES=65536
MAX_TASK_NAME_LEN=128
MAX_TASKS_PER_PROJECT=24
MAX_PROJECTS=500
MAX_OUTPUT_BYTES=2097152

depth=3
exclude_csv="node_modules,.git,.venv,venv,__pycache__,dist,build,target,vendor,.cache,.next,.turbo,coverage"
roots=()
editors=()
explicit=()

while (($#)); do
  case "$1" in
  --depth)
    depth="${2:-3}"
    shift 2
    ;;
  --exclude)
    exclude_csv="${2:-}"
    shift 2
    ;;
  --root)
    roots+=("${2:-}")
    shift 2
    ;;
  --editor-command)
    editors+=("${2:-}")
    shift 2
    ;;
  --)
    shift
    explicit=("$@")
    break
    ;;
  *) shift ;;
  esac
done

# A non-numeric depth would make `find` bail; fall back to the default.
[[ $depth =~ ^[0-9]+$ ]] || depth=3

# Discovery should use the project directory and its own Git metadata.
while IFS= read -r variable; do
  [[ $variable == GIT_* ]] && unset "$variable"
done < <(compgen -e)

declare -A names=()
declare -A aliases=()

add_project() {
  local path="$1" name real trimmed
  path="${path/#\~/$HOME}"
  [[ -d $path ]] || return 0
  IFS= read -r -d '' real < <(realpath -mz -- "$path" 2>/dev/null) || return 0
  if [[ ${aliases[$real]+present} ]]; then
    aliases[$real]=$(jq -c --arg path "$path" '. + [$path] | unique' <<<"${aliases[$real]}") || return 1
    return 0
  fi
  trimmed=$path
  while [[ $trimmed == */ && $trimmed != / ]]; do trimmed=${trimmed%/}; done
  name=${trimmed##*/}
  names[$real]="${name:-/}"
  aliases[$real]=$(jq -cn --arg path "$path" '[$path]')
}

# Explicit entries keep their alias even when discovery is disabled.
for p in "${explicit[@]}"; do
  add_project "$p"
done

IFS=',' read -r -a excludes <<<"$exclude_csv"

discover_root() {
  local root
  [[ -n $1 ]] || return 0
  root=${1/#\~/$HOME}
  [[ $root == /* ]] || root=./$root
  [[ -d $root ]] || return 0

  local -a prunable=('(')
  local e added=0
  for e in "${excludes[@]}"; do
    e="${e#"${e%%[![:space:]]*}"}"
    e="${e%"${e##*[![:space:]]}"}"
    [[ -n $e ]] || continue
    prunable+=(-name "$e" -o)
    added=1
  done

  if ((added)); then
    local last=$((${#prunable[@]} - 1))
    unset "prunable[$last]"
    prunable+=(')' -prune -o)
  else
    prunable=()
  fi

  local d
  while IFS= read -r -d '' d; do
    [[ -d $d/.git || -f $d/.git || -f $d/project.godot ]] || continue
    add_project "$d"
  done < <(find "$root" -maxdepth "$depth" -type d "${prunable[@]}" -type d -print0 2>/dev/null)
}

if ((${#roots[@]})); then
  for r in "${roots[@]}"; do
    discover_root "$r"
  done
fi

git_json() {
  local p="$1" branch ahead behind dirty key driver config_read=0
  local -a status_config=(-c core.fsmonitor=false -c core.hooksPath=/dev/null)
  if ! git -C "$p" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    printf 'null'
    return 0
  fi

  # Compare files without running configured clean/process filter commands.
  while IFS= read -r -d '' key; do
    if [[ -z $key ]]; then
      config_read=1
    elif [[ $key == filter.*.clean || $key == filter.*.process || $key == filter.*.required ]]; then
      driver=${key%.*}
      # Git splits -c assignments at the first equals sign.
      if [[ $driver == *=* ]]; then
        printf 'null'
        return 0
      fi
      status_config+=(-c "$driver.clean=" -c "$driver.process=" -c "$driver.required=false")
    fi
  done < <(git -C "$p" config --null --name-only --list 2>/dev/null && printf '\0')
  if ((!config_read)); then
    printf 'null'
    return 0
  fi
  # Keep gitlink changes visible without inspecting submodule worktrees.
  # Stream status into awk so huge dirty trees stay O(1) in memory.
  local git_meta=""
  git_meta=$(git --no-optional-locks --no-lazy-fetch -C "$p" "${status_config[@]}" status \
    --porcelain=v2 --branch --untracked-files=normal --ignore-submodules=dirty 2>/dev/null |
    awk '
      BEGIN { branch=""; ahead=0; behind=0; dirty=0 }
      /^# branch\.head / {
        branch = substr($0, 15, 256)
        gsub(/[\000-\037\177]/, "", branch)
        next
      }
      /^# branch\.ab / {
        if (match($0, /\+[0-9]+/)) ahead = substr($0, RSTART + 1, RLENGTH - 1) + 0
        if (match($0, /-[0-9]+/)) behind = substr($0, RSTART + 1, RLENGTH - 1) + 0
        next
      }
      /^#/ { next }
      { dirty = 1 }
      END { printf "%d\t%d\t%d\t%s\n", dirty, ahead, behind, branch }
    ') || {
    printf 'null'
    return 0
  }
  IFS=$'\t' read -r dirty ahead behind branch <<<"$git_meta"
  # A configured remote can contain credentials. Feed it only through stdin,
  # never argv or the environment, and expose only a public repository URL.
  # Downstream jq invocations and browser launchers receive the sanitized value.
  { git -C "$p" config --get remote.origin.url 2>/dev/null || true; } |
    jq -Rsc \
      --arg branch "${branch:-}" \
      --argjson dirty "$dirty" \
      --argjson ahead "${ahead:-0}" \
      --argjson behind "${behind:-0}" '
      def valid_host:
        test("^([A-Za-z0-9][A-Za-z0-9.-]*|\\[[0-9A-Fa-f:.]+\\])(:[0-9]+)?$");
      def public_remote:
        rtrimstr("\n")
        | if test("[\\x00-\\x20\\x7f\\\\]") then ""
          elif test("^(https?|ssh|git)://"; "i") then
            try (
              capture("^(?<scheme>https?|ssh|git)://(?<host>[^/?#]+)(?<path>/[^?#]*)([?#].*)?$"; "i")
              | .host = (.host | split("@") | last)
              | if (.host | valid_host) then
                  (if (.scheme | ascii_downcase) == "http" then "http://" else "https://" end)
                  + .host + .path
                else "" end
            ) catch ""
          elif contains("://") then ""
          else
            try (
              capture("^([^@/:]+@)?(?<host>\\[[0-9A-Fa-f:.]+\\]|[A-Za-z0-9][A-Za-z0-9.-]*):(?<path>[^?#]+)([?#].*)?$")
              | "https://" + .host + "/" + (.path | ltrimstr("/"))
            ) catch ""
          end;
      {branch:$branch, dirty:($dirty == 1), ahead:$ahead, behind:$behind,
       remote: (public_remote // "")}'
}

# ---------------------------------------------------- project type & tasks

has() { [[ -e "$1/$2" ]]; }

# Commands required by generated tasks; added to the availability scan so the
# overlay can grey out tasks whose tool is not installed.
declare -a NEEDED=()
declare -a TYPES=()
declare -a TASK_FIELDS=()

task() {
  ((${#TASK_FIELDS[@]} / 3 >= MAX_TASKS_PER_PROJECT)) && return 0
  local tname="${1//$'\n'/ }" tcmd="$2" treq="${3:-}"
  tname="${tname//$'\r'/}"
  ((${#tname} > 160)) && tname="${tname:0:157}..."
  TASK_FIELDS+=("$tname" "$tcmd" "$treq")
  [[ -n $treq ]] && NEEDED+=("$treq")
}

# Copy up to MAX_MANIFEST_BYTES + 1 bytes once into $manifest_tmp; refuse empty
# or oversized project manifests before any parser reads them.
load_bounded_manifest() {
  local file="$1" size=0
  [[ -f $file && -r $file ]] || return 1
  LC_ALL=C head -c "$((MAX_MANIFEST_BYTES + 1))" -- "$file" >"$manifest_tmp" 2>/dev/null || return 1
  size=$(wc -c <"$manifest_tmp")
  ((size > 0 && size <= MAX_MANIFEST_BYTES))
}

detect_types() {
  local d="$1"
  TYPES=()
  has "$d" project.godot && TYPES+=(godot)
  has "$d" package.json && TYPES+=(node)
  { has "$d" deno.json || has "$d" deno.jsonc; } && TYPES+=(deno)
  has "$d" Cargo.toml && TYPES+=(rust)
  has "$d" go.mod && TYPES+=(go)
  { has "$d" pyproject.toml || has "$d" uv.lock || has "$d" requirements.txt || has "$d" setup.py; } && TYPES+=(python)
  { has "$d" flake.nix || has "$d" default.nix; } && TYPES+=(nix)
  has "$d" CMakeLists.txt && TYPES+=(cmake)
  has "$d" Gemfile && TYPES+=(ruby)
  has "$d" composer.json && TYPES+=(php)
  has "$d" Makefile && TYPES+=(make)
  { has "$d" justfile || has "$d" Justfile || has "$d" .justfile; } && TYPES+=(just)
}

node_tasks() {
  local d="$1" pm="" pkg_mgr="" kind="" val="" s quoted i=0
  local -a scripts=()
  if has "$d" bun.lockb || has "$d" bun.lock; then pm=bun
  elif has "$d" pnpm-lock.yaml; then pm=pnpm
  elif has "$d" yarn.lock; then pm=yarn
  elif has "$d" package-lock.json; then pm=npm
  fi
  if load_bounded_manifest "$d/package.json"; then
    while IFS=$'\t' read -r kind val; do
      if [[ $kind == P && -z $pkg_mgr ]]; then
        pkg_mgr="$val"
      elif [[ $kind == T && -n $val && ${#scripts[@]} -lt 8 ]]; then
        scripts+=("$val")
      fi
    done < <(jq -r --argjson max_name "$MAX_TASK_NAME_LEN" '
      if type == "object" then
        ((.packageManager // "") | if type == "string" and length > 0 and utf8bytelength <= 64 and (test("[\\x00-\\x1f\\x7f]") | not) then "P\t" + . else empty end),
        (
          ((.scripts // {}) | if type == "object" then . else {} end) as $scripts
          | ["dev","start","build","test","lint","format","typecheck","check","serve","watch","preview"] as $prio
          | [limit(8; $prio[] | . as $k | select(($scripts | has($k)) and ($scripts[$k] != null)))] as $pkeys
          | limit(8;
              $pkeys[],
              ($scripts | keys_unsorted[] | select(type == "string" and length > 0 and utf8bytelength <= $max_name and (test("[\\x00-\\x1f\\x7f]") | not) and (. as $k | ($pkeys | index($k)) == null)))
            )
          | "T\t" + .
        )
      else empty end
    ' "$manifest_tmp" 2>/dev/null || true)
  fi
  if [[ -z $pm ]]; then
    case "${pkg_mgr%%@*}" in
    bun | pnpm | yarn | npm) pm="${pkg_mgr%%@*}" ;;
    *) pm=npm ;;
    esac
  fi
  task "Install dependencies" "$pm install" "$pm"
  for s in "${scripts[@]:-}"; do
    [[ -n $s ]] || continue
    ((i >= 8)) && break
    printf -v quoted '%q' "$s"
    task "$pm run $s" "$pm run -- $quoted" "$pm"
    ((i++))
  done
}

deno_tasks() {
  local d="$1" f="" manifest="" t quoted i=0
  for f in deno.json deno.jsonc; do
    if [[ -f $d/$f ]]; then
      manifest="$d/$f"
      break
    fi
  done
  if [[ -n $manifest ]] && load_bounded_manifest "$manifest"; then
    while IFS= read -r t; do
      [[ -n $t ]] || continue
      ((i >= 8)) && break
      printf -v quoted '%q' "$t"
      task "deno task $t" "deno task -- $quoted" deno
      ((i++))
    done < <(jq -r --argjson max_name "$MAX_TASK_NAME_LEN" '
      if type == "object" then
        limit(8;
          ((.tasks // {}) | if type == "object" then keys_unsorted[] else empty end
          | select(type == "string" and length > 0 and utf8bytelength <= $max_name and (test("[\\x00-\\x1f\\x7f]") | not)))
        )
      else empty end
    ' "$manifest_tmp" 2>/dev/null || true)
  fi
  if ((i == 0)); then
    task "deno test" "deno test" deno
    task "deno check" "deno check" deno
  fi
}

make_tasks() {
  local d="$1" t quoted i=0
  task "make (default)" "make" make
  load_bounded_manifest "$d/Makefile" || return 0
  while IFS= read -r t; do
    [[ -n $t ]] || continue
    ((i >= 6)) && break
    printf -v quoted '%q' "$t"
    task "make $t" "make -- $quoted" make
    ((i++))
  done < <(awk -v max_len="$MAX_TASK_NAME_LEN" '
    /^[a-zA-Z0-9][a-zA-Z0-9_.-]*:/ {
      sub(/:.*/, "")
      if (length($0) > 0 && length($0) <= max_len && !seen[$0]++) {
        print
        if (++count >= 64) exit
      }
    }
  ' "$manifest_tmp" 2>/dev/null | sort | head -n 6)
}

just_tasks() {
  local d="$1" f="" manifest="" t quoted i=0
  for f in justfile Justfile .justfile; do
    if [[ -f $d/$f ]]; then
      manifest="$d/$f"
      break
    fi
  done
  [[ -n $manifest ]] && load_bounded_manifest "$manifest" || return 0
  while IFS= read -r t; do
    [[ -n $t ]] || continue
    ((i >= 8)) && break
    printf -v quoted '%q' "$t"
    task "just $t" "just -- $quoted" just
    ((i++))
  done < <(awk -v max_len="$MAX_TASK_NAME_LEN" '
    # Only parameterless recipe headers can run without prompting for arguments.
    # In particular, assignments (:=) and directives are not recipes.
    /^@?[a-zA-Z_][a-zA-Z0-9_-]*[[:blank:]]*:/ {
      if ($0 ~ /^[^:]*:=/) next
      sub(/^@/, "")
      sub(/[[:blank:]]*:.*/, "")
      if (length($0) > 0 && length($0) <= max_len && !seen[$0]++) {
        print
        if (++count >= 64) exit
      }
    }
  ' "$manifest_tmp" 2>/dev/null | sort | head -n 8)
}

detect_tasks() {
  local d="$1" t
  TASK_FIELDS=()
  for t in "${TYPES[@]:-}"; do
    case "$t" in
    node) node_tasks "$d" ;;
    deno) deno_tasks "$d" ;;
    make) make_tasks "$d" ;;
    just) just_tasks "$d" ;;
    rust)
      task "cargo build" "cargo build" cargo
      task "cargo run" "cargo run" cargo
      task "cargo test" "cargo test" cargo
      task "cargo clippy" "cargo clippy" cargo
      ;;
    go)
      task "go build" "go build ./..." go
      task "go run" "go run ." go
      task "go test" "go test ./..." go
      ;;
    python)
      if [[ -x $d/.venv/bin/pytest ]]; then
        task "pytest (.venv)" ".venv/bin/pytest" ""
      elif [[ -x $d/venv/bin/pytest ]]; then
        task "pytest (venv)" "venv/bin/pytest" ""
      elif has "$d" uv.lock || { has "$d" pyproject.toml && command -v uv >/dev/null 2>&1; }; then
        task "uv run pytest" "uv run pytest" uv
      else
        task "pytest" "pytest" pytest
      fi
      ;;
    nix)
      task "nix develop" "nix develop" nix
      task "nix build" "nix build" nix
      ;;
    cmake) task "CMake build" "cmake -S . -B build && cmake --build build" cmake ;;
    ruby) task "bundle install" "bundle install" bundle ;;
    php) task "composer install" "composer install" composer ;;
    esac
  done
}

tmp=$(mktemp) || exit 1
manifest_tmp=$(mktemp) || { rm -f "$tmp"; exit 1; }
out_tmp=$(mktemp) || { rm -f "$tmp" "$manifest_tmp"; exit 1; }
trap 'rm -f "$tmp" "$manifest_tmp" "$out_tmp"' EXIT

project_count=0
while IFS= read -r -d '' real; do
  [[ -n $real ]] || continue
  ((project_count >= MAX_PROJECTS)) && break
  ((project_count++))
  git=$(git_json "$real")
  godot=false
  [[ -f $real/project.godot ]] && godot=true
  detect_types "$real"
  detect_tasks "$real"
  if ((${#TASK_FIELDS[@]})); then printf '%s\0' "${TASK_FIELDS[@]}"; fi |
    jq -Rsc --arg name "${names[$real]}" --arg path "$real" \
      --arg types_csv "${TYPES[*]:-}" --argjson git "$git" --argjson godot "$godot" \
      --argjson aliases "${aliases[$real]:-[]}" '
      (if length > 0 then (split("\u0000")[:-1]) else [] end) as $fields
      | {
          name: $name,
          path: $path,
          aliases: $aliases,
          git: $git,
          godot: $godot,
          types: ($types_csv | if length == 0 then [] else split(" ") end),
          tasks: [range(0; ($fields | length); 3) as $i
                  | {name: $fields[$i], command: $fields[$i+1], requires: $fields[$i+2]}]
        }' >>"$tmp"
done < <(printf '%s\0' "${!names[@]}" | sort -z)

avail=()
RESOLVED_PAIRS=()
EDITOR_EXTRA_DIRS=(
  "${HOME:-}/.local/bin"
  "${HOME:-}/bin"
  "${HOME:-}/.local/zed.app/bin"
  "${HOME:-}/.cargo/bin"
  "${HOME:-}/.local/share/omarchy/bin"
  "/usr/share/omarchy/bin"
  "${HOME:-}/.local/share/JetBrains/Toolbox/scripts"
  "${HOME:-}/.local/share/flatpak/exports/bin"
  "/var/lib/flatpak/exports/bin"
)

add_avail() {
  local c="${1:-}" search_extra="${2:-0}" resolved="" dir
  [[ -n $c ]] || return 0
  if [[ $c == */* ]]; then
    [[ ! -d $c && -x $c ]] || return 0
  elif command -v "$c" >/dev/null 2>&1; then
    :
  elif ((search_extra)) && [[ $c != *..* ]]; then
    for dir in "${EDITOR_EXTRA_DIRS[@]}"; do
      [[ -n $dir && ! -d "$dir/$c" && -x "$dir/$c" ]] || continue
      resolved="$dir/$c"
      break
    done
    [[ -n $resolved ]] || return 0
  else
    return 0
  fi
  for existing in "${avail[@]:-}"; do
    if [[ $existing == "$c" ]]; then
      return 0
    fi
  done
  avail+=("$c")
  if [[ -n $resolved ]]; then
    RESOLVED_PAIRS+=("$c" "$resolved")
  fi
}

for c in "${editors[@]:-}"; do
  [[ -n $c ]] || continue
  add_avail "$c" 1
done

for c in setsid uwsm-app git lazygit wl-copy xdg-open xdg-terminal-exec omarchy-launch-browser zenity "${NEEDED[@]:-}"; do
  [[ -n $c ]] || continue
  add_avail "$c" 0
done

if ((${#avail[@]})); then
  avail_json=$(printf '%s\n' "${avail[@]}" | jq -R . | jq -s .)
else
  avail_json='[]'
fi

if ((${#RESOLVED_PAIRS[@]})); then
  resolved_json=$(printf '%s\0' "${RESOLVED_PAIRS[@]}" | jq -Rs '
    (if length > 0 then (split("\u0000")[:-1]) else [] end) as $pairs
    | reduce range(0; ($pairs | length); 2) as $i ({}; . + {($pairs[$i]): $pairs[$i+1]})
  ')
else
  resolved_json='{}'
fi

jq -s --argjson available "$avail_json" --argjson resolved "$resolved_json" \
  '{projects: ., availableCommands: $available, resolvedCommands: $resolved}' "$tmp" >"$out_tmp" || exit 1
out_size=$(wc -c <"$out_tmp")
if ((out_size > MAX_OUTPUT_BYTES)); then
  printf 'project-manager: scan output exceeds %d bytes\n' "$MAX_OUTPUT_BYTES" >&2
  exit 1
fi
cat "$out_tmp"
