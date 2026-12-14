# Project Manager

A keyboard-driven project launcher for the [Omarchy](https://omarchy.org) shell.
Summon an overlay, type to filter your projects, and open any of them in your
editor, a terminal, or your file manager — with live git status, one-key jumps
to the repo, per-project tasks, and frecency ranking of what you actually use.

![Project Manager overlay](preview.png)

It is an Omarchy overlay plugin that uses the shell’s `[menu]` theme tokens.
It has its own plugin ID and does not replace the built-in clipboard.

## Features

- **Discovery** — recursively scans configured roots (default `~/Projects`) for
  git repositories and Godot projects (`project.godot`), plus any explicit
  entries from the config file.
- **Project types** — each project is tagged by the files it contains (Node,
  Deno, Rust, Go, Python, Nix, CMake, Ruby, PHP, Make, Just, Godot) and shown
  with a matching icon/label.
- **Auto-detected tasks** — project tasks are read straight from `package.json`
  scripts, `deno.json`/`deno.jsonc` tasks, `Makefile`/`justfile` targets, and
  `Cargo.toml`/`go.mod`/`pyproject` markers, so most projects need no task
  config. Make and Just tasks also appear alongside language tasks; Just
  detection lists parameterless recipes from `justfile`, `Justfile`, or
  `.justfile`. Tasks with a missing tool are greyed out.
- **Omarchy default editor** — by default projects open with whichever editor
  you selected via `omarchy default editor` (through `omarchy-launch-editor`),
  so the plugin follows that choice automatically.
- **Many editors** — VS Code, Zed, Cursor, Neovim (opens in a terminal), and
  Godot built in; add your own. Unavailable editors are shown greyed out, and
  `Ctrl+E` cycles the editor for the current project and remembers your choice.
- **Resume** — reopen the most recently used project in its saved editor with
  `Ctrl+U` or an optional global shortcut.
- **Workspaces** — open a project's saved editor and start its configured tasks
  together with `Ctrl+W`. On first use, choose the startup tasks in the overlay.
- **Project groups** — create a named group or move the highlighted project into
  one with `Ctrl+M`. Pick an existing group from the list or type a new name.
  Groups appear above ungrouped projects and can be searched by name.
- **Pin projects** — click the pin or press `Ctrl+P` to keep a project at the
  top. Pins and editor choices survive shell restarts without rewriting config.
- **Godot projects** — anything with a `project.godot` opens in the Godot editor
  automatically (when `godot` is installed), unless you set an editor for it.
- **Terminal & files** — open a terminal in the project dir (`Shift+Enter`) or
  the file manager (`Alt+Enter`).
- **Git at a glance** — branch, dirty marker, ahead/behind counts in the list and
  detail pane.
- **lazygit** — any git repo gets a single "Open in lazygit" action (enabled when
  `lazygit` is installed), also bound to `Ctrl+Shift+G`.
- **Clone, create, or add folder** — `Ctrl+L` clones a repo into your first
  discovery root; `Ctrl+N` creates a new project (`mkdir` + `git init`) or lets
  you pick/type an existing folder (`Ctrl+Shift+N` opens the folder browser
  directly, with `zenity` picker support if installed). Operations run in the
  overlay, report failures, and refresh discovery when they finish.
- **Fresh metadata** — opening the overlay refreshes projects and Git status.
- **Browser & clipboard** — `Ctrl+G` opens the repository remote; `Ctrl+Y` copies
  the project path.
- **Fuzzy search & quick filters** — filter matches on name, path, tags,
  group, editor and branch as a subsequence, plus `@dirty`, `@pinned`, `@git`,
  `group:<name>`, and `type:<name>` tokens (clickable in the top bar too).
- **Tasks** — `Ctrl+1`..`Ctrl+9` runs a task in the overlay with live stdout and
  stderr, exit status, Copy output, Stop, and Rerun. `Ctrl+O` returns to the
  latest output while you browse projects. One managed task runs at a time;
  closing the overlay keeps it running. Interactive tasks can use terminal mode.
- **Grouped actions** — Open, Git, Tasks, and Project sections keep actions easy
  to scan. Disabled actions explain missing tools or unsupported remotes.
- **Frecency** — the projects you open most, most recently, float to the top.

## Setup

### 1. Install and enable the plugin

Install straight from GitHub (or install from `plugins.omarchy.org`):

```sh
omarchy plugin add https://github.com/Anky209e/omarchy-project_manager.git --enable
```

`omarchy plugin add` clones the repo into
`~/.config/omarchy/plugins/io.github.anky209e.project-manager`, validates the
manifest, and (with `--enable`) turns it on. It never runs anything from the
plugin and never asks for `sudo`.

> **Plugins run unsandboxed.** A plugin is code that runs inside the long-lived
> Omarchy shell process with your user permissions. Only install repositories
> you trust, and read them first if you are unsure.

If you installed without `--enable`, enable it and verify discovery:

```sh
omarchy plugin enable io.github.anky209e.project-manager
omarchy plugin list
```

Test toggling the overlay right away from any terminal:

```sh
omarchy-shell shell toggle io.github.anky209e.project-manager
```

### 2. Set keybinds in Omarchy

This plugin has no bar widget — it opens as an overlay summoned through the
Omarchy shell. Omarchy configures Hyprland keybindings in Lua at
`~/.config/hypr/bindings.lua`.

1. Check existing bindings first so you avoid key conflicts:

   ```sh
   omarchy menu keybindings --print
   ```

   `SUPER + ALT + P` and `SUPER + ALT + R` are unused by default in Omarchy.

2. Add your shortcuts to `~/.config/hypr/bindings.lua`:

   ```lua
   -- Toggle the Project Manager overlay
   o.bind("SUPER + ALT + P", "Project manager", { panel = "io.github.anky209e.project-manager" })

   -- Optional: reopen the most recently used project immediately
   o.bind("SUPER + ALT + R", "Resume project", [[omarchy-shell shell summon io.github.anky209e.project-manager '{"resume":true}']])

   -- Optional: open pre-filtered to dirty git repositories
   -- o.bind("SUPER + SHIFT + ALT + P", "Dirty projects", [[omarchy-shell shell summon io.github.anky209e.project-manager '{"filter":"@dirty"}']])
   ```

   (`{ panel = "io.github.anky209e.project-manager" }` delegates to
   `omarchy-shell shell toggle io.github.anky209e.project-manager`.)

   If you want to reuse a shortcut that Omarchy already binds (for example
   `SUPER + CTRL + P`, which defaults to the Power menu), use `o.rebind(...)`
   instead of `o.bind(...)`:

   ```lua
   o.rebind("SUPER + CTRL + P", "Project manager", { panel = "io.github.anky209e.project-manager" })
   ```

3. Reload and validate Hyprland configuration:

   ```sh
   hyprctl reload && hyprctl configerrors
   ```

   You should see no errors reported by `hyprctl configerrors`, and the new
   shortcuts will appear in Omarchy's keybindings cheatsheet (`SUPER + K`).

4. **(Optional) First-time plugin config** — Project Manager scans `~/Projects`
   automatically with zero config. To add more roots or custom projects/editors,
   open the overlay and press `Ctrl+,` to seed `~/.config/omarchy/project-manager.json`
   from `config.example.json` and open it in your editor. You can also target the
   layer namespace `omarchy-project-manager` in `~/.config/hypr/looknfeel.lua` if you
   want custom layer animations or blur rules.

### Update

```sh
omarchy plugin update io.github.anky209e.project-manager
```

### Remove

```sh
omarchy plugin remove io.github.anky209e.project-manager
```

Removal deletes the plugin folder only. Your config
(`~/.config/omarchy/project-manager.json`), frecency state
(`~/.local/state/omarchy/project-manager/usage.json`), and preferences
(`~/.local/state/omarchy/project-manager/preferences.json`) are left untouched.

## Requirements

- Omarchy shell with third-party plugins enabled (Quattro).
- `bash`, `git`, `jq` (for the scan helper), `setsid` (for managed tasks).
- Standard Omarchy/Arch tools: GNU coreutils, findutils, grep, sed, awk, and util-linux.
- For GUI and terminal actions: `uwsm-app`, `xdg-open`, `xdg-terminal-exec`,
  `omarchy-launch-editor`, and `omarchy-launch-browser`.
- Optional: `wl-copy` for clipboard actions; `lazygit` for its Git action;
  your chosen editors and task tools (npm, Cargo, Make, Just, and others).
  Actions explain which tools are missing.

No sudo or pkexec is required. There are no install hooks, automatic dependency
installations, or telemetry. Discovery reads local directories and Git metadata.
Discovery exports only sanitized public repository links: URL user information,
query strings, and fragments are removed without changing Git config.
Cloning contacts the repository you request. Explicitly launched tasks may use
the network, install project dependencies, or change project files according to
the command. They run with your normal user permissions. The plugin writes its
own state files and creates/clones projects only when you request it; it does
not edit Hyprland bindings or the Omarchy shell configuration.

## Release notes

Version 1.1.0 adds persistent project preferences, grouped actions, and managed
task output. See [CHANGELOG.md](CHANGELOG.md) for fixes and migration notes.
Marketplace update preparation is documented in [docs/marketplace.md](docs/marketplace.md).
The dependency review remains incomplete; see [docs/security-review.md](docs/security-review.md)
for the remote-credential fix and remaining scope.

## Development

Clone and validate the source without changing your installed plugin:

```sh
git clone https://github.com/Anky209e/omarchy-project_manager.git ~/Projects/omarchy-project_manager
cd ~/Projects/omarchy-project_manager
omarchy plugin validate .
```

To test your working copy live in the Omarchy shell via symlink (backing up any
existing installation and restoring it on `unlink`):

```sh
./scripts/dev-link.sh link     # symlink into ~/.config/omarchy/plugins, enable & reload
./scripts/dev-link.sh reload   # validate and hot-reload edits in the running shell
./scripts/dev-link.sh toggle   # summon/hide the overlay to test interactively
./scripts/dev-link.sh unlink   # remove symlink and restore any backed-up install
```

> Note: `omarchy plugin validate` rejects symlinks *inside* a plugin folder (so
> never commit or place symlinks inside the repo), whereas symlinking the
> top-level plugin folder with `dev-link.sh` lets Omarchy's registry scan and
> reload your working tree cleanly. After changing a `keepLoaded` plugin without
> `dev-link.sh reload`, run `omarchy restart shell` (or `omarchy-shell shell reloadPlugins`).

Run all local checks in one command before pushing:

```sh
./scripts/check-local.sh
```

Or pass `--quick` for fast unit/syntax checks only, `--screenshots /tmp/project-manager-preview`
to inspect rendered UI states, or `--write-dist` to refresh `dist/`.

Individual regression checks from the repository root:

```sh
python3 -m unittest discover -s tests
node --test tests/store.test.js
bash -n project-manager.sh task-runner.sh
```

The tests use temporary local repositories and stub tools. For UI checks on a
machine with Qt Test and Quickshell installed:

```sh
QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME= QT_QUICK_CONTROLS_STYLE=Basic \
  /usr/lib/qt6/bin/qmltestrunner -input tests/qml
python3 tests/run_overlay_smoke.py --screenshots /tmp/project-manager-preview
```

The smoke test isolates HOME and configuration, substitutes the Wayland window
host for headless rendering, and runs the production controller, file I/O,
scanner, and task runner. It checks preferences across new instances, stdout /
stderr, failure status, rerun, cancellation, and prompts with no search results.
It also checks group persistence, workspace launch, and resume using stub editors
and terminal launchers. Native layer-shell placement
and compositor focus still need an interactive check.

## Keybindings

| Key | Action |
| --- | --- |
| `SUPER + ALT + P` | Toggle the overlay |
| type | Filter projects |
| `Up` / `Down` | Move selection (or the action list when focused) |
| `Right` / `Tab` | Focus the action list |
| `Left` / `Shift+Tab` | Back to the project list |
| `Enter` | Open the highlighted action (default: editor) |
| `Shift+Enter` | Open a terminal in the project (or run highlighted task in terminal) |
| `Alt+Enter` | Open the file manager |
| `Ctrl+E` | Cycle and remember the editor for the current project |
| `Ctrl+Shift+E` | Open the editor picker (or reset to default) |
| `Ctrl+P` | Pin or unpin the current project |
| `Ctrl+U` | Resume the most recently used project in its saved editor |
| `Ctrl+W` | Open the workspace or choose its startup tasks on first use |
| `Ctrl+Shift+W` | Configure the current project's workspace |
| `Ctrl+M` | Add the current project to a new or existing group |
| `Ctrl+O` | Show the latest task output (again to return) |
| `Ctrl+X` | Stop the managed task while viewing output |
| `Ctrl+Enter` | Rerun the last task while viewing output |
| `Ctrl+G` | Open the repository in the browser |
| `Ctrl+Shift+G` | Open the repo in lazygit |
| `Ctrl+Y` | Copy the project path |
| `Ctrl+N` | New project (create folder with `git init`, paste a path, or switch to Add existing folder) |
| `Ctrl+Shift+N` | Add an existing project folder (type/tab-complete or pick with `zenity`) |
| `Ctrl+L` | Clone a repository (live output in task console) |
| `Ctrl+R` | Rescan projects |
| `Ctrl+,` | Open `~/.config/omarchy/project-manager.json` in your editor |
| `Ctrl+1`..`Ctrl+9` | Run the nth task |
| `PageUp` / `PageDown`, `Home` / `End` | Jump within the list |
| `Esc` | Clear the filter, then leave the actions, then close |
| mouse | Hover/click select; double-click opens the default action |

Filter tokens: `@dirty`, `@pinned`, `@git`, `group:<name>`, and `type:<name>` can be
combined with fuzzy search terms (e.g. `@dirty api`).

## Configuration

User config: `~/.config/omarchy/project-manager.json` (optional; see
`config.example.json`). Everything has sensible defaults, and the file is
watched — saving it reloads live. Frecency state is kept separately in
`~/.local/state/omarchy/project-manager/usage.json`.

```json
{
  "version": 1,
  "defaultEditor": "omarchy",
  "scale": 0,
  "taskMode": "managed",
  "discovery": {
    "enabled": true,
    "roots": ["~/Projects", "~/Work", "~/dev"],
    "maxDepth": 3,
    "exclude": ["node_modules", ".git", ".venv", "dist", "build", "target"]
  },
  "editors": {
    "omarchy": { "label": "Default editor", "command": "omarchy-launch-editor", "args": ["{path}"], "kind": "direct" },
    "vscode":  { "label": "VS Code", "command": "code", "args": ["{path}"], "kind": "gui" },
    "nvim":    { "label": "Neovim",  "command": "nvim", "args": ["{path}"], "kind": "terminal" },
    "godot":   { "label": "Godot",   "command": "godot", "args": ["--path", "{path}", "--editor"], "kind": "gui" }
  },
  "projects": [
    {
      "name": "omarchy-project_manager",
      "path": "~/Projects/omarchy-project_manager",
      "editor": "nvim",
      "tags": ["omarchy", "qml"],
      "pinned": true,
      "group": "Workbench",
      "workspace": { "tasks": ["Validate", "Git status"] },
      "tasks": {
        "Validate": "omarchy plugin validate .",
        "Git status": "git status"
      }
    }
  ]
}
```

### Fields

- **`discovery.enabled`** — turn auto-discovery off to use only `projects`.
- **`discovery.roots`** — directories to scan (supports `~`).
- **`discovery.maxDepth`** — recursion depth (minimum 1).
- **`discovery.exclude`** — directory names to skip anywhere in the tree.
- **`defaultEditor`** — editor id used when a project doesn't specify one. The
  built-in `omarchy` editor delegates to `omarchy-launch-editor`, so it follows
  your Omarchy default. A project with a `project.godot` still opens in Godot
  (when installed) unless it sets its own `editor`.
- **`scale`** — UI scale for the overlay. `0` (default) auto-scales by logical
  screen height so it stays comfortable on 1440p/4K displays (`1080p` → `1.0`,
  `1440p` → `1.33`, capped at `1.6`); set a number to force a fixed multiplier.
- **`taskMode`** — `"managed"` (default) captures output in the overlay and offers
  Stop and Rerun. `"terminal"` opens an interactive terminal; `"background"`
  launches detached. Legacy `tasksInTerminal: true/false` maps to terminal/background
  unless `taskMode` is set explicitly. Editors and lazygit still open externally.
- **Project groups** — type an existing group name or create one with `Ctrl+M`.
  Use **Remove from group** in the Project actions to clear membership. Groups
  sort alphabetically above ungrouped projects, with pins first within each
  section. A project belongs to one group. Configured projects can set a default
  `group`, which the saved membership overrides.
- **Workspaces** — use **Configure workspace** to select startup tasks and save
  them in project preferences. Clear every selection to disable the workspace.
  In JSON, `workspace.tasks` can set defaults using exact configured or
  auto-detected task names. **Open workspace** launches the current
  editor and starts each listed task in its own terminal in the project
  directory. The overlay checks that the editor and task tools are available
  before launching. Workspace terminals run independently of the managed task console.
- **Saved preferences** — pins, editor choices, and project group membership live in
  `~/.local/state/omarchy/project-manager/preferences.json` and override project
  config fields. Deleting this file restores configured defaults. An explicit
  unpin overrides `pinned: true` in config; unknown editor IDs fall back to config.
- **Task output** — the latest managed run is retained in memory (up to 128K characters),
  including failures. Output is plain text; commands that require interactive
  input should use `taskMode: "terminal"`. Cancellation sends TERM to the task's
  process group, then KILL after a short grace period. Deliberately detached
  processes are outside that group. Task history is cleared when the shell restarts.
- **`editors[id]`** — `{ label, command, args, kind }`. `kind` is `"gui"` (launch
  via `uwsm-app`), `"terminal"` (run inside `xdg-terminal-exec`), or `"direct"`
  (run the command as-is, e.g. a launcher wrapper). `{path}` in `args` is
  replaced with the project path.
- **`projects[]`** — `{ name?, path, editor?, tags?, pinned?, tasks? }`. `path`
  supports `~`; `name` defaults to the basename. `pinned` projects always sort
  first. `tasks` is a name→command map (or a list of `{name, command}`).

## How it works

| File | Role |
| --- | --- |
| `ProjectManager.qml` | The overlay: window, list, detail/actions pane, key handling, processes and file I/O. |
| `ActionMenu.qml` | Grouped actions, keyboard selection, and disabled explanations. |
| `TaskConsole.qml` / `OverlayButton.qml` | Task output and reusable overlay controls. |
| `TaskRunner.qml` / `task-runner.sh` | Managed task lifecycle, bounded output, and process group cancellation. |
| `ProjectStore.js` | All pure logic (config normalization, scan args, parsing, merge/rank/filter, action + command building, frecency). No Qt types, so it is unit-testable with plain `node`. |
| `project-manager.sh` | Scan helper: walks the roots, reports git branch/dirty/ahead/behind and remote, detects project types (`package.json`, `Cargo.toml`, `go.mod`, …) and generates tasks from `package.json` scripts / `Makefile` / `justfile` / tool markers, and lists which editor/action commands exist on `$PATH`. Emits JSON. |
| `manifest.json` | Plugin manifest (`overlay` kind, `keepLoaded`). |
| `config.example.json` | Sample user config. |

Architecture: `ProjectManager.qml` owns side effects; every decision — what to
scan, how to rank, which command to run — is delegated to `ProjectStore.js`,
which the QML imports as `Store`. `project-manager.sh` is invoked only to do
filesystem + git discovery in one fast pass.

## License

[MIT](LICENSE) © 2026 Ankit Kumar (anky209e)
