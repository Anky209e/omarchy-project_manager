#!/usr/bin/env bash
# Deploy, reload, and unlink this plugin locally via a symlink in Omarchy's
# plugins directory for interactive testing.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

MANIFEST="$ROOT/manifest.json"
PLUGIN_ID="$(jq -r '.id // ""' "$MANIFEST")"
if [[ -z $PLUGIN_ID ]]; then
  echo "dev-link: could not read plugin id from $MANIFEST" >&2
  exit 1
fi

PLUGINS_DIR="${OMARCHY_PLUGINS_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins}"
TARGET="$PLUGINS_DIR/$PLUGIN_ID"
BACKUP="$PLUGINS_DIR/.${PLUGIN_ID}.dev-backup"

RESTART_SHELL=0
SKIP_VALIDATE=0
KEEP_ENABLED=0

usage() {
  cat <<EOF
Usage: scripts/dev-link.sh <command> [options]

Deploy and test $PLUGIN_ID locally via a symlink at:
  $TARGET

Commands:
  link      Validate repo, symlink into Omarchy plugins dir (backing up any
            existing installed copy), enable, and reload plugins.
  unlink    Remove the dev symlink, restore any backed-up copy, and reload.
  reload    Validate repo and reload plugins in the running Omarchy shell.
  toggle    Summon or hide the overlay in the running Omarchy shell.
  status    Show link, backup, and shell state.

Options:
  --restart       Use 'omarchy restart shell' instead of hot plugin reload
  --no-validate   Skip 'omarchy plugin validate .' before linking/reloading
  --keep-enabled  On unlink without backup, leave plugin enabled in shell.json
  -h, --help      Show this help message
EOF
}

shell_running() {
  command -v omarchy-shell >/dev/null 2>&1 || return 1
  omarchy-shell shell list >/dev/null 2>&1 || pgrep -x quickshell >/dev/null 2>&1
}

validate_repo() {
  ((SKIP_VALIDATE)) && return 0
  if command -v omarchy >/dev/null 2>&1; then
    omarchy plugin validate "$ROOT"
  fi
}

reload_shell() {
  if ((RESTART_SHELL)); then
    if command -v omarchy >/dev/null 2>&1; then
      omarchy restart shell
    else
      echo "dev-link: 'omarchy' command not found for --restart" >&2
      return 1
    fi
    return 0
  fi

  if shell_running; then
    omarchy-shell shell reloadPlugins >/dev/null
    echo "Reloaded plugins in running shell"
  else
    echo "Omarchy shell is not running; changes will load on next shell start"
  fi
}

cmd_link() {
  validate_repo
  mkdir -p "$PLUGINS_DIR"

  if [[ -L $TARGET ]]; then
    local current
    current="$(readlink -f "$TARGET" || true)"
    if [[ $current == "$ROOT" ]]; then
      echo "Already linked: $TARGET -> $ROOT"
    else
      rm "$TARGET"
      ln -s "$ROOT" "$TARGET"
      echo "Updated symlink: $TARGET -> $ROOT"
    fi
  elif [[ -e $TARGET ]]; then
    if [[ -e $BACKUP ]]; then
      echo "dev-link: both $TARGET and backup $BACKUP exist; resolve manually" >&2
      exit 1
    fi
    mv "$TARGET" "$BACKUP"
    ln -s "$ROOT" "$TARGET"
    echo "Backed up existing install to $BACKUP"
    echo "Linked: $TARGET -> $ROOT"
  else
    ln -s "$ROOT" "$TARGET"
    echo "Linked: $TARGET -> $ROOT"
  fi

  if shell_running; then
    omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
    if command -v omarchy >/dev/null 2>&1; then
      omarchy plugin enable "$PLUGIN_ID" >/dev/null 2>&1 || true
    fi
  fi
  reload_shell
}

cmd_unlink() {
  local restored=0
  if [[ -L $TARGET ]]; then
    rm "$TARGET"
    echo "Removed symlink: $TARGET"
  elif [[ -e $TARGET ]]; then
    echo "dev-link: $TARGET is not a symlink; refusing to remove non-dev install" >&2
    exit 1
  else
    echo "No symlink at $TARGET"
  fi

  if [[ -e $BACKUP ]]; then
    mv "$BACKUP" "$TARGET"
    restored=1
    echo "Restored backed-up plugin to $TARGET"
  elif ((!KEEP_ENABLED)) && shell_running && command -v omarchy >/dev/null 2>&1; then
    omarchy plugin disable "$PLUGIN_ID" >/dev/null 2>&1 || true
  fi

  if ((restored)) || shell_running; then
    reload_shell
  fi
}

cmd_reload() {
  if [[ ! -L $TARGET && ! -d $TARGET ]]; then
    echo "dev-link: $TARGET is not linked or installed; run 'scripts/dev-link.sh link' first" >&2
    exit 1
  fi
  validate_repo
  if shell_running && ((!RESTART_SHELL)); then
    omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
  fi
  reload_shell
}

cmd_toggle() {
  if ! shell_running; then
    echo "dev-link: Omarchy shell is not running" >&2
    exit 1
  fi
  omarchy-shell shell toggle "$PLUGIN_ID"
}

cmd_status() {
  echo "Plugin ID:   $PLUGIN_ID"
  echo "Repo root:   $ROOT"
  echo "Target path: $TARGET"
  if [[ -L $TARGET ]]; then
    echo "Link state:  symlink -> $(readlink "$TARGET")"
  elif [[ -d $TARGET ]]; then
    echo "Link state:  installed directory (not a symlink)"
  elif [[ -e $TARGET ]]; then
    echo "Link state:  unexpected file"
  else
    echo "Link state:  not linked"
  fi
  if [[ -e $BACKUP ]]; then
    echo "Backup:      $BACKUP"
  else
    echo "Backup:      none"
  fi
  if shell_running; then
    echo "Shell:       running"
  else
    echo "Shell:       not running"
  fi
}

CMD="${1:-status}"
case "$CMD" in
  -h|--help) usage; exit 0 ;;
  link|unlink|reload|toggle|status) shift ;;
  *) echo "Unknown command: $CMD" >&2; usage >&2; exit 2 ;;
esac

while (($#)); do
  case "$1" in
    --restart) RESTART_SHELL=1; shift ;;
    --no-validate) SKIP_VALIDATE=1; shift ;;
    --keep-enabled) KEEP_ENABLED=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

"cmd_$CMD"
