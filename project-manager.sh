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
  local p="$1" out branch ahead behind dirty key driver config_read=0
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
  out=$(git --no-optional-locks --no-lazy-fetch -C "$p" "${status_config[@]}" status \
    --porcelain=v2 --branch --untracked-files=normal --ignore-submodules=dirty 2>/dev/null) || {
    printf 'null'
    return 0
  }
  branch=$(sed -n 's/^# branch.head //p' <<<"$out" | head -n1)
  ahead=$(sed -n 's/^# branch.ab +\([0-9]*\) -.*/\1/p' <<<"$out" | head -n1)
  behind=$(sed -n 's/^# branch.ab .*-\([0-9]*\)$/\1/p' <<<"$out" | head -n1)
  dirty=0
  if [[ -n $out ]] && grep -qv '^#' <<<"$out"; then dirty=1; fi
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
  TASK_FIELDS+=("$1" "$2" "${3:-}")
  [[ -n ${3:-} ]] && NEEDED+=("$3")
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
  local d="$1" pm="" pkg_info="" pkg_mgr="" scripts="" s quoted i=0
  if has "$d" bun.lockb || has "$d" bun.lock; then pm=bun
  elif has "$d" pnpm-lock.yaml; then pm=pnpm
  elif has "$d" yarn.lock; then pm=yarn
  elif has "$d" package-lock.json; then pm=npm
  fi
  if [[ -f $d/package.json ]]; then
    pkg_info=$(jq -r '(.packageManager // ""), ((.scripts // {}) | keys[]?)' "$d/package.json" 2>/dev/null || true)
    if [[ -n $pkg_info ]]; then
      pkg_mgr=$(head -n1 <<<"$pkg_info")
      scripts=$(tail -n +2 <<<"$pkg_info")
    fi
  fi
  if [[ -z $pm ]]; then
    case "${pkg_mgr%%@*}" in
    bun | pnpm | yarn | npm) pm="${pkg_mgr%%@*}" ;;
    *) pm=npm ;;
    esac
  fi
  task "Install dependencies" "$pm install" "$pm"
  [[ -n $scripts ]] || return 0
  local ordered=() prio="dev start build test lint format typecheck check serve watch preview"
  for s in $prio; do grep -qxF "$s" <<<"$scripts" && ordered+=("$s"); done
  while IFS= read -r s; do
    [[ -n $s ]] || continue
    [[ " ${ordered[*]:-} " == *" $s "* ]] && continue
    ordered+=("$s")
  done <<<"$scripts"
  for s in "${ordered[@]}"; do
    ((i >= 8)) && break
    printf -v quoted '%q' "$s"
    task "$pm run $s" "$pm run -- $quoted" "$pm"
    ((i++))
  done
}

deno_tasks() {
  local d="$1" f="" tasks="" t quoted i=0
  for f in deno.json deno.jsonc; do [[ -f $d/$f ]] && break; done
  if [[ -f ${d:-}/$f ]]; then
    tasks=$(jq -r '(.tasks // {}) | keys[]?' "$d/$f" 2>/dev/null || true)
  fi
  for t in $tasks; do
    ((i >= 8)) && break
    printf -v quoted '%q' "$t"
    task "deno task $t" "deno task -- $quoted" deno
    ((i++))
  done
  if ((i == 0)); then
    task "deno test" "deno test" deno
    task "deno check" "deno check" deno
  fi
}

make_tasks() {
  local d="$1" t i=0
  task "make (default)" "make" make
  while IFS= read -r t; do
    [[ -n $t ]] || continue
    ((i >= 6)) && break
    task "make $t" "make $t" make
    ((i++))
  done < <(grep -oE '^[a-zA-Z0-9][a-zA-Z0-9_.-]*:' "$d/Makefile" 2>/dev/null | sed 's/:$//' | sort -u)
}

just_tasks() {
  local d="$1" f t i=0
  for f in justfile Justfile .justfile; do [[ -f $d/$f ]] && break; done
  [[ -f ${d:-}/$f ]] || return 0
  while IFS= read -r t; do
    [[ -n $t ]] || continue
    ((i >= 8)) && break
    task "just $t" "just $t" just
    ((i++))
  done < <(awk '
    # Only parameterless recipe headers can run without prompting for arguments.
    # In particular, assignments (:=) and directives are not recipes.
    /^@?[a-zA-Z_][a-zA-Z0-9_-]*[[:blank:]]*:/ {
      if ($0 ~ /^[^:]*:=/) next
      sub(/^@/, "")
      sub(/[[:blank:]]*:.*/, "")
      print
    }
  ' "$d/$f" 2>/dev/null | sort -u)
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
trap 'rm -f "$tmp"' EXIT

while IFS= read -r -d '' real; do
  [[ -n $real ]] || continue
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
add_avail() {
  local c="${1:-}" base
  [[ -n $c ]] || return 0
  if [[ $c == */* ]]; then
    [[ -x $c ]] || return 0
  else
    command -v "$c" >/dev/null 2>&1 || return 0
  fi
  for existing in "${avail[@]:-}"; do
    [[ $existing == "$c" ]] && return 0
  done
  avail+=("$c")
}

for c in "${editors[@]:-}" setsid uwsm-app git lazygit wl-copy xdg-open xdg-terminal-exec omarchy-launch-browser "${NEEDED[@]:-}"; do
  [[ -n $c ]] || continue
  add_avail "$c"
done

if ((${#avail[@]})); then
  avail_json=$(printf '%s\n' "${avail[@]}" | jq -R . | jq -s .)
else
  avail_json='[]'
fi

jq -s --argjson available "$avail_json" \
  '{projects: ., availableCommands: $available}' "$tmp"
