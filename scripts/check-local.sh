#!/usr/bin/env bash
# Run local pre-push checks for io.github.anky209e.project-manager.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

QUICK=0
WRITE_DIST=0
SCREENSHOTS_DIR=""

usage() {
  cat <<'EOF'
Usage: scripts/check-local.sh [OPTIONS]

Run local validation, unit tests, QML component tests, headless Quickshell
overlay smoke tests, and marketplace snapshot verification before pushing.

Options:
  --quick              Skip Qt/Quickshell UI checks (fast unit + syntax checks only)
  --screenshots DIR    Save smoke-test PNG screenshots into DIR
  --write-dist         Also regenerate dist/ via scripts/prepare-marketplace.py
  -h, --help           Show this help message
EOF
}

while (($#)); do
  case "$1" in
    --quick) QUICK=1; shift ;;
    --write-dist) WRITE_DIST=1; shift ;;
    --screenshots)
      [[ $# -ge 2 ]] || { echo "Missing directory after --screenshots" >&2; exit 2; }
      SCREENSHOTS_DIR="$2"
      shift 2
      ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

step() {
  printf '\n==> %s\n' "$1"
}

if command -v omarchy >/dev/null 2>&1; then
  step "Validating plugin manifest"
  omarchy plugin validate .
else
  echo "SKIP: omarchy CLI not installed"
fi

step "Checking shell syntax"
bash -n project-manager.sh task-runner.sh scripts/check-local.sh scripts/dev-link.sh

step "Checking JSON syntax"
python3 - <<'PY'
import json
from pathlib import Path
for p in ('manifest.json', 'config.example.json', 'i18n/en.json'):
    json.loads(Path(p).read_text())
print("JSON syntax OK: manifest.json, config.example.json, i18n/en.json")
PY

step "Running Python unit tests (scanner, task runner, marketplace)"
python3 -m unittest discover -s tests

step "Running Node store unit tests"
node --test tests/store.test.js

if ((!QUICK)); then
  if [[ -x /usr/lib/qt6/bin/qmltestrunner ]]; then
    step "Running QML component tests (offscreen)"
    QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME= QT_QUICK_CONTROLS_STYLE=Basic \
      /usr/lib/qt6/bin/qmltestrunner -input tests/qml
  else
    echo "FAIL: /usr/lib/qt6/bin/qmltestrunner not found (use --quick to skip)" >&2
    exit 1
  fi

  if command -v quickshell >/dev/null 2>&1; then
    step "Running headless Quickshell overlay smoke test"
    smoke_shots="${SCREENSHOTS_DIR:-$TMP_DIR/screenshots}"
    python3 tests/run_overlay_smoke.py --screenshots "$smoke_shots"
    echo "Smoke screenshots saved to: $smoke_shots"
  else
    echo "FAIL: quickshell not found (use --quick to skip)" >&2
    exit 1
  fi
fi

step "Verifying marketplace preflight snapshot"
if ((WRITE_DIST)); then
  python3 scripts/prepare-marketplace.py
else
  python3 scripts/prepare-marketplace.py --output "$TMP_DIR/dist"
fi

printf '\nALL CHECKS PASSED\n'
