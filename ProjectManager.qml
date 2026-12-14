pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Controls
import qs.Commons as Commons
import qs.Ui
import "ProjectStore.js" as Store

Item {
  id: root

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property string home: Quickshell.env("HOME")
  property bool opened: false
  property string filterText: ""
  property int selectedIndex: 0
  property int actionIndex: 0
  property string focusArea: "projects"
  property bool cursorActive: false
  property bool scanning: false
  property bool scanPending: false
  property bool scanStale: false
  property bool scannedOnce: false
  property bool scanFinished: false
  property bool usageLoaded: false
  property bool resumePending: false
  property string statusText: ""
  property bool statusSticky: false
  property string promptError: ""
  property string lastScanRaw: ""
  property string lastSavedPrefsText: ""
  property string lastSavedUsageText: ""

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  // "list" = normal browse; "prompt" = prompt input/picker; "output" = task console.
  property string mode: "list"
  property string promptTitle: ""
  property string promptText: ""
  property string promptKind: ""
  property string promptProjectPath: ""
  property string promptRoot: ""
  property int promptIndex: -1
  property var workspaceSelection: []
  property string dirExistsPath: ""
  property var dirSubfolders: []
  property string pendingSelectPath: ""
  property string folderPickerStartPath: ""
  property string folderPickerPrevText: ""
  readonly property var promptOptions: {
    if (root.promptKind === "project-group") {
      return Store.matchingGroups(root.projects, root.promptText).map(function (name) {
        return {group: "Existing groups", label: name, value: name}
      })
    }
    if (root.promptKind === "select-editor") {
      var edProject = root.projects.find(function (entry) { return entry.path === root.promptProjectPath })
      if (!edProject) return []
      var currentOverride = edProject.editor || ""
      var opts = [{
        group: "Editor",
        value: "",
        label: (currentOverride === "" ? "✓  " : "○  ") + "Auto / Default"
      }]
      var ids = Store.availableEditors(root.config, root.availableCommands)
      for (var i = 0; i < ids.length; i++) {
        var id = ids[i]
        var ed = root.config.editors[id]
        opts.push({
          group: "Editor",
          value: id,
          label: (currentOverride === id ? "✓  " : "○  ") + (ed ? ed.label : id)
        })
      }
      return opts
    }
    if (root.promptKind === "new-project") {
      var newOpts = []
      var roots = Store.configuredRoots(root.config, root.home)
      if (roots.length > 1) {
        for (var rIdx = 0; rIdx < roots.length; rIdx++) {
          var r = roots[rIdx]
          var selected = (root.promptRoot || roots[0]) === r
          newOpts.push({group: "Destination folder", value: r, label: (selected ? "✓  " : "○  ") + root.displayHomePath(r)})
        }
      }
      newOpts.push({group: "Or add existing", label: "Add existing folder…", addFolder: true})
      return newOpts
    }
    if (root.promptKind === "clone") {
      var cloneRoots = Store.configuredRoots(root.config, root.home)
      if (cloneRoots.length <= 1) return []
      return cloneRoots.map(function (cr) {
        var cSel = (root.promptRoot || cloneRoots[0]) === cr
        return {group: "Destination folder", value: cr, label: (cSel ? "✓  " : "○  ") + root.displayHomePath(cr)}
      })
    }
    if (root.promptKind === "add-folder") {
      var folderOpts = []
      if (root.dirExistsPath) {
        folderOpts.push({
          group: "Selected folder",
          label: "✓  Add folder: " + root.displayHomePath(root.dirExistsPath),
          value: root.dirExistsPath,
          useCurrent: true
        })
      }
      if (Store.commandAvailable("zenity", root.availableCommands)) {
        folderOpts.push({
          group: "System picker",
          label: "Browse with folder picker…",
          browseFolder: true
        })
      }
      for (var sIdx = 0; sIdx < root.dirSubfolders.length; sIdx++) {
        var subPath = root.dirSubfolders[sIdx]
        var subName = Store.basename(subPath)
        folderOpts.push({
          group: "Subfolders",
          label: "▸  " + subName + "/",
          value: subPath,
          descend: true
        })
      }
      return folderOpts
    }
    if (root.promptKind === "workspace-setup") {
      var project = root.projects.find(function (entry) { return entry.path === root.promptProjectPath })
      if (!project) return []
      var names = project.tasks.filter(function (task) { return !!task.command })
        .map(function (task) { return task.name })
      root.workspaceSelection.forEach(function (name) {
        if (names.indexOf(name) === -1) names.push(name)
      })
      var options = names.map(function (name) {
        var selected = root.workspaceSelection.indexOf(name) !== -1
        return {group: "Startup tasks", value: name, label: (selected ? "✓  " : "○  ") + name}
      })
      options.push({group: "Workspace", label: "Save workspace", save: true})
      return options
    }
    return []
  }

  property var config: Store.defaultConfig()
  property var scanned: []
  property var projects: []
  property var displayProjects: []
  property bool hasGroupedProjects: false
  property var actions: []
  readonly property var emptyActions: {
    var list = []
    if (root.filterText) {
      list.push({id: "clear-search", kind: "empty", group: "Search",
        label: strings.t("empty.clearSearch", "Clear search"), hint: "Esc", enabled: true})
    }
    list.push({id: "global-new", kind: "empty", group: "Actions",
      label: strings.t("empty.newProject", "New project"), hint: "Ctrl N", enabled: true})
    list.push({id: "global-add-folder", kind: "empty", group: "Actions",
      label: strings.t("empty.addFolder", "Add existing folder"), hint: "Ctrl ⇧N", enabled: true})
    list.push({id: "global-clone", kind: "empty", group: "Actions",
      label: "Clone repository", hint: "Ctrl L", enabled: true})
    var recent = Store.lastUsedProject(root.projects, root.usage)
    list.push({id: "global-resume", kind: "empty", group: "Actions",
      label: "Resume last project", hint: "Ctrl U",
      enabled: recent !== null,
      disabledReason: recent ? "" : strings.t("status.noRecentProject", "No recent project found")})
    list.push({id: "global-rescan", kind: "empty", group: "Actions",
      label: strings.t("empty.rescan", "Rescan"), hint: "Ctrl R", enabled: true})
    var canEditCfg = Store.openConfigCommand(root.configPath, root.exampleConfigPath, root.config, root.availableCommands, root.resolvedCommands) !== null
    list.push({id: "global-config", kind: "empty", group: "Actions",
      label: "Open plugin config", hint: "Ctrl ,",
      enabled: canEditCfg,
      disabledReason: canEditCfg ? "" : strings.t("status.noConfigEditor", "No installed editor available to open config")})
    return list
  }
  property var usage: ({})
  property var availableCommands: []
  property var resolvedCommands: ({})
  property var preferences: ({version: 1, projects: {}})
  property bool stateReady: false
  property bool preferencesLoaded: false

  readonly property string scriptPath: {
    var u = Qt.resolvedUrl("project-manager.sh").toString()
    u = u.replace(/^file:\/\//, "")
    try { u = decodeURIComponent(u) } catch (e) {}
    return u
  }
  readonly property string exampleConfigPath: {
    var u = Qt.resolvedUrl("config.example.json").toString()
    u = u.replace(/^file:\/\//, "")
    try { u = decodeURIComponent(u) } catch (e) {}
    return u
  }
  property string configPath: root.home + "/.config/omarchy/project-manager.json"
  property string stateDir: root.home + "/.local/state/omarchy/project-manager"
  property string usagePath: root.stateDir + "/usage.json"
  property string preferencesPath: root.stateDir + "/preferences.json"
  property string scanCachePath: root.stateDir + "/scan-cache.json"
  readonly property int maxScanBytes: 2097152
  readonly property int maxProjectErrorBytes: 4096

  // Shares the [menu] surface tokens, so themes that style the menu also style
  // this overlay.
  property color background: Commons.Color.menu.background
  property color foreground: Commons.Color.menu.text
  property color border: Commons.Color.menu.border
  property var borderSpec: Commons.Border.surfaceSpec("menu", "border", border, Math.max(1, root.sp(2)))
  property color scrim: Commons.Color.menu.scrim
  property color selectedBackground: Commons.Color.menu.selectedBackground
  property color surface: Commons.Util.alpha(root.foreground, 0.08)
  property color divider: Commons.Util.alpha(root.foreground, 0.24)
  property color selectionBorder: Commons.Color.menu.selectedBorder.a > 0
    ? Commons.Color.menu.selectedBorder : Commons.Util.alpha(root.selectedText, 0.75)
  property color selectedText: Commons.Color.menu.selectedText
  property color accent: Commons.Color.accent
  property color urgent: Commons.Color.urgent
  // Per-monitor scale. The shell's global font tokens are tuned for the bar;
  // on a larger / higher-resolution display the same pixel sizes read much
  // smaller. Scale this overlay by logical screen height (1080p -> 1.0), or by
  // an explicit numeric `scale` in the config file (0 = auto).
  readonly property real uiScale: {
    var s = root.config ? root.config.scale : 0
    if (typeof s === "number" && s > 0) return Math.min(3, s)
    var h = panel.screen ? panel.screen.height : 0
    return h > 0 ? Math.max(1, Math.min(1.6, h / 1080)) : 1
  }
  readonly property int fTitle: Math.max(1, Math.round(Commons.Style.font.title * uiScale))
  readonly property int fHeading: Math.max(1, Math.round(Commons.Style.font.heading * uiScale))
  readonly property int fBody: Math.max(1, Math.round(Commons.Style.font.body * uiScale))
  readonly property int fCaption: Math.max(1, Math.round(Commons.Style.font.caption * uiScale))
  readonly property int fDisplay: Math.max(1, Math.round(Commons.Style.font.displayLarge * uiScale))
  readonly property int sXs: Math.max(1, Math.round(Commons.Style.spacing.xs * uiScale))
  readonly property int sSm: Math.max(1, Math.round(Commons.Style.spacing.sm * uiScale))
  readonly property int sMd: Math.max(1, Math.round(Commons.Style.spacing.md * uiScale))
  readonly property int sPanelPad: Math.max(1, Math.round(Commons.Style.spacing.panelPadding * uiScale))
  readonly property int sControlY: Math.max(1, Math.round(Commons.Style.spacing.controlPaddingY * uiScale))

  function sp(px) {
    var v = Number(px) * uiScale * Commons.Style.effectiveSpacingScale
    return v <= 0 ? 0 : Math.max(1, Math.round(v))
  }

  property string fontFamily: Commons.Style.font.family
  readonly property int cornerRadius: Math.max(0, Math.round(Commons.Style.cornerRadius * uiScale))
  readonly property int innerRadius: 0
  property int contentMargin: root.sMd
  property int headerHeight: Math.max(root.sp(34), root.fHeading + root.sControlY * 2)
  property int contentSpacing: root.sSm
  property int cardWidth: panel.width > 0
    ? Math.min(root.sp(1040), Math.max(root.sp(360), panel.width - Commons.Style.gapsOut * 2))
    : root.sp(1040)
  property int cardHeight: panel.height > 0
    ? Math.min(root.sp(640), Math.max(root.sp(280), panel.height - Commons.Style.gapsOut * 2))
    : root.sp(640)
  property int rowHeight: Math.max(root.sp(68), root.fTitle + root.fCaption * 2 + root.sXs * 2 + root.sControlY)
  property int actionRowHeight: Math.max(root.sp(30), root.fBody + root.sControlY)
  property int footerHeight: Math.max(root.sp(26), root.fCaption + root.sControlY * 2)

  readonly property var currentProject: root.projectAt(root.selectedIndex)

  readonly property var activeActions: root.currentProject ? root.actions : root.emptyActions

  readonly property bool hasLazygitAction: {
    for (var i = 0; i < root.actions.length; i++) {
      if (root.actions[i].id === "git:lazygit") return true
    }
    return false
  }

  function displayHomePath(path) {
    var p = String(path || "")
    if (root.home && p === root.home) return "~"
    if (root.home && p.indexOf(root.home + "/") === 0) return "~" + p.slice(root.home.length)
    return p
  }

  function hasAddedPreferences(prefs) {
    var projects = prefs && prefs.projects ? prefs.projects : {}
    for (var k in projects) {
      if (projects[k] && projects[k].added) return true
    }
    return false
  }

  function refreshFolderSuggestions() {
    if (root.mode !== "prompt" || root.promptKind !== "add-folder") return
    var expanded = Store.expandPath(root.promptText.trim() || "~/", root.home)
    if (!expanded || expanded.charAt(0) !== "/") {
      root.dirExistsPath = ""
      root.dirSubfolders = []
      return
    }
    var script = 'p="$1"; cur="$p"; prefix=""; '
      + 'if [[ ! -d $cur ]]; then cur=$(dirname -- "$p"); prefix=$(basename -- "$p"); fi; '
      + '[[ -d $cur ]] || exit 0; '
      + 'real=$(realpath -e -- "$cur" 2>/dev/null) || exit 0; '
      + 'printf "DIR\\t%s\\n" "$real"; count=0; '
      + 'while IFS= read -r -d "" entry; do '
      + 'base=${entry##*/}; '
      + 'if [[ -n $prefix ]]; then [[ ${base,,} == "${prefix,,}"* ]] || continue; '
      + 'else [[ $base == .* ]] && continue; fi; '
      + 'printf "SUB\\t%s\\n" "$entry"; '
      + '((++count >= 40)) && break; '
      + 'done < <(find "$real" -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null | sort -z)'
    dirListProc.nextCommand = ["bash", "-c", script, "project-manager", expanded]
    dirScanTimer.restart()
  }

  function submitAddFolder(rawPath) {
    var cmd = Store.addFolderCommand(root.home, rawPath)
    if (!cmd) {
      root.promptError = strings.t("prompt.invalidFolder", "Enter a folder path starting with ~/ or /")
      promptInput.forceActiveFocus()
      return
    }
    if (addFolderProc.running || projectProc.running) {
      root.setStatus(strings.t("status.opRunning", "A project operation is already running"))
      return
    }
    addFolderProc.command = cmd.argv
    addFolderProc.running = true
  }

  function launchFolderPicker() {
    if (!Store.commandAvailable("zenity", root.availableCommands) || folderPickerProc.running) return
    var startDir = root.dirExistsPath || Store.expandPath(root.promptText.trim(), root.home)
    if (!startDir || startDir.charAt(0) !== "/") startDir = Store.defaultRoot(root.config, root.home)
    root.folderPickerStartPath = startDir.replace(/\/+$/, "") + "/"
    root.folderPickerPrevText = root.promptText
    root.opened = false
    folderPickerProc.command = ["zenity", "--file-selection", "--directory", "--title=Add existing project folder", "--filename=" + root.folderPickerStartPath]
    folderPickerProc.running = true
  }

  function projectAt(index) {
    return (index >= 0 && index < root.displayProjects.length) ? root.displayProjects[index] : null
  }

  function setStatus(text, sticky) {
    root.statusText = text || ""
    root.statusSticky = !!sticky
    if (root.statusText && !root.statusSticky) statusTimer.restart()
    else statusTimer.stop()
  }

  function open(payloadJson) {
    var payload = null
    try { payload = JSON.parse(String(payloadJson || "{}")) } catch (e) {}
    if (payload && payload.resume === true) {
      if (!root.resumeReady()) {
        root.resumePending = true
        if (!root.scanFinished && !root.scanning) root.runScan()
        return
      }
      if (root.resumeProject()) return
    }
    root.resumePending = false
    root.opened = true
    root.filterText = ""
    if (filterInput.text !== "") filterInput.text = ""
    root.selectedIndex = 0
    root.actionIndex = 0
    root.focusArea = "projects"
    root.cursorActive = true
    root.mode = "list"
    root.promptError = ""
    if (!root.statusSticky) root.setStatus("")
    root.disarmPointer()
    actionList.resetPointer()
    emptyActionList.resetPointer()

    if (payload && typeof payload.filter === "string") {
      root.filterText = payload.filter
      if (filterInput.text !== payload.filter) filterInput.text = payload.filter
    }

    root.rebuild(false)
    root.scanStale = false
    if (!root.scanning) root.runScan()
    Qt.callLater(function () { keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.resumePending = false
    root.opened = false
    root.mode = "list"
    root.promptKind = ""
    root.promptProjectPath = ""
    root.promptError = ""
    if (!root.statusSticky) root.setStatus("")
    promptInput.text = ""
    filterInput.focus = false
    promptInput.focus = false
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open("{}")
  }

  // ------------------------------------------------------------- config/io

  function loadConfig(raw) {
    root.config = Store.normalizeConfig(raw, root.home)
    root.runScan()
  }

  function loadUsage(raw) {
    root.usage = Store.parseUsage(raw)
    root.usageLoaded = true
    root.rebuild()
    root.resumeWhenReady()
  }

  function runScan() {
    if (root.scanning) {
      root.scanPending = true
      return
    }
    scanProc.command = Store.scanArgs(root.config, root.scriptPath, root.home, root.preferences)
    root.scanning = true
    scanProc.running = true
  }

  function onScanFinished(raw) {
    root.scanFinished = true
    if (typeof raw === "string" && raw.length > root.maxScanBytes) raw = ""
    var result = Store.parseScan(raw)
    if (!result) {
      root.setStatus(strings.t("status.scanFailed", "Scan failed"), true)
      root.resumeWhenReady()
      return
    }
    if (root.statusText === strings.t("status.scanFailed", "Scan failed")) root.setStatus("")
    if (root.scannedOnce && raw === root.lastScanRaw) {
      root.resumeWhenReady()
      return
    }
    root.lastScanRaw = raw
    root.scanned = result.projects
    root.availableCommands = result.availableCommands
    root.resolvedCommands = result.resolvedCommands || ({})
    root.scannedOnce = true
    if (root.stateReady) scanCacheFile.setText(raw)
    root.rebuild()
    root.resumeWhenReady()
  }

  function resumeReady() {
    return root.scanFinished && root.usageLoaded && root.preferencesLoaded
  }

  function resumeWhenReady() {
    if (!root.resumePending || !root.resumeReady()) return
    root.resumePending = false
    if (!root.resumeProject() && !root.opened) root.open("{}")
  }

  function resumeProject() {
    var project = Store.lastUsedProject(root.projects, root.usage)
    if (!project) {
      root.setStatus("No recent project found")
      return false
    }
    var editor = Store.actionsFor(project, root.config, root.availableCommands, project.editorId, root.resolvedCommands)[0]
    if (!editor || editor.kind.indexOf("editor-") !== 0 || !editor.enabled) {
      root.setStatus((editor && editor.disabledReason) || "No available editor for " + project.name)
      return false
    }
    root.launchProject(project, [Store.commandFor(editor, project, root.config, null, root.availableCommands, root.resolvedCommands).argv])
    return true
  }

  // ---------------------------------------------------------------- model

  function rebuild(preserveSelection) {
    var selectedPath = root.pendingSelectPath || (preserveSelection !== false && root.currentProject ? root.currentProject.path : "")
    var merged = Store.mergeProjects(root.scanned, root.config, root.home, root.preferences)
    merged = Store.applyPreferences(merged, root.preferences, root.config, root.availableCommands)
    root.projects = Store.rankProjects(merged, root.usage, Date.now())

    var grouped = Store.groupProjects(Store.filterProjects(root.projects, root.filterText))
    var visible = grouped.map(function (entry) { return entry.project })
    root.displayProjects = visible
    var hasGroups = grouped.some(function (entry) { return entry.section.length > 0 })
    root.hasGroupedProjects = hasGroups

    displayModel.clear()
    var prevSectionKey = null
    for (var i = 0; i < visible.length; i++) {
      var row = Store.projectRow(visible[i])
      var sec = grouped[i].section
      var secKey = sec ? "g:" + sec.toLowerCase() : "u:"
      var showSec = hasGroups && secKey !== prevSectionKey
      prevSectionKey = secKey
      displayModel.append({
        name: row.name,
        path: row.path,
        editorLabel: row.editorLabel,
        icon: row.icon,
        typeLabel: row.typeLabel,
        gitText: row.gitText,
        branch: row.branch,
        dirty: row.dirty,
        hasGit: row.hasGit,
        hasRemote: row.hasRemote,
        pinned: row.pinned,
        groupName: sec,
        showSection: showSec,
        projectIndex: i
      })
    }

    if (displayModel.count === 0) {
      root.selectedIndex = 0
    } else if (root.selectedIndex >= displayModel.count) {
      root.selectedIndex = displayModel.count - 1
    } else if (root.selectedIndex < 0) {
      root.selectedIndex = 0
    }

    if (selectedPath) {
      for (var j = 0; j < visible.length; j++) {
        var aliases = visible[j].aliases || []
        if (visible[j].path === selectedPath || aliases.indexOf(selectedPath) >= 0) {
          root.selectedIndex = j
          if (root.pendingSelectPath === selectedPath) root.pendingSelectPath = ""
          break
        }
      }
    }
    root.rebuildActions()
    Qt.callLater(function () {
      if (displayModel.count > 0) resultList.positionViewAtIndex(root.selectedIndex, ListView.Contain)
    })
  }

  function rebuildActions() {
    var project = root.currentProject
    if (!project) {
      root.actions = []
      root.actionIndex = 0
      return
    }
    var effective = project.editorId
    root.actions = Store.actionsFor(project, root.config, root.availableCommands, effective, root.resolvedCommands)
    if (root.actionIndex >= root.actions.length) root.actionIndex = Math.max(0, root.actions.length - 1)
    if (root.actionIndex < 0) root.actionIndex = 0
  }

  // ------------------------------------------------------------ navigation

  function select(delta) {
    if (displayModel.count === 0) return
    root.disarmPointer()
    root.focusArea = "projects"
    if (!cursorActive) {
      cursorActive = true
      selectedIndex = delta < 0 ? displayModel.count - 1 : 0
    } else {
      selectedIndex = (selectedIndex + delta + displayModel.count) % displayModel.count
    }
    root.rebuildActions()
    resultList.positionViewAtIndex(selectedIndex, ListView.Contain)
  }

  function selectAbsolute(index) {
    if (displayModel.count === 0) return
    root.disarmPointer()
    root.focusArea = "projects"
    root.cursorActive = true
    root.selectedIndex = Math.max(0, Math.min(index, displayModel.count - 1))
    root.rebuildActions()
    resultList.positionViewAtIndex(root.selectedIndex, ListView.Contain)
  }

  function selectAction(delta) {
    var list = root.activeActions
    if (list.length === 0) return
    root.focusArea = "actions"
    root.actionIndex = (root.actionIndex + delta + list.length) % list.length
    var view = root.currentProject ? actionList : emptyActionList
    view.positionViewAtIndex(root.actionIndex, ListView.Contain)
  }

  function applyFilter(nextFilter, keepInputFocus) {
    root.filterText = nextFilter
    if (filterInput.text !== nextFilter) filterInput.text = nextFilter
    root.selectedIndex = 0
    root.actionIndex = 0
    root.focusArea = "projects"
    root.cursorActive = true
    if (!root.statusSticky) root.setStatus("")
    root.disarmPointer()
    root.rebuild(false)
    if (!keepInputFocus) Qt.callLater(function () { keyCatcher.forceActiveFocus() })
  }

  function setFilter(nextFilter) {
    root.applyFilter(nextFilter, false)
  }

  function disarmPointer() {
    pointerGate.reset()
  }

  function selectFromPointer(index, item, mouse) {
    if (!pointerGate.moved(item, mouse)) return
    root.cursorActive = true
    root.focusArea = "projects"
    root.selectedIndex = index
    root.rebuildActions()
  }

  // --------------------------------------------------------------- actions

  function openConfig() {
    var cmd = Store.openConfigCommand(root.configPath, root.exampleConfigPath, root.config, root.availableCommands, root.resolvedCommands)
    if (!cmd) {
      root.setStatus(strings.t("status.noConfigEditor", "No installed editor available to open config"))
      return
    }
    root.setStatus("")
    root.close()
    Quickshell.execDetached(cmd.argv)
  }

  function runEmptyAction(action) {
    if (!action || action.enabled === false) {
      if (action && action.disabledReason) root.setStatus(action.disabledReason)
      return
    }
    if (action.id === "clear-search") root.setFilter("")
    else if (action.id === "global-new") root.openPrompt("new-project", strings.t("prompt.newProjectTitle", "New project"))
    else if (action.id === "global-add-folder") root.openPrompt("add-folder", strings.t("prompt.addFolderTitle", "Add existing folder"))
    else if (action.id === "global-clone") root.openPrompt("clone", strings.t("prompt.cloneTitle", "Clone repository URL"))
    else if (action.id === "global-resume") root.resumeProject()
    else if (action.id === "global-rescan") root.runScan()
    else if (action.id === "global-config") root.openConfig()
  }

  function runAction(action, forceTaskMode) {
    if (!action || action.enabled === false) return
    var project = root.currentProject
    if (!project) { root.runEmptyAction(action); return }

    if (action.kind === "pin") { root.togglePin(); return }
    if (action.kind === "cycle-editor") {
      root.promptProjectPath = project.path
      root.openPrompt("select-editor", strings.t("prompt.editorTitle", "Select editor"))
      return
    }
    if (action.id === "set-group") {
      root.promptProjectPath = project.path
      root.openPrompt("project-group", strings.t("prompt.groupTitle", "Project group"))
      return
    }
    if (action.id === "clear-group") { root.savePreference(project.path, "group", ""); return }
    if (action.id === "remove-manual") {
      root.scanned = root.scanned.filter(function (entry) {
        return entry.path !== project.path && (!entry.aliases || entry.aliases.indexOf(project.path) < 0)
      })
      root.savePreference(project.path, "added", false)
      root.runScan()
      return
    }
    if (action.kind === "workspace-setup") {
      root.promptProjectPath = project.path
      root.workspaceSelection = project.workspace ? project.workspace.tasks.slice() : []
      root.openPrompt("workspace-setup", strings.t("prompt.workspaceTitle", "Configure workspace"))
      return
    }
    if (action.kind === "workspace") { root.launchProject(project, action.commands); return }
    var command = Store.commandFor(action, project, root.config, forceTaskMode, root.availableCommands, root.resolvedCommands)
    if (!command) return

    if (command.managed) {
      if (taskRunner.busy) {
        root.setStatus(strings.t("status.taskBusy", "A task is already running · Stop it before starting another"))
      } else {
        root.setStatus("")
        taskConsole.followOutput = true
        taskRunner.start(command.managed)
        root.recordUsage(project.path)
      }
      root.mode = "output"
      return
    }
    if (action.kind === "copy") {
      root.close()
      Quickshell.execDetached(["bash", "-c", 'printf %s "$1" | wl-copy', "project-manager", project.path])
      return
    }
    var argv = command.argv || ["bash", "-lc", command.shell]
    if (action.kind === "github") {
      root.close()
      Quickshell.execDetached(argv)
    } else {
      root.launchProject(project, [argv])
    }
  }

  function launchProject(project, commands) {
    root.recordUsage(project.path)
    root.setStatus("")
    root.close()
    for (var i = 0; i < commands.length; i++) Quickshell.execDetached(commands[i])
  }

  // ---------------------------------------------------------------- prompt

  function openPrompt(kind, title) {
    root.mode = "prompt"
    root.promptKind = kind
    root.promptTitle = title
    root.promptError = ""
    root.promptRoot = Store.defaultRoot(root.config, root.home)
    root.dirExistsPath = ""
    root.dirSubfolders = []
    var initialText = ""
    if (kind === "add-folder") {
      initialText = root.displayHomePath(root.promptRoot || root.home)
      if (initialText && initialText.charAt(initialText.length - 1) !== "/") initialText += "/"
    }
    root.promptText = initialText
    promptInput.text = initialText
    root.promptIndex = (kind === "workspace-setup" || kind === "select-editor") ? 0 : -1
    if (kind === "add-folder") root.refreshFolderSuggestions()
    Qt.callLater(function () {
      if (root.mode !== "prompt") return
      if (root.promptKind === "workspace-setup" || root.promptKind === "select-editor")
        keyCatcher.forceActiveFocus()
      else {
        promptInput.forceActiveFocus()
        promptInput.cursorPosition = promptInput.text.length
      }
    })
  }

  function closePrompt() {
    dirScanTimer.stop()
    root.mode = "list"
    root.promptKind = ""
    root.promptProjectPath = ""
    root.promptRoot = ""
    root.promptText = ""
    root.promptError = ""
    root.dirExistsPath = ""
    root.dirSubfolders = []
    promptInput.text = ""
    keyCatcher.forceActiveFocus()
  }

  function movePromptSelection(delta) {
    if (!root.promptOptions.length) return
    var first = (root.promptKind === "workspace-setup" || root.promptKind === "select-editor") ? 0 : -1
    root.promptIndex = Math.max(first, Math.min(root.promptOptions.length - 1, root.promptIndex + delta))
    if (root.promptIndex >= 0) promptChoices.positionViewAtIndex(root.promptIndex, ListView.Contain)
  }

  function selectPromptOption(index) {
    var option = root.promptOptions[index]
    if (!option) return
    if (option.addFolder) {
      root.openPrompt("add-folder", strings.t("prompt.addFolderTitle", "Add existing folder"))
      return
    }
    if (option.browseFolder) {
      root.launchFolderPicker()
      return
    }
    if (option.useCurrent) {
      root.submitAddFolder(option.value)
      return
    }
    if (option.descend) {
      var nextPath = root.displayHomePath(option.value)
      if (nextPath && nextPath.charAt(nextPath.length - 1) !== "/") nextPath += "/"
      promptInput.text = nextPath
      promptInput.cursorPosition = promptInput.text.length
      root.promptIndex = -1
      promptInput.forceActiveFocus()
      return
    }
    if (root.promptKind === "project-group") {
      root.promptIndex = index
      root.acceptPrompt()
    } else if (root.promptKind === "select-editor") {
      root.savePreference(root.promptProjectPath, "editor", option.value)
      root.closePrompt()
    } else if (root.promptKind === "new-project" || root.promptKind === "clone") {
      root.promptRoot = option.value
      root.promptIndex = index
      promptInput.forceActiveFocus()
    } else if (option.save) {
      root.savePreference(root.promptProjectPath, "workspaceTasks", root.workspaceSelection)
      root.closePrompt()
    } else {
      var next = root.workspaceSelection.slice()
      var current = next.indexOf(option.value)
      if (current < 0) next.push(option.value)
      else next.splice(current, 1)
      root.workspaceSelection = next
      Qt.callLater(function () {
        if (root.promptKind === "workspace-setup" && root.promptIndex >= 0)
          promptChoices.positionViewAtIndex(root.promptIndex, ListView.Contain)
      })
    }
  }

  function acceptPrompt() {
    var kind = root.promptKind
    var selected = root.promptOptions[root.promptIndex]
    var value = kind === "project-group" && selected ? selected.value : root.promptText.trim()
    var path = root.promptProjectPath
    var targetRoot = root.promptRoot || Store.defaultRoot(root.config, root.home)
    if (!value) { root.closePrompt(); return }
    if (kind === "project-group") {
      root.closePrompt()
      root.savePreference(path, "group", Store.preferredGroup(value, root.projects))
      return
    }

    if (kind === "add-folder") {
      if (selected && selected.browseFolder) {
        root.launchFolderPicker()
        return
      }
      if (selected && selected.descend) {
        root.selectPromptOption(root.promptIndex)
        return
      }
      root.submitAddFolder((selected && selected.useCurrent) ? selected.value : value)
      return
    }

    if (kind === "new-project") {
      if (selected && selected.addFolder) {
        root.openPrompt("add-folder", strings.t("prompt.addFolderTitle", "Add existing folder"))
        return
      }
      if (value.charAt(0) === "/" || value === "~" || value.indexOf("~/") === 0) {
        root.submitAddFolder(value)
        return
      }
      var created = Store.newProjectCommand(root.config, root.home, value, targetRoot)
      if (!created) {
        root.promptError = strings.t("prompt.invalidName", "Invalid project name")
        promptInput.forceActiveFocus()
        return
      }
      if (projectProc.running) {
        root.closePrompt()
        root.setStatus(strings.t("status.opRunning", "A project operation is already running"))
        return
      }
      root.pendingSelectPath = created.path
      root.closePrompt()
      projectProc.command = created.argv
      root.setStatus(strings.t("status.creatingProject", "Creating project…"), true)
      projectProc.running = true
    } else if (kind === "clone") {
      var clone = Store.cloneCommand(root.config, root.home, value, targetRoot)
      if (!clone) {
        root.promptError = strings.t("prompt.invalidUrl", "Enter a valid git URL (https://, ssh://, git@, or local path)")
        promptInput.forceActiveFocus()
        return
      }
      root.closePrompt()
      if (!taskRunner.busy) {
        root.setStatus("")
        taskConsole.followOutput = true
        taskRunner.start(clone.managed)
        root.mode = "output"
        return
      }
      if (projectProc.running) {
        root.setStatus(strings.t("status.opRunning", "A project operation is already running"))
        return
      }
      projectProc.command = clone.argv
      root.setStatus("Cloning repository…", true)
      projectProc.running = true
    } else {
      root.closePrompt()
    }
  }

  function runFirstAction() {
    if (root.actions.length > 0) root.runAction(root.actions[0])
  }

  function runActionOfKind(kind, showReason) {
    for (var i = 0; i < root.actions.length; i++) {
      var action = root.actions[i]
      if (action.kind !== kind) continue
      if (action.enabled !== false) root.runAction(action)
      else if (showReason) root.setStatus(action.disabledReason || "Action unavailable")
      return
    }
  }

  function runActionById(id, showReason) {
    for (var i = 0; i < root.actions.length; i++) {
      var action = root.actions[i]
      if (action.id !== id) continue
      if (action.enabled !== false) root.runAction(action)
      else if (showReason) root.setStatus(action.disabledReason || "Action unavailable")
      return
    }
    if (id === "workspace" && showReason) {
      var setup = root.actions.find(function (action) { return action.id === "configure-workspace" })
      if (setup) root.runAction(setup)
      else root.setStatus("No tasks detected for this project")
    }
  }

  function runTaskByIndex(n) {
    var count = 0
    for (var i = 0; i < root.actions.length; i++) {
      var action = root.actions[i]
      if (action.kind === "task") {
        if (count === n) {
          if (action.enabled !== false) root.runAction(action)
          else root.setStatus(action.disabledReason || "Task unavailable")
          return
        }
        count++
      }
    }
  }

  function activateIndex(index) {
    if (index < 0 || index >= displayModel.count) return
    root.selectedIndex = index
    root.rebuildActions()
    root.runFirstAction()
  }

  function recordUsage(path) {
    root.usage = Store.recordUsage(root.usage, path, Date.now())
    var serialized = JSON.stringify(root.usage, null, 2) + "\n"
    root.lastSavedUsageText = serialized
    if (root.stateReady) usageFile.setText(serialized)
  }

  function savePreference(path, field, value) {
    if (!root.stateReady || !root.preferencesLoaded) {
      root.setStatus(strings.t("status.prefsNotReady", "Preferences are not ready yet"))
      return
    }
    if (!root.statusSticky) root.setStatus("")
    root.preferences = Store.updatePreference(root.preferences, path, field, value)
    var serialized = JSON.stringify(root.preferences, null, 2) + "\n"
    root.lastSavedPrefsText = serialized
    preferencesFile.setText(serialized)
    root.rebuild()
  }

  function togglePin() {
    var project = root.currentProject
    if (project) root.savePreference(project.path, "pinned", !project.pinned)
  }

  function cycleEditor() {
    var project = root.currentProject
    if (!project) return
    var ids = Store.availableEditors(root.config, root.availableCommands)
    if (ids.length === 0) return
    var index = ids.indexOf(project.editorId)
    root.savePreference(project.path, "editor", ids[(index + 1) % ids.length])
  }

  Component.onCompleted: initProc.running = true

  ListModel { id: displayModel }

  PointerMoveGate {
    id: pointerGate
    referenceItem: card
  }

  Timer {
    id: statusTimer
    interval: 4000
    onTriggered: if (!root.statusSticky) root.statusText = ""
  }

  // Make sure the state directory exists before the usage file is written.
  Process {
    id: initProc
    command: ["mkdir", "-p", root.stateDir]
    onExited: function (code) {
      root.stateReady = code === 0
      if (code !== 0) {
        root.setStatus(strings.t("status.stateDirFailed", "Cannot create preferences directory"), true)
        root.preferencesLoaded = true
        root.usageLoaded = true
        root.resumeWhenReady()
      }
    }
  }

  FileView {
    id: scanCacheFile
    path: root.stateReady ? root.scanCachePath : ""
    printErrors: false
    onLoaded: {
      if (root.scannedOnce) return
      var cachedRaw = text()
      if (!cachedRaw || cachedRaw.length > root.maxScanBytes) return
      var cached = Store.parseScan(cachedRaw)
      if (!cached) return
      root.lastScanRaw = cachedRaw
      root.scanned = cached.projects
      root.availableCommands = cached.availableCommands
      root.resolvedCommands = cached.resolvedCommands || ({})
      root.rebuild()
    }
  }

  FileView {
    id: preferencesFile
    path: root.stateReady ? root.preferencesPath : ""
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: {
      var content = text()
      if (content === root.lastSavedPrefsText && root.preferencesLoaded) {
        root.lastSavedPrefsText = ""
        return
      }
      root.lastSavedPrefsText = ""
      var hadAdded = root.hasAddedPreferences(root.preferences)
      root.preferences = Store.parsePreferences(content)
      root.preferencesLoaded = true
      if (root.hasAddedPreferences(root.preferences) !== hadAdded || root.hasAddedPreferences(root.preferences))
        root.runScan()
      root.rebuild()
      root.resumeWhenReady()
    }
    onLoadFailed: {
      if (root.stateReady) {
        root.preferences = Store.parsePreferences("")
        root.preferencesLoaded = true
        root.rebuild()
        root.resumeWhenReady()
      }
    }
    onSaveFailed: root.setStatus(strings.t("status.prefsSaveFailed", "Could not save project preferences"))
    onFileChanged: reload()
  }

  TaskRunner {
    id: taskRunner
    onFinished: {
      if (root.statusText === strings.t("status.taskBusy", "A task is already running · Stop it before starting another"))
        root.setStatus("")
      if (root.opened) root.runScan()
      else root.scanStale = true
    }
  }

  Process {
    id: copyProc
    property string payload: ""
    stdinEnabled: true
    command: ["wl-copy"]
    onStarted: { copyProc.write(copyProc.payload); copyProc.stdinEnabled = false }
    onExited: function (code, status) {
      root.setStatus(code === 0 && status === 0
        ? strings.t("status.copiedOutput", "Copied task output")
        : strings.t("status.copyFailed", "Could not copy output"))
    }
  }

  FileView {
    id: configFile
    path: root.configPath
    watchChanges: true
    printErrors: false
    onLoaded: root.loadConfig(text())
    onLoadFailed: root.loadConfig("")
    onFileChanged: reload()
  }

  FileView {
    id: usageFile
    path: root.stateReady ? root.usagePath : ""
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: {
      var content = text()
      if (content === root.lastSavedUsageText && root.usageLoaded) {
        root.lastSavedUsageText = ""
        return
      }
      root.lastSavedUsageText = ""
      root.loadUsage(content)
    }
    onLoadFailed: { if (root.stateReady) root.loadUsage("{}") }
    onFileChanged: reload()
  }

  Process {
    id: scanProc
    property string buffer: ""
    property bool overflow: false
    onStarted: {
      buffer = ""
      overflow = false
    }
    stdout: SplitParser {
      onRead: function (line) {
        if (scanProc.overflow) return
        if (scanProc.buffer.length + line.length + 1 > root.maxScanBytes) {
          scanProc.overflow = true
          scanProc.buffer = ""
          scanProc.signal(15)
          return
        }
        scanProc.buffer += line + "\n"
      }
    }
    stderr: SplitParser {
      onRead: function (line) { console.log("project-manager: " + line.slice(0, 512)) }
    }
    onExited: function (code, status) {
      var payload = (!scanProc.overflow && code === 0 && status === 0) ? scanProc.buffer : ""
      scanProc.buffer = ""
      scanProc.overflow = false
      root.scanning = false
      if (root.scanPending) {
        root.scanPending = false
        Qt.callLater(root.runScan)
      } else {
        root.onScanFinished(payload)
      }
    }
  }

  Process {
    id: projectProc
    property string errorOutput: ""
    onStarted: errorOutput = ""
    stderr: SplitParser {
      onRead: function (line) {
        if (projectProc.errorOutput.length >= root.maxProjectErrorBytes) return
        var clean = String(line).replace(/[\x00-\x1f\x7f]/g, "").trim()
        if (!clean) return
        var next = projectProc.errorOutput ? projectProc.errorOutput + "\n" + clean : clean
        projectProc.errorOutput = next.slice(0, root.maxProjectErrorBytes)
      }
    }
    onExited: function (exitCode, exitStatus) {
      if (exitCode === 0 && exitStatus === 0) {
        root.setStatus("")
        root.runScan()
      } else root.setStatus(projectProc.errorOutput.trim() || "Project operation failed")
    }
  }

  Process {
    id: addFolderProc
    property string outPath: ""
    property string errOutput: ""
    onStarted: { outPath = ""; errOutput = "" }
    stdout: SplitParser {
      onRead: function (line) {
        if (!addFolderProc.outPath && line) addFolderProc.outPath = String(line).replace(/\0/g, "").trim()
      }
    }
    stderr: SplitParser {
      onRead: function (line) {
        if (addFolderProc.errOutput.length < 512 && line) addFolderProc.errOutput += String(line).trim() + " "
      }
    }
    onExited: function (code, status) {
      if (code === 0 && status === 0 && addFolderProc.outPath) {
        var resolvedPath = addFolderProc.outPath
        root.pendingSelectPath = resolvedPath
        root.closePrompt()
        if (root.filterText) root.setFilter("")
        root.savePreference(resolvedPath, "added", true)
        root.runScan()
      } else {
        var msg = addFolderProc.errOutput.trim() || "Folder does not exist"
        if (root.mode !== "prompt")
          root.openPrompt("add-folder", strings.t("prompt.addFolderTitle", "Add existing folder"))
        root.promptError = msg
        Qt.callLater(function () {
          if (root.mode === "prompt") {
            promptInput.forceActiveFocus()
            promptInput.cursorPosition = promptInput.text.length
          }
        })
      }
    }
  }

  Timer {
    id: dirScanTimer
    interval: 50
    onTriggered: {
      if (root.mode !== "prompt" || root.promptKind !== "add-folder") return
      if (dirListProc.running) {
        dirListProc.pendingRestart = true
        return
      }
      dirListProc.command = dirListProc.nextCommand
      dirListProc.running = true
    }
  }

  Process {
    id: dirListProc
    property var nextCommand: []
    property bool pendingRestart: false
    property string foundDir: ""
    property var foundSubs: []
    onStarted: { foundDir = ""; foundSubs = [] }
    stdout: SplitParser {
      onRead: function (line) {
        var idx = line.indexOf("\t")
        if (idx < 0) return
        var kind = line.slice(0, idx)
        var val = line.slice(idx + 1)
        if (kind === "DIR") dirListProc.foundDir = val
        else if (kind === "SUB" && dirListProc.foundSubs.length < 40) dirListProc.foundSubs.push(val)
      }
    }
    onExited: function () {
      if (root.mode === "prompt" && root.promptKind === "add-folder") {
        root.dirExistsPath = dirListProc.foundDir
        root.dirSubfolders = dirListProc.foundSubs
      }
      if (dirListProc.pendingRestart) {
        dirListProc.pendingRestart = false
        dirScanTimer.restart()
      }
    }
  }

  Process {
    id: folderPickerProc
    property string pickedPath: ""
    onStarted: pickedPath = ""
    stdout: SplitParser {
      onRead: function (line) {
        if (!folderPickerProc.pickedPath && line) folderPickerProc.pickedPath = String(line).trim()
      }
    }
    onExited: function (code, status) {
      var chosen = (code === 0 && status === 0) ? folderPickerProc.pickedPath : ""
      root.opened = true
      if (chosen) {
        root.submitAddFolder(chosen)
      } else {
        root.openPrompt("add-folder", strings.t("prompt.addFolderTitle", "Add existing folder"))
        if (root.folderPickerPrevText) {
          promptInput.text = root.folderPickerPrevText
          promptInput.cursorPosition = promptInput.text.length
        }
      }
    }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "omarchy-project-manager"

    Rectangle {
      anchors.fill: parent
      color: root.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.close()
    }

    BorderSurface {
      id: card
      width: root.cardWidth
      height: root.cardHeight
      radius: root.cornerRadius
      anchors.centerIn: parent
      color: root.background
      borderSpec: root.borderSpec
      padding: 0

      MouseArea { anchors.fill: parent; onClicked: {} }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true

        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function (event) {
          var ctrlMod = event.modifiers & Qt.ControlModifier
          var altMod = event.modifiers & Qt.AltModifier
          var metaMod = event.modifiers & Qt.MetaModifier
          var navKey = Commons.Util.readingKey(event)

          if (root.mode === "prompt") {
            if (event.key === Qt.Key_Escape) {
              root.closePrompt()
              event.accepted = true
              return
            }
            if (root.promptKind !== "workspace-setup" && root.promptKind !== "select-editor") return
            if (root.promptKind === "workspace-setup" && ctrlMod && event.key === Qt.Key_S)
              root.selectPromptOption(root.promptOptions.length - 1)
            else if (event.key === Qt.Key_Up) root.movePromptSelection(-1)
            else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) root.movePromptSelection(1)
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space)
              root.selectPromptOption(root.promptIndex)
            else return
            event.accepted = true
            return
          }

          if (root.mode === "output") {
            if (event.key === Qt.Key_Escape || (ctrlMod && event.key === Qt.Key_O)) {
              root.mode = "list"
              keyCatcher.forceActiveFocus()
            } else if (ctrlMod && event.key === Qt.Key_X) taskRunner.cancel()
            else if (ctrlMod && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
              taskConsole.followOutput = true
              taskRunner.rerun()
            } else return
            event.accepted = true
            return
          }
          if (ctrlMod && event.key === Qt.Key_O) {
            if (taskRunner.state !== "idle") root.mode = "output"
            else root.setStatus(strings.t("status.noTaskOutput", "No task output yet"))
            event.accepted = true
            return
          }
          if (ctrlMod && event.key === Qt.Key_Comma) {
            root.openConfig()
            event.accepted = true
            return
          }
          if (ctrlMod && event.key === Qt.Key_W) {
            if (event.modifiers & Qt.ShiftModifier) root.runActionById("configure-workspace", true)
            else root.runActionById("workspace", true)
            event.accepted = true
            return
          }
          if (ctrlMod && event.key === Qt.Key_M) {
            root.runActionById("set-group", true)
            event.accepted = true
            return
          }
          if (ctrlMod && event.key === Qt.Key_U) {
            if (root.resumeReady()) root.resumeProject()
            else root.resumePending = true
            event.accepted = true
            return
          }
          if (ctrlMod && event.key === Qt.Key_P) {
            root.togglePin()
            event.accepted = true
            return
          }
          if (ctrlMod && event.key === Qt.Key_R) {
            root.runScan()
            event.accepted = true
            return
          }
          if (ctrlMod && (event.modifiers & Qt.ShiftModifier) && event.key === Qt.Key_N) {
            root.openPrompt("add-folder", strings.t("prompt.addFolderTitle", "Add existing folder"))
            event.accepted = true
            return
          }
          if (ctrlMod && event.key === Qt.Key_N) {
            root.openPrompt("new-project", strings.t("prompt.newProjectTitle", "New project"))
            event.accepted = true
            return
          }
          if (ctrlMod && event.key === Qt.Key_L) {
            root.openPrompt("clone", strings.t("prompt.cloneTitle", "Clone repository URL"))
            event.accepted = true
            return
          }
          if (ctrlMod && (event.modifiers & Qt.ShiftModifier) && event.key === Qt.Key_G) {
            root.runActionById("git:lazygit", true)
            event.accepted = true
            return
          }
          if (ctrlMod && event.key === Qt.Key_G) {
            root.runActionOfKind("github", true)
            event.accepted = true
            return
          }
          if (ctrlMod && event.key === Qt.Key_Y) {
            root.runActionOfKind("copy", true)
            event.accepted = true
            return
          }
          if (ctrlMod && (event.modifiers & Qt.ShiftModifier) && event.key === Qt.Key_E) {
            if (root.currentProject) {
              root.promptProjectPath = root.currentProject.path
              root.openPrompt("select-editor", strings.t("prompt.editorTitle", "Select editor"))
            }
            event.accepted = true
            return
          }
          if (ctrlMod && event.key === Qt.Key_E) {
            root.cycleEditor()
            event.accepted = true
            return
          }
          if (ctrlMod && event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
            root.runTaskByIndex(event.key - Qt.Key_1)
            event.accepted = true
            return
          }
          if (ctrlMod && event.key === Qt.Key_V && !filterInput.activeFocus) {
            filterInput.paste()
            event.accepted = true
            return
          }

          if (event.key === Qt.Key_Escape) {
            if (root.filterText) root.setFilter("")
            else if (root.focusArea === "actions") { root.focusArea = "projects"; root.actionIndex = 0; keyCatcher.forceActiveFocus() }
            else root.close()
            event.accepted = true
          } else if (filterInput.activeFocus && (
            navKey === Qt.Key_Left || navKey === Qt.Key_Right
            || event.key === Qt.Key_Home || event.key === Qt.Key_End
            || event.key === Qt.Key_Backspace || event.key === Qt.Key_Delete
            || (ctrlMod && (event.key === Qt.Key_A || event.key === Qt.Key_C || event.key === Qt.Key_V || event.key === Qt.Key_X))
            || (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127 && !ctrlMod && !altMod && !metaMod)
          )) {
            return
          } else if (Commons.Util.editsFilter(event, root.filterText)) {
            root.setFilter(Commons.Util.editedFilter(event, root.filterText))
            event.accepted = true
          } else if (event.key === Qt.Key_Tab || navKey === Qt.Key_Right) {
            if (root.activeActions.length > 0) {
              root.focusArea = "actions"
              keyCatcher.forceActiveFocus()
            }
            event.accepted = true
          } else if (event.key === Qt.Key_Backtab || navKey === Qt.Key_Left) {
            root.focusArea = "projects"
            keyCatcher.forceActiveFocus()
            event.accepted = true
          } else if (event.key === Qt.Key_Up) {
            keyCatcher.forceActiveFocus()
            if (root.focusArea === "actions") root.selectAction(-1)
            else root.select(-1)
            event.accepted = true
          } else if (event.key === Qt.Key_Down) {
            keyCatcher.forceActiveFocus()
            if (root.focusArea === "actions") root.selectAction(1)
            else root.select(1)
            event.accepted = true
          } else if (event.key === Qt.Key_PageUp) {
            keyCatcher.forceActiveFocus()
            if (root.focusArea === "actions") root.selectAction(-3)
            else root.select(-6)
            event.accepted = true
          } else if (event.key === Qt.Key_PageDown) {
            keyCatcher.forceActiveFocus()
            if (root.focusArea === "actions") root.selectAction(3)
            else root.select(6)
            event.accepted = true
          } else if (event.key === Qt.Key_Home) {
            if (root.focusArea === "actions") { root.actionIndex = 0; var hv = root.currentProject ? actionList : emptyActionList; hv.positionViewAtIndex(0, ListView.Beginning) }
            else root.selectAbsolute(0)
            event.accepted = true
          } else if (event.key === Qt.Key_End) {
            if (root.focusArea === "actions") { root.actionIndex = Math.max(0, root.activeActions.length - 1); var ev = root.currentProject ? actionList : emptyActionList; ev.positionViewAtIndex(root.actionIndex, ListView.End) }
            else root.selectAbsolute(displayModel.count - 1)
            event.accepted = true
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            var ctrl = event.modifiers & Qt.ControlModifier
            var shift = event.modifiers & Qt.ShiftModifier
            var alt = event.modifiers & Qt.AltModifier
            var focusedAction = root.focusArea === "actions" ? root.activeActions[root.actionIndex] : null
            if (ctrl) root.runActionOfKind("github", true)
            else if (shift && focusedAction && focusedAction.kind === "task") root.runAction(focusedAction, "terminal")
            else if (shift) root.runActionOfKind("terminal", true)
            else if (alt) root.runActionOfKind("files", true)
            else if (focusedAction) root.runAction(focusedAction)
            else if (root.currentProject) root.runFirstAction()
            else if (root.emptyActions.length > 0) root.runEmptyAction(root.emptyActions[0])
            event.accepted = true
          } else if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32
                     && event.text.charCodeAt(0) !== 127 && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
            root.setFilter(root.filterText + event.text)
            event.accepted = true
          }
        }
      }

      Item {
        id: contentRoot
        anchors.fill: parent
        Keys.priority: Keys.BeforeItem
        Keys.forwardTo: [keyCatcher]

        Column {
          anchors.fill: parent
          anchors.topMargin: card.contentTopInset
          anchors.rightMargin: card.contentRightInset
          anchors.bottomMargin: card.contentBottomInset
          anchors.leftMargin: card.contentLeftInset
          spacing: 0

          // ----------------------------------------------------- dwm top bar
          Rectangle {
            width: parent.width
            height: root.headerHeight
            color: root.surface

            // Inverse dwm mode block
            Rectangle {
              id: modeBlock
              anchors.left: parent.left
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              width: modeLabel.implicitWidth + root.sp(18)
              color: root.mode === "output"
                ? (taskRunner.state === "failed" ? root.urgent : root.accent)
                : (root.mode === "prompt" ? root.selectedText : root.accent)
              Text {
                id: modeLabel
                textFormat: Text.PlainText
                anchors.centerIn: parent
                text: root.mode === "output" ? "$ OUTPUT"
                  : (root.mode === "prompt" ? ": PROMPT" : "> PROJECTS")
                color: root.background
                font.family: root.fontFamily
                font.pixelSize: root.fCaption
                font.weight: Font.Bold
                font.letterSpacing: 0.6
              }
            }

            Item {
              anchors.left: modeBlock.right
              anchors.leftMargin: root.sp(10)
              anchors.right: clearFilterBtn.visible ? clearFilterBtn.left : (filterTagsRow.visible ? filterTagsRow.left : statusBlock.left)
              anchors.rightMargin: root.sp(8)
              anchors.verticalCenter: parent.verticalCenter
              height: parent.height

              Text {
                textFormat: Text.PlainText
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                visible: root.mode === "output" || root.filterText.length === 0
                text: root.mode === "output"
                  ? strings.t("header.taskOutput", "Task output")
                  : strings.t("search.placeholder", "Search projects… (name, path, @dirty, @pinned, group:)")
                color: root.foreground
                opacity: root.mode === "output" ? 0.9 : 0.56
                font.family: root.fontFamily
                font.pixelSize: root.fBody
                elide: Text.ElideRight
              }

              TextInput {
                id: filterInput
                objectName: "filterInput"
                anchors.fill: parent
                verticalAlignment: TextInput.AlignVCenter
                visible: root.mode !== "output"
                clip: true
                selectByMouse: true
                color: root.foreground
                selectionColor: root.selectedBackground
                selectedTextColor: root.selectedText
                font.family: root.fontFamily
                font.pixelSize: root.fBody
                Accessible.name: strings.t("search.placeholder", "Search projects")
                onTextChanged: {
                  if (text !== root.filterText) root.applyFilter(text, activeFocus)
                }
              }
            }

            OverlayButton {
              id: clearFilterBtn
              anchors.right: filterTagsRow.visible ? filterTagsRow.left : statusBlock.left
              anchors.rightMargin: root.sp(6)
              anchors.verticalCenter: parent.verticalCenter
              visible: root.mode !== "output" && root.filterText.length > 0
              text: "\u2715"
              subtle: true
              foreground: root.foreground
              background: root.background
              accent: root.accent
              fontFamily: root.fontFamily
              pixelSize: root.fCaption
              padding: root.sp(5)
              radius: root.innerRadius
              Accessible.name: strings.t("empty.clearSearch", "Clear search")
              onClicked: root.setFilter("")
            }

            // Dwm tag strip: clickable quick-filter tags separated by hairline rules
            Row {
              id: filterTagsRow
              anchors.right: statusBlock.left
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              visible: root.mode === "list" && root.projects.length > 0
              spacing: 0

              Rectangle { width: 1; height: parent.height; color: root.divider }
              OverlayButton {
                anchors.verticalCenter: parent.verticalCenter
                height: parent.height
                text: "PIN"
                active: Store.hasFilterToken(root.filterText, "@pinned")
                subtle: !active
                foreground: root.foreground; background: root.background; accent: root.accent
                fontFamily: root.fontFamily; pixelSize: root.fCaption
                padding: root.sp(8); radius: root.innerRadius
                onClicked: root.setFilter(Store.toggleFilterToken(root.filterText, "@pinned"))
              }
              Rectangle { width: 1; height: parent.height; color: root.divider }
              OverlayButton {
                anchors.verticalCenter: parent.verticalCenter
                height: parent.height
                text: "DIRTY"
                active: Store.hasFilterToken(root.filterText, "@dirty")
                subtle: !active
                foreground: root.foreground; background: root.background; accent: root.urgent
                fontFamily: root.fontFamily; pixelSize: root.fCaption
                padding: root.sp(8); radius: root.innerRadius
                onClicked: root.setFilter(Store.toggleFilterToken(root.filterText, "@dirty"))
              }
              Rectangle { width: 1; height: parent.height; color: root.divider }
              OverlayButton {
                anchors.verticalCenter: parent.verticalCenter
                height: parent.height
                text: "GIT"
                active: Store.hasFilterToken(root.filterText, "@git")
                subtle: !active
                foreground: root.foreground; background: root.background; accent: root.accent
                fontFamily: root.fontFamily; pixelSize: root.fCaption
                padding: root.sp(8); radius: root.innerRadius
                onClicked: root.setFilter(Store.toggleFilterToken(root.filterText, "@git"))
              }
            }

            Rectangle {
              id: statusBlock
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              width: Math.min(statusLabel.implicitWidth + root.sp(20), parent.width * 0.42)
              color: taskRunner.busy ? Commons.Util.alpha(root.accent, 0.16)
                : (root.statusText.length > 0 ? Commons.Util.alpha(root.urgent, 0.16) : "transparent")
              Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 1
                color: root.divider
              }
              Text {
                id: statusLabel
                textFormat: Text.PlainText
                anchors.fill: parent
                anchors.leftMargin: root.sp(10)
                anchors.rightMargin: root.sp(10)
                verticalAlignment: Text.AlignVCenter
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideRight
                text: taskRunner.busy ? strings.t("status.taskRunning", "● RUN · Ctrl O")
                  : (root.statusText.length > 0 ? root.statusText
                    : (root.scanning
                      ? (root.projects.length > 0
                        ? displayModel.count + "/" + root.projects.length + " ↻"
                        : strings.t("status.scanning", "SCANNING…"))
                      : displayModel.count + "/" + root.projects.length))
                color: taskRunner.busy ? root.accent
                  : (root.statusText.length > 0 ? root.urgent : root.foreground)
                opacity: taskRunner.busy || root.statusText.length > 0 ? 1 : 0.8
                font.family: root.fontFamily
                font.pixelSize: root.fCaption
                font.weight: taskRunner.busy || root.statusText.length > 0 ? Font.Bold : Font.Normal
              }
              MouseArea {
                anchors.fill: parent
                enabled: taskRunner.state !== "idle"
                cursorShape: Qt.PointingHandCursor
                onClicked: root.mode = "output"
              }
            }

            Rectangle {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              height: 1
              color: root.divider
            }
          }

          Item {
            width: parent.width
            height: parent.height - root.headerHeight - root.footerHeight

            TaskConsole {
              id: taskConsole
              anchors.fill: parent
              anchors.margins: root.contentMargin
              visible: root.mode === "output"
              runner: taskRunner
              canCopy: Store.commandAvailable("wl-copy", root.availableCommands)
              foreground: root.foreground; background: root.background
              surface: root.surface; divider: root.divider
              accent: root.accent; urgent: root.urgent
              fontFamily: root.fontFamily
              bodySize: root.fBody; captionSize: root.fCaption
              spacing: root.sMd; cornerRadius: root.innerRadius
              onBackRequested: { root.mode = "list"; keyCatcher.forceActiveFocus() }
              onCopyRequested: function (text) {
                if (!Store.commandAvailable("wl-copy", root.availableCommands)) {
                  root.setStatus(strings.t("status.missingWlCopy", "Missing: wl-copy"))
                  return
                }
                if (copyProc.running) return
                copyProc.payload = text
                copyProc.stdinEnabled = true
                copyProc.running = true
              }
            }

            Row {
              anchors.fill: parent
              visible: root.mode !== "output"
              spacing: 0

              // ----------------------------------------------------- projects
              Item {
                width: parent.width * 0.48
                height: parent.height
                clip: true

                ListView {
                  id: resultList
                  objectName: "resultList"
                  anchors.fill: parent
                  anchors.margins: root.sSm
                  model: displayModel
                  clip: true
                  spacing: root.sp(2)
                  boundsBehavior: Flickable.StopAtBounds
                  ScrollBar.vertical: ScrollBar {
                    policy: resultList.contentHeight > resultList.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                    width: 3
                    contentItem: Rectangle {
                      implicitWidth: 3
                      radius: 0
                      color: Commons.Util.alpha(root.foreground, 0.30)
                    }
                    background: Item {}
                  }

                  delegate: Item {
                    id: rowItem
                    required property int index
                    required property string name
                    required property string path
                    required property string editorLabel
                    required property string icon
                    required property string typeLabel
                    required property string gitText
                    required property bool dirty
                    required property bool hasGit
                    required property bool pinned
                    required property string groupName
                    required property bool showSection
                    required property int projectIndex

                    readonly property bool hasCursor: root.cursorActive
                      && root.focusArea === "projects" && index === root.selectedIndex
                    readonly property int headerHeight: showSection ? root.sp(24) : 0

                    width: ListView.view.width
                    height: headerHeight + root.rowHeight

                    Column {
                      anchors.fill: parent
                      spacing: 0

                      Item {
                        width: parent.width
                        height: rowItem.headerHeight
                        visible: rowItem.showSection
                        clip: true
                        Text {
                          anchors.left: parent.left
                          anchors.right: parent.right
                          anchors.bottom: parent.bottom
                          anchors.leftMargin: root.sp(6)
                          anchors.rightMargin: root.sp(6)
                          anchors.bottomMargin: root.sp(5)
                          text: (rowItem.groupName || strings.t("group.ungrouped", "Ungrouped")).toUpperCase()
                          textFormat: Text.PlainText
                          color: rowItem.groupName ? root.accent : root.foreground
                          opacity: rowItem.groupName ? 0.95 : 0.58
                          font.family: root.fontFamily
                          font.pixelSize: root.fCaption
                          font.weight: Font.Bold
                          font.letterSpacing: 0.8
                          elide: Text.ElideRight
                        }
                      }

                      Rectangle {
                        id: row
                        width: parent.width
                        height: root.rowHeight
                        radius: root.innerRadius
                        color: rowItem.hasCursor ? root.selectedBackground : (rowItem.index === root.selectedIndex ? root.surface : "transparent")
                        border.width: (rowItem.hasCursor || rowItem.index === root.selectedIndex) ? Commons.Style.normalBorderWidth : 0
                        border.color: rowItem.hasCursor ? root.accent : root.divider

                        Row {
                          anchors.fill: parent
                          anchors.leftMargin: root.sp(10)
                          anchors.rightMargin: root.sp(8)
                          anchors.topMargin: root.sp(7)
                          anchors.bottomMargin: root.sp(7)
                          spacing: root.sp(8)
                          Text {
                            id: rowIcon
                            textFormat: Text.PlainText
                            anchors.verticalCenter: parent.verticalCenter
                            text: rowItem.icon || "\uf07b"
                            color: rowItem.hasCursor ? root.selectedText : root.accent
                            font.family: root.fontFamily
                            font.pixelSize: root.fHeading
                          }
                          Column {
                            width: Math.max(0, parent.width - rowIcon.width - pinButton.width - parent.spacing * 2)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: root.sp(3)
                            Text {
                              width: parent.width
                              textFormat: Text.StyledText
                              text: Store.highlightHtml(rowItem.name, root.filterText)
                              color: rowItem.hasCursor ? root.selectedText : root.foreground
                              font.family: root.fontFamily
                              font.pixelSize: root.fTitle
                              font.weight: Font.DemiBold
                              elide: Text.ElideRight
                            }
                            Text {
                              width: parent.width
                              textFormat: Text.PlainText
                              text: rowItem.path.indexOf(root.home + "/") === 0 ? "~" + rowItem.path.slice(root.home.length) : rowItem.path
                              color: rowItem.hasCursor ? root.selectedText : root.foreground
                              opacity: 0.72
                              font.family: root.fontFamily
                              font.pixelSize: root.fCaption
                              elide: Text.ElideMiddle
                            }
                            Row {
                              width: parent.width
                              spacing: root.sp(6)
                              Rectangle {
                                id: branchBadge
                                visible: rowItem.hasGit
                                width: Math.min(parent.width * 0.62, branchLabel.implicitWidth + root.sp(10))
                                height: root.fCaption + root.sp(4)
                                radius: root.innerRadius
                                color: Commons.Util.alpha(rowItem.dirty ? root.urgent : root.accent, 0.14)
                                border.width: 1
                                border.color: Commons.Util.alpha(rowItem.dirty ? root.urgent : root.accent, 0.42)
                                Text {
                                  id: branchLabel
                                  textFormat: Text.PlainText
                                  anchors.fill: parent
                                  anchors.leftMargin: root.sp(5)
                                  anchors.rightMargin: root.sp(5)
                                  verticalAlignment: Text.AlignVCenter
                                  text: "\uf126 " + rowItem.gitText
                                  color: rowItem.hasCursor ? root.selectedText : (rowItem.dirty ? root.urgent : root.accent)
                                  font.family: root.fontFamily
                                  font.pixelSize: root.fCaption
                                  elide: Text.ElideRight
                                }
                              }
                              Text {
                                textFormat: Text.PlainText
                                width: Math.max(0, parent.width - (rowItem.hasGit ? branchBadge.width + parent.spacing : 0))
                                anchors.verticalCenter: parent.verticalCenter
                                text: rowItem.typeLabel ? (rowItem.typeLabel + " · " + rowItem.editorLabel) : rowItem.editorLabel
                                color: rowItem.hasCursor ? root.selectedText : root.foreground
                                opacity: 0.78
                                font.family: root.fontFamily
                                font.pixelSize: root.fCaption
                                elide: Text.ElideRight
                              }
                            }
                          }
                          Item { width: pinButton.width; height: 1 }
                        }

                        MouseArea {
                          anchors.fill: parent
                          hoverEnabled: true
                          cursorShape: Qt.PointingHandCursor
                          onPositionChanged: function (mouse) {
                            root.selectFromPointer(rowItem.index, row, mouse)
                          }
                          onClicked: {
                            root.cursorActive = true
                            root.focusArea = "projects"
                            root.selectedIndex = rowItem.index
                            root.rebuildActions()
                          }
                          onDoubleClicked: root.activateIndex(rowItem.index)
                        }
                        OverlayButton {
                          id: pinButton
                          anchors.right: parent.right
                          anchors.verticalCenter: parent.verticalCenter
                          anchors.rightMargin: root.sp(8)
                          text: "\uf08d"
                          subtle: !rowItem.pinned
                          active: rowItem.pinned
                          foreground: rowItem.hasCursor ? root.selectedText : root.foreground
                          background: root.background
                          accent: root.accent
                          fontFamily: root.fontFamily; pixelSize: root.fCaption
                          padding: root.sp(5); radius: root.innerRadius
                          opacity: rowItem.pinned ? 1 : (rowItem.hasCursor ? 0.50 : 0.25)
                          Accessible.name: rowItem.pinned ? "Unpin " + rowItem.name : "Pin " + rowItem.name
                          enabled: root.preferencesLoaded
                          onClicked: {
                            root.selectedIndex = rowItem.index
                            root.togglePin()
                          }
                        }
                      }
                    }
                  }
                }

                Column {
                  anchors.centerIn: parent
                  width: Math.max(0, parent.width - root.contentMargin * 2)
                  spacing: root.sp(10)
                  visible: displayModel.count === 0

                  Text {
                    textFormat: Text.PlainText
                    text: "󰉋"
                    color: root.accent
                    opacity: 0.8
                    font.family: root.fontFamily
                    font.pixelSize: root.fDisplay
                    horizontalAlignment: Text.AlignHCenter
                    width: parent.width
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: root.filterText
                      ? strings.t("empty.noMatches", "No matches for “%1”").arg(root.filterText)
                      : (root.scanning ? strings.t("empty.scanning", "Scanning…") : strings.t("empty.noProjects", "No projects found"))
                    color: root.foreground
                    opacity: 0.78
                    font.family: root.fontFamily
                    font.pixelSize: root.fTitle
                    horizontalAlignment: Text.AlignHCenter
                    width: parent.width
                  }
                  Text {
                    width: parent.width
                    text: root.filterText
                      ? strings.t("empty.tryFilter", "Try another name, path, tag, branch, or @dirty / @pinned.")
                      : strings.t("empty.getStarted", "Clone a repository or create your first project.")
                    textFormat: Text.PlainText
                    color: root.foreground
                    opacity: 0.72
                    font.family: root.fontFamily
                    font.pixelSize: root.fCaption
                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                  }
                  Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: root.sp(8)
                    OverlayButton {
                      text: root.filterText
                        ? strings.t("empty.clearSearch", "Clear search")
                        : strings.t("empty.newProject", "New project")
                      foreground: root.foreground; background: root.background; accent: root.accent
                      fontFamily: root.fontFamily; pixelSize: root.fCaption
                      radius: root.innerRadius
                      onClicked: {
                        if (root.filterText) root.setFilter("")
                        else root.openPrompt("new-project", strings.t("prompt.newProjectTitle", "New project"))
                      }
                    }
                    OverlayButton {
                      text: strings.t("empty.addFolder", "Add folder")
                      foreground: root.foreground; background: root.background; accent: root.accent
                      fontFamily: root.fontFamily; pixelSize: root.fCaption
                      radius: root.innerRadius
                      onClicked: root.openPrompt("add-folder", strings.t("prompt.addFolderTitle", "Add existing folder"))
                    }
                    OverlayButton {
                      text: strings.t("empty.rescan", "Rescan")
                      foreground: root.foreground; background: root.background; accent: root.accent
                      fontFamily: root.fontFamily; pixelSize: root.fCaption
                      radius: root.innerRadius
                      onClicked: root.runScan()
                    }
                  }
                }
              }

              // ------------------------------------------------ detail/actions
              Item {
                width: parent.width * 0.52
                height: parent.height
                clip: true

                Rectangle {
                  anchors.left: parent.left
                  anchors.top: parent.top
                  anchors.bottom: parent.bottom
                  width: 1
                  color: root.divider
                }

                Column {
                  anchors.fill: parent
                  anchors.margins: root.contentMargin
                  spacing: root.sXs
                  visible: true

                  Row {
                    width: parent.width
                    spacing: root.sp(8)
                    Text {
                      textFormat: Text.PlainText
                      width: Math.max(0, parent.width - (detailPinBtn.visible ? detailPinBtn.width + parent.spacing : 0))
                      anchors.verticalCenter: parent.verticalCenter
                      text: root.mode === "prompt"
                        ? root.promptTitle
                        : (root.currentProject ? root.currentProject.name : strings.t("empty.quickActions", "Quick actions"))
                      color: root.foreground
                      font.family: root.fontFamily
                      font.pixelSize: root.fHeading
                      font.weight: Font.Bold
                      elide: Text.ElideRight
                    }
                    OverlayButton {
                      id: detailPinBtn
                      visible: root.mode === "list" && root.currentProject !== null
                      text: root.currentProject && root.currentProject.pinned ? "PINNED" : "PIN"
                      active: !!(root.currentProject && root.currentProject.pinned)
                      foreground: root.foreground; background: root.background; accent: root.accent
                      fontFamily: root.fontFamily; pixelSize: root.fCaption
                      padding: root.sp(4); radius: root.innerRadius
                      enabled: root.preferencesLoaded
                      onClicked: root.togglePin()
                    }
                  }

                  Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    visible: root.mode === "list" && root.currentProject === null
                    text: strings.t("empty.quickSubtitle", "Run a global action without selecting a project.")
                    color: root.foreground
                    opacity: 0.72
                    font.family: root.fontFamily
                    font.pixelSize: root.fCaption
                    elide: Text.ElideRight
                  }

                  Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    visible: root.mode === "list" && root.currentProject !== null
                    text: root.currentProject ? root.currentProject.path : ""
                    color: root.foreground
                    opacity: 0.65
                    font.family: root.fontFamily
                    font.pixelSize: root.fCaption
                    elide: Text.ElideMiddle
                  }

                  // Dwm metadata tag bar (interactive chips for git, editor, group, type, tags)
                  Flow {
                    width: parent.width
                    visible: root.mode === "list" && root.currentProject !== null
                    spacing: root.sp(5)

                    Rectangle {
                      visible: !!(root.currentProject && root.currentProject.git)
                      width: gitChipText.implicitWidth + root.sp(10)
                      height: root.fCaption + root.sp(6)
                      radius: root.innerRadius
                      color: Commons.Util.alpha(root.currentProject && root.currentProject.git && root.currentProject.git.dirty ? root.urgent : root.accent, 0.14)
                      border.width: 1
                      border.color: Commons.Util.alpha(root.currentProject && root.currentProject.git && root.currentProject.git.dirty ? root.urgent : root.accent, 0.45)
                      Text {
                        id: gitChipText
                        textFormat: Text.PlainText
                        anchors.centerIn: parent
                        text: root.currentProject && root.currentProject.git ? "\uf126 " + Store.gitSummary(root.currentProject.git) : ""
                        color: root.currentProject && root.currentProject.git && root.currentProject.git.dirty ? root.urgent : root.accent
                        font.family: root.fontFamily
                        font.pixelSize: root.fCaption
                        font.weight: Font.DemiBold
                      }
                    }

                    OverlayButton {
                      visible: root.currentProject !== null
                      text: "ED: " + (root.currentProject ? root.currentProject.editorLabel : "")
                      foreground: root.foreground; background: root.background; accent: root.accent
                      fontFamily: root.fontFamily; pixelSize: root.fCaption
                      padding: root.sp(4); radius: root.innerRadius
                      onClicked: {
                        if (!root.currentProject) return
                        root.promptProjectPath = root.currentProject.path
                        root.openPrompt("select-editor", strings.t("prompt.editorTitle", "Select editor"))
                      }
                    }

                    OverlayButton {
                      visible: root.currentProject !== null
                      text: root.currentProject && root.currentProject.group ? "GRP: " + root.currentProject.group : "+ GROUP"
                      active: !!(root.currentProject && root.currentProject.group)
                      foreground: root.foreground; background: root.background; accent: root.accent
                      fontFamily: root.fontFamily; pixelSize: root.fCaption
                      padding: root.sp(4); radius: root.innerRadius
                      onClicked: root.runActionById("set-group", true)
                    }

                    Rectangle {
                      visible: !!(root.currentProject && Store.typeLabel(root.currentProject.types))
                      width: typeChipText.implicitWidth + root.sp(10)
                      height: root.fCaption + root.sp(6)
                      radius: root.innerRadius
                      color: root.surface
                      border.width: 1
                      border.color: root.divider
                      Text {
                        id: typeChipText
                        textFormat: Text.PlainText
                        anchors.centerIn: parent
                        text: root.currentProject ? Store.typeLabel(root.currentProject.types) : ""
                        color: root.foreground
                        opacity: 0.85
                        font.family: root.fontFamily
                        font.pixelSize: root.fCaption
                      }
                    }

                    Repeater {
                      model: root.currentProject ? root.currentProject.tags : []
                      delegate: Rectangle {
                        required property string modelData
                        width: tagText.implicitWidth + root.sp(10)
                        height: root.fCaption + root.sp(6)
                        radius: root.innerRadius
                        color: root.surface
                        border.width: 1
                        border.color: root.divider
                        Text {
                          id: tagText
                          textFormat: Text.PlainText
                          anchors.centerIn: parent
                          text: "#" + parent.modelData
                          color: root.foreground
                          opacity: 0.8
                          font.family: root.fontFamily
                          font.pixelSize: root.fCaption
                        }
                      }
                    }
                  }

                  Rectangle {
                    width: parent.width
                    height: 1
                    color: root.divider
                  }

                  ActionMenu {
                    id: actionList
                    width: parent.width
                    height: Math.max(0, parent.height - y)
                    visible: root.mode === "list" && root.currentProject !== null
                    actions: root.actions
                    selectedIndex: root.actionIndex
                    keyboardActive: root.focusArea === "actions"
                    foreground: root.foreground; accent: root.accent
                    selectedBackground: root.selectedBackground; selectedText: root.selectedText
                    selectionBorder: root.selectionBorder; hoverBackground: root.surface
                    divider: root.divider
                    fontFamily: root.fontFamily
                    bodySize: root.fBody; captionSize: root.fCaption
                    rowHeight: root.actionRowHeight; padding: root.sp(10)
                    cornerRadius: root.innerRadius
                    onSelectionRequested: function (index) {
                      root.focusArea = "actions"
                      root.actionIndex = index
                    }
                    onActionRequested: function (index) { root.runAction(root.actions[index]) }
                  }

                  ActionMenu {
                    id: emptyActionList
                    width: parent.width
                    height: Math.max(0, parent.height - y)
                    visible: root.mode === "list" && root.currentProject === null
                    actions: root.emptyActions
                    selectedIndex: root.actionIndex
                    keyboardActive: root.focusArea === "actions"
                    foreground: root.foreground; accent: root.accent
                    selectedBackground: root.selectedBackground; selectedText: root.selectedText
                    selectionBorder: root.selectionBorder; hoverBackground: root.surface
                    divider: root.divider
                    fontFamily: root.fontFamily
                    bodySize: root.fBody; captionSize: root.fCaption
                    rowHeight: root.actionRowHeight; padding: root.sp(10)
                    cornerRadius: root.innerRadius
                    onSelectionRequested: function (index) {
                      root.focusArea = "actions"
                      root.actionIndex = index
                    }
                    onActionRequested: function (index) { root.runEmptyAction(root.emptyActions[index]) }
                  }

                  Item {
                    width: parent.width
                    height: Math.max(0, parent.height - y - root.sp(12))
                    visible: root.mode === "prompt"

                    Rectangle {
                      id: promptBox
                      visible: root.promptKind !== "workspace-setup" && root.promptKind !== "select-editor"
                      anchors.left: parent.left
                      anchors.right: parent.right
                      anchors.top: parent.top
                      height: root.actionRowHeight
                      radius: root.innerRadius
                      color: root.surface
                      border.width: Commons.Style.normalBorderWidth
                      border.color: root.promptError ? root.urgent
                        : (promptInput.activeFocus ? root.selectionBorder : root.divider)

                      Text {
                        textFormat: Text.PlainText
                        anchors.fill: parent
                        anchors.leftMargin: root.sp(10)
                        anchors.rightMargin: root.sp(10)
                        verticalAlignment: Text.AlignVCenter
                        visible: promptInput.text.length === 0
                        text: root.promptKind === "clone" ? "https://github.com/user/repo.git"
                          : (root.promptKind === "new-project" ? "my-new-project  or  ~/path/to/folder"
                            : (root.promptKind === "add-folder" ? "~/Projects/existing-folder" : "Group name"))
                        color: root.foreground
                        opacity: 0.42
                        font.family: root.fontFamily
                        font.pixelSize: root.fBody
                        elide: Text.ElideRight
                      }

                      TextInput {
                        id: promptInput
                        objectName: "promptInput"
                        anchors.fill: parent
                        anchors.leftMargin: root.sp(10)
                        anchors.rightMargin: root.sp(10)
                        verticalAlignment: TextInput.AlignVCenter
                        clip: true
                        selectByMouse: true
                        maximumLength: root.promptKind === "project-group" ? 60 : 32767
                        color: root.foreground
                        selectionColor: root.selectedBackground
                        selectedTextColor: root.selectedText
                        font.family: root.fontFamily
                        font.pixelSize: root.fBody
                        Accessible.name: root.promptTitle
                        onTextChanged: {
                          root.promptText = text
                          if (root.promptKind === "project-group" || root.promptKind === "add-folder" || root.promptKind === "new-project")
                            root.promptIndex = -1
                          root.promptError = ""
                          if (root.promptKind === "add-folder") root.refreshFolderSuggestions()
                        }
                        Keys.onDownPressed: function (event) {
                          if (root.promptKind === "project-group" || root.promptKind === "add-folder") {
                            root.movePromptSelection(1)
                            return
                          }
                          if ((root.promptKind === "new-project" || root.promptKind === "clone") && root.promptOptions.length > 0) {
                            root.movePromptSelection(1)
                            if (root.promptIndex >= 0 && root.promptOptions[root.promptIndex] && root.promptOptions[root.promptIndex].value)
                              root.promptRoot = root.promptOptions[root.promptIndex].value
                            return
                          }
                          event.accepted = false
                        }
                        Keys.onUpPressed: function (event) {
                          if (root.promptKind === "project-group" || root.promptKind === "add-folder") {
                            root.movePromptSelection(-1)
                            return
                          }
                          if ((root.promptKind === "new-project" || root.promptKind === "clone") && root.promptOptions.length > 0) {
                            root.movePromptSelection(-1)
                            if (root.promptIndex >= 0 && root.promptOptions[root.promptIndex] && root.promptOptions[root.promptIndex].value)
                              root.promptRoot = root.promptOptions[root.promptIndex].value
                            return
                          }
                          event.accepted = false
                        }
                        Keys.onTabPressed: function (event) {
                          if (root.promptKind === "add-folder" && root.promptOptions.length > 0) {
                            var sel = root.promptOptions[root.promptIndex]
                            if (sel && sel.descend) {
                              root.selectPromptOption(root.promptIndex)
                            } else {
                              var subs = root.promptOptions.filter(function (o) { return !!o.descend })
                              if (subs.length === 1) {
                                var nextP = root.displayHomePath(subs[0].value)
                                promptInput.text = (nextP && nextP.charAt(nextP.length - 1) !== "/") ? nextP + "/" : nextP
                                promptInput.cursorPosition = promptInput.text.length
                              } else {
                                root.movePromptSelection(1)
                              }
                            }
                          } else if (root.promptKind === "project-group" && root.promptOptions.length > 0) {
                            root.movePromptSelection(1)
                          }
                          event.accepted = true
                        }
                        onAccepted: root.acceptPrompt()
                        Keys.onEscapePressed: root.closePrompt()
                      }
                    }
                    Text {
                      id: groupHelp
                      anchors.top: root.promptKind === "select-editor" ? parent.top : promptBox.bottom
                      anchors.topMargin: root.promptKind === "select-editor" ? 0 : root.sSm
                      width: parent.width
                      visible: root.promptKind !== "workspace-setup"
                      text: {
                        if (root.promptError) return root.promptError
                        var dest = root.promptRoot || Store.defaultRoot(root.config, root.home)
                        if (root.home && dest.indexOf(root.home) === 0) dest = "~" + dest.slice(root.home.length)
                        if (root.promptKind === "project-group") return strings.t("prompt.groupHelp", "Type a new group or choose an existing one.")
                        if (root.promptKind === "select-editor") {
                          var edProj = root.projects.find(function (entry) { return entry.path === root.promptProjectPath })
                          return strings.t("prompt.editorHelp", "Choose an editor for %1, or reset to default.").arg(edProj ? edProj.name : "")
                        }
                        if (root.promptKind === "new-project") {
                          var trimmedNew = root.promptText.trim()
                          if (trimmedNew.charAt(0) === "/" || trimmedNew === "~" || trimmedNew.indexOf("~/") === 0)
                            return "Adds existing folder " + trimmedNew + " directly (or pick Add existing folder below)"
                          var preview = Store.sanitizeProjectName(root.promptText) || "<name>"
                          return "Creates " + dest.replace(/\/+$/, "") + "/" + preview + " with git init"
                        }
                        if (root.promptKind === "add-folder") {
                          return root.dirExistsPath
                            ? "Adds existing folder " + root.displayHomePath(root.dirExistsPath) + " to your project list."
                            : "Type or browse to an existing folder (e.g. ~/Projects/app or /path/to/dir)."
                        }
                        if (root.promptKind === "clone") return "Clones into " + dest
                        return ""
                      }
                      textFormat: Text.PlainText
                      color: root.promptError ? root.urgent : root.foreground
                      opacity: root.promptError ? 1 : 0.72
                      font.family: root.fontFamily
                      font.pixelSize: root.fCaption
                      wrapMode: Text.WordWrap
                    }
                    ActionMenu {
                      id: promptChoices
                      anchors.top: root.promptKind === "workspace-setup" ? parent.top : groupHelp.bottom
                      anchors.topMargin: root.sSm
                      anchors.bottom: parent.bottom
                      width: parent.width
                      visible: root.promptOptions.length > 0
                      actions: root.promptOptions
                      selectedIndex: root.promptIndex
                      keyboardActive: true
                      foreground: root.foreground; accent: root.accent
                      selectedBackground: root.selectedBackground; selectedText: root.selectedText
                      selectionBorder: root.selectionBorder; hoverBackground: root.surface
                      divider: root.divider
                      fontFamily: root.fontFamily
                      bodySize: root.fBody; captionSize: root.fCaption
                      rowHeight: root.actionRowHeight; padding: root.sp(10)
                      cornerRadius: root.innerRadius
                      onSelectionRequested: function (index) { root.promptIndex = index }
                      onActionRequested: function (index) { root.selectPromptOption(index) }
                    }

                  }
                }
              }
            }
          }

          // -------------------------------------------------- dwm bottom bar
          Rectangle {
            width: parent.width
            height: root.footerHeight
            color: root.surface

            Rectangle {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              height: 1
              color: root.divider
            }

            Text {
              id: footer
              textFormat: Text.PlainText
              anchors.fill: parent
              anchors.leftMargin: root.sp(10)
              anchors.rightMargin: root.sp(10)
              verticalAlignment: Text.AlignVCenter
              text: {
                if (root.mode === "prompt") {
                  if (root.promptKind === "workspace-setup") return "[↑↓] move  [Enter] select  [Ctrl+S] save  [Esc] cancel"
                  if (root.promptKind === "select-editor") return "[↑↓] choose editor  [Enter] apply  [Esc] cancel"
                  if (root.promptKind === "project-group" && root.promptOptions.length)
                    return "[↑↓] choose group  [Enter] confirm  [Esc] cancel"
                  if (root.promptKind === "add-folder")
                    return "[Enter] add folder  [Tab] complete  [↑↓] browse  [Esc] cancel"
                  if (root.promptKind === "new-project")
                    return "[Enter] create/add  [↓] options  [Esc] cancel"
                  return "[Enter] confirm  [Esc] cancel"
                }
                if (root.mode === "output") return "[Ctrl+X] stop  [Ctrl+Enter] rerun  [Esc] back  · tasks stay alive when closed"
                if (root.focusArea === "actions") {
                  var currentAct = root.activeActions[root.actionIndex]
                  var s = "[↑↓] move  [Enter] run"
                  if (currentAct && currentAct.kind === "task") s += "  [⇧Enter] terminal"
                  if (root.currentProject) {
                    if (root.hasLazygitAction) s += "  [Ctrl+⇧G] lazygit"
                    s += "  [Ctrl+P] pin  [Ctrl+E] editor"
                  }
                  s += "  [←] projects  [Esc] close"
                  return s
                }
                var hints = "[↑↓] move  [Enter] open  [→] actions  [Ctrl+M] group  [Ctrl+U] resume"
                hints += taskRunner.state !== "idle" ? "  [Ctrl+O] output" : "  [Ctrl+N] new"
                if (root.filterText) hints += "  [Esc] clear"
                return hints
              }
              color: root.foreground
              opacity: 0.78
              font.family: root.fontFamily
              font.pixelSize: root.fCaption
              elide: Text.ElideRight
            }
          }
        }
      }
    }
  }
}
