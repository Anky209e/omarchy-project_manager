// Project Manager — pure logic. No Qt/QML objects, no state, so it can be
// unit-tested with plain node. The QML overlay owns processes and I/O.

function isObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value)
}

function expandPath(path, home) {
  var s = String(path || "")
  if (s === "~") return home
  if (s.indexOf("~/") === 0) return home + s.substring(1)
  return s
}

function basename(path) {
  var parts = String(path || "").split("/")
  var name = parts[parts.length - 1]
  return name.length > 0 ? name : String(path || "")
}

function pathKey(path) {
  var s = String(path || "")
  return s.replace(/\/+$/, "") || "/"
}

function shellQuote(value) {
  return "'" + String(value || "").replace(/'/g, "'\\''") + "'"
}

// --------------------------------------------------------------- config

function defaultConfig() {
  return {
    version: 1,
    defaultEditor: "omarchy",
    // 0 = auto (scale by screen height); otherwise a fixed multiplier.
    scale: 0,
    taskMode: "managed",
    discovery: {
      enabled: true,
      roots: ["~/Projects"],
      maxDepth: 3,
      exclude: [
        "node_modules", ".git", ".venv", "venv", "__pycache__",
        "dist", "build", "target", "vendor", ".cache", ".next",
        ".turbo", "coverage"
      ]
    },
    editors: {
      // Delegates to Omarchy's own default programming editor, so switching it
      // with `omarchy default editor` also switches what this plugin opens.
      omarchy: { label: "Default editor", command: "omarchy-launch-editor", commands: ["omarchy-launch-editor"], args: ["{path}"], kind: "direct" },
      plain: { label: "Plain", command: "plain", commands: ["plain"], args: ["--", "{path}"], kind: "gui" },
      zed: { label: "Zed", command: "zed", commands: ["zeditor", "zed", "zed-preview", "dev.zed.Zed"], args: ["{path}"], kind: "gui" },
      vscode: { label: "VS Code", command: "code", commands: ["code", "code-oss", "code-insiders", "com.visualstudio.code"], args: ["{path}"], kind: "gui" },
      vscodium: { label: "VSCodium", command: "codium", commands: ["codium", "vscodium", "codium-insiders", "com.vscodium.codium"], args: ["{path}"], kind: "gui" },
      cursor: { label: "Cursor", command: "cursor", commands: ["cursor", "cursor-bin", "co.anysphere.cursor"], args: ["{path}"], kind: "gui" },
      windsurf: { label: "Windsurf", command: "windsurf", commands: ["windsurf", "windsurf-next"], args: ["{path}"], kind: "gui" },
      antigravity: { label: "Antigravity", command: "antigravity", commands: ["antigravity"], args: ["{path}"], kind: "gui" },
      sublime: { label: "Sublime Text", command: "subl", commands: ["subl", "sublime_text", "subl3", "com.sublimetext.three"], args: ["{path}"], kind: "gui" },
      helix: { label: "Helix", command: "hx", commands: ["helix", "hx"], args: ["{path}"], kind: "terminal" },
      nvim: { label: "Neovim", command: "nvim", commands: ["nvim"], args: ["{path}"], kind: "terminal" },
      vim: { label: "Vim", command: "vim", commands: ["vim"], args: ["{path}"], kind: "terminal" },
      neovide: { label: "Neovide", command: "neovide", commands: ["neovide"], args: ["{path}"], kind: "gui" },
      emacs: { label: "Emacs", command: "emacs", commands: ["emacs"], args: ["{path}"], kind: "gui" },
      micro: { label: "Micro", command: "micro", commands: ["micro"], args: ["{path}"], kind: "terminal" },
      nano: { label: "Nano", command: "nano", commands: ["nano"], args: ["{path}"], kind: "terminal" },
      fresh: { label: "Fresh", command: "fresh", commands: ["fresh"], args: ["{path}"], kind: "terminal" },
      kakoune: { label: "Kakoune", command: "kak", commands: ["kak"], args: ["{path}"], kind: "terminal" },
      lapce: { label: "Lapce", command: "lapce", commands: ["lapce", "dev.lapce.lapce"], args: ["{path}"], kind: "gui" },
      kate: { label: "Kate", command: "kate", commands: ["kate", "org.kde.kate"], args: ["{path}"], kind: "gui" },
      kdevelop: { label: "KDevelop", command: "kdevelop", commands: ["kdevelop", "org.kde.kdevelop"], args: ["{path}"], kind: "gui" },
      "gnome-text-editor": { label: "Text Editor", command: "gnome-text-editor", commands: ["gnome-text-editor", "org.gnome.TextEditor"], args: ["{path}"], kind: "gui" },
      gedit: { label: "gedit", command: "gedit", commands: ["gedit", "org.gnome.gedit"], args: ["{path}"], kind: "gui" },
      geany: { label: "Geany", command: "geany", commands: ["geany", "org.geany.Geany"], args: ["{path}"], kind: "gui" },
      "lite-xl": { label: "Lite XL", command: "lite-xl", commands: ["lite-xl"], args: ["{path}"], kind: "gui" },
      godot: { label: "Godot", command: "godot", commands: ["godot", "godot4", "godot-mono", "org.godotengine.Godot"], args: ["--path", "{path}", "--editor"], kind: "gui" },
      idea: { label: "IntelliJ IDEA", command: "idea", commands: ["idea", "idea.sh", "intellij-idea-ultimate", "intellij-idea-ultimate-edition", "intellij-idea-community", "intellij-idea-community-edition", "intellij-idea-ce", "com.jetbrains.IntelliJ-IDEA-Ultimate", "com.jetbrains.IntelliJ-IDEA-Community"], args: ["{path}"], kind: "gui" },
      pycharm: { label: "PyCharm", command: "pycharm", commands: ["pycharm", "pycharm.sh", "pycharm-professional", "pycharm-community", "pycharm-community-edition", "com.jetbrains.PyCharm-Professional", "com.jetbrains.PyCharm-Community"], args: ["{path}"], kind: "gui" },
      webstorm: { label: "WebStorm", command: "webstorm", commands: ["webstorm", "webstorm.sh", "com.jetbrains.WebStorm"], args: ["{path}"], kind: "gui" },
      goland: { label: "GoLand", command: "goland", commands: ["goland", "goland.sh", "com.jetbrains.GoLand"], args: ["{path}"], kind: "gui" },
      clion: { label: "CLion", command: "clion", commands: ["clion", "clion.sh", "com.jetbrains.CLion"], args: ["{path}"], kind: "gui" },
      rustrover: { label: "RustRover", command: "rustrover", commands: ["rustrover", "rustrover.sh", "com.jetbrains.RustRover"], args: ["{path}"], kind: "gui" },
      phpstorm: { label: "PhpStorm", command: "phpstorm", commands: ["phpstorm", "phpstorm.sh", "com.jetbrains.PhpStorm"], args: ["{path}"], kind: "gui" },
      rubymine: { label: "RubyMine", command: "rubymine", commands: ["rubymine", "rubymine.sh", "com.jetbrains.RubyMine"], args: ["{path}"], kind: "gui" },
      rider: { label: "Rider", command: "rider", commands: ["rider", "rider.sh", "com.jetbrains.Rider"], args: ["{path}"], kind: "gui" },
      datagrip: { label: "DataGrip", command: "datagrip", commands: ["datagrip", "datagrip.sh", "com.jetbrains.DataGrip"], args: ["{path}"], kind: "gui" },
      fleet: { label: "Fleet", command: "fleet", commands: ["fleet"], args: ["{path}"], kind: "gui" },
      "android-studio": { label: "Android Studio", command: "android-studio", commands: ["android-studio", "studio", "studio.sh", "com.google.AndroidStudio"], args: ["{path}"], kind: "gui" }
    },
    projects: []
  }
}

function normalizeEditor(editor, id) {
  if (!isObject(editor)) {
    return { id: id, label: id, command: "", commands: [], args: ["{path}"], kind: "gui" }
  }
  var kind = "gui"
  if (editor.kind === "terminal") kind = "terminal"
  else if (editor.kind === "direct") kind = "direct"
  var cmd = String(editor.command || "")
  var cmds = []
  var rawCmds = Array.isArray(editor.commands) ? editor.commands : []
  for (var i = 0; i < rawCmds.length; i++) {
    var c = String(rawCmds[i] || "").trim()
    if (c && cmds.indexOf(c) < 0) cmds.push(c)
  }
  if (cmd && cmds.indexOf(cmd) < 0) cmds.unshift(cmd)
  return {
    id: id,
    label: String(editor.label || id),
    command: cmd || (cmds[0] || ""),
    commands: cmds,
    args: Array.isArray(editor.args) ? editor.args.map(String) : ["{path}"],
    kind: kind
  }
}

function editorCommands(editor) {
  if (!editor) return []
  if (Array.isArray(editor.commands) && editor.commands.length > 0) return editor.commands
  return editor.command ? [String(editor.command)] : []
}

function mergeEditors(base, over) {
  var out = {}
  var k
  for (k in base) out[k] = normalizeEditor(base[k], k)
  if (isObject(over)) {
    for (k in over) {
      var normalized = normalizeEditor(over[k], k)
      if (out[k] && isObject(over[k]) && !Array.isArray(over[k].commands)
          && (!over[k].command || normalized.command === out[k].command)) {
        normalized.commands = out[k].commands.slice()
      }
      out[k] = normalized
    }
  }
  return out
}

function mergeDiscovery(base, over) {
  if (!isObject(over)) {
    return {
      enabled: base.enabled,
      roots: base.roots.slice(),
      maxDepth: base.maxDepth,
      exclude: base.exclude.slice()
    }
  }
  return {
    enabled: over.enabled === undefined ? base.enabled : !!over.enabled,
    roots: Array.isArray(over.roots) ? over.roots.map(String) : base.roots.slice(),
    maxDepth: isFinite(Number(over.maxDepth)) ? Math.max(1, Math.floor(Number(over.maxDepth))) : base.maxDepth,
    exclude: Array.isArray(over.exclude) ? over.exclude.map(String) : base.exclude.slice()
  }
}

function normalizeTasks(tasks) {
  var out = []
  var i, t
  if (isObject(tasks)) {
    for (t in tasks) out.push({ name: t, command: String(tasks[t]), requires: "" })
  } else if (Array.isArray(tasks)) {
    for (i = 0; i < tasks.length; i++) {
      var item = tasks[i]
      if (isObject(item) && item.name)
        out.push({ name: String(item.name), command: String(item.command || ""), requires: String(item.requires || "") })
      else if (typeof item === "string") out.push({ name: item, command: "", requires: "" })
    }
  }
  return out
}

function groupName(value) {
  return typeof value === "string" ? value.trim().replace(/\s+/g, " ").slice(0, 60) : ""
}

function workspaceTasks(value) {
  return value.filter(function (name, index, names) {
    return typeof name === "string" && name.length > 0 && names.indexOf(name) === index
  })
}

function normalizeProjects(list, home) {
  if (!Array.isArray(list)) return []
  var out = []
  for (var i = 0; i < list.length; i++) {
    var p = list[i]
    if (!isObject(p) || !p.path) continue
    var path = expandPath(String(p.path), home)
    out.push({
      name: String(p.name || basename(path)),
      path: path,
      editor: p.editor ? String(p.editor) : "",
      tags: Array.isArray(p.tags) ? p.tags.map(String) : [],
      tasks: normalizeTasks(p.tasks),
      group: groupName(p.group),
      workspace: isObject(p.workspace) && Array.isArray(p.workspace.tasks)
        ? {tasks: workspaceTasks(p.workspace.tasks)} : null,
      pinned: !!p.pinned
    })
  }
  return out
}

function normalizeConfig(raw, home) {
  var base = defaultConfig()
  var parsed = raw
  if (typeof raw === "string") {
    parsed = null
    var text = String(raw).trim()
    if (text.length > 0) {
      try { parsed = JSON.parse(text) } catch (e) { parsed = null }
    }
  }
  if (!isObject(parsed)) parsed = {}

  var config = {
    version: 1,
    defaultEditor: base.defaultEditor,
    scale: 0,
    taskMode: ["managed", "terminal", "background"].indexOf(parsed.taskMode) >= 0
      ? parsed.taskMode : (parsed.tasksInTerminal === undefined ? "managed"
        : (parsed.tasksInTerminal ? "terminal" : "background")),
    discovery: mergeDiscovery(base.discovery, parsed.discovery),
    editors: mergeEditors(base.editors, parsed.editors),
    projects: normalizeProjects(parsed.projects, home)
  }

  var requestedScale = Number(parsed.scale)
  if (isFinite(requestedScale) && requestedScale > 0) config.scale = requestedScale

  if (typeof parsed.defaultEditor === "string" && config.editors[parsed.defaultEditor])
    config.defaultEditor = parsed.defaultEditor
  if (!config.editors[config.defaultEditor]) {
    var keys = Object.keys(config.editors)
    config.defaultEditor = keys.length > 0 ? keys[0] : "vscode"
  }
  return config
}

// ---------------------------------------------------------------- scan

function scanArgs(config, scriptPath, home, preferences) {
  var args = ["bash", scriptPath, "scan"]
  var discovery = config.discovery || {}

  if (discovery.enabled !== false) {
    args.push("--depth", String(discovery.maxDepth || 3))
    args.push("--exclude", (discovery.exclude || []).join(","))
    var roots = discovery.roots || []
    for (var i = 0; i < roots.length; i++) args.push("--root", expandPath(roots[i], home))
  }

  var editors = config.editors || {}
  var seenCmds = {}
  for (var id in editors) {
    var candidates = editorCommands(editors[id])
    for (var k = 0; k < candidates.length; k++) {
      var cmd = candidates[k]
      if (cmd && !seenCmds[cmd]) {
        seenCmds[cmd] = true
        args.push("--editor-command", cmd)
      }
    }
  }

  args.push("--")
  var seenProjects = {}
  var projects = config.projects || []
  for (var j = 0; j < projects.length; j++) {
    var pk = pathKey(projects[j].path)
    if (!pk || seenProjects[pk]) continue
    seenProjects[pk] = true
    args.push(projects[j].path)
  }
  var prefs = parsePreferences(preferences).projects
  for (var ap in prefs) {
    if (!prefs[ap].added) continue
    var ak = pathKey(ap)
    if (!ak || seenProjects[ak]) continue
    seenProjects[ak] = true
    args.push(ap)
  }
  return args
}

var MAX_SCAN_BYTES = 2097152
var MAX_SCAN_PROJECTS = 500
var MAX_SCAN_TASKS = 24
var MAX_TASK_NAME_LEN = 160

function cleanControlText(value, maxLen) {
  var s = String(value || "").replace(/[\x00-\x1f\x7f]/g, "")
  return maxLen && s.length > maxLen ? s.slice(0, maxLen) : s
}

function normalizeGit(git) {
  if (!isObject(git)) return null
  return {
    branch: cleanControlText(git.branch, 256),
    dirty: !!git.dirty,
    ahead: Number(git.ahead || 0) || 0,
    behind: Number(git.behind || 0) || 0,
    remote: publicGitRemote(git.remote)
  }
}

function normalizeScanTasks(tasks) {
  var out = []
  if (!Array.isArray(tasks)) return out
  for (var i = 0; i < tasks.length && out.length < MAX_SCAN_TASKS; i++) {
    var t = tasks[i]
    if (!isObject(t) || !t.name || !t.command) continue
    var cleanName = cleanControlText(t.name, MAX_TASK_NAME_LEN).trim()
    if (!cleanName) continue
    out.push({
      name: cleanName,
      command: String(t.command).slice(0, 512),
      requires: cleanControlText(t.requires, 128)
    })
  }
  return out
}

function parseScan(raw) {
  try {
    var text = String(raw || "")
    if (!text || text.length > MAX_SCAN_BYTES) return null
    var data = JSON.parse(text)
    if (!isObject(data)) return null
    var projects = []
    var list = Array.isArray(data.projects) ? data.projects : []
    var count = Math.min(list.length, MAX_SCAN_PROJECTS)
    for (var i = 0; i < count; i++) {
      var p = list[i]
      if (!isObject(p) || !p.path) continue
      projects.push({
        name: cleanControlText(p.name || basename(p.path), 160),
        path: String(p.path),
        aliases: Array.isArray(p.aliases) ? p.aliases.slice(0, 16).map(String) : [],
        git: normalizeGit(p.git),
        godot: p.godot === true,
        types: Array.isArray(p.types) ? p.types.slice(0, 16).map(String) : [],
        tasks: normalizeScanTasks(p.tasks)
      })
    }
    var resolved = {}
    if (isObject(data.resolvedCommands)) {
      var rKeys = Object.keys(data.resolvedCommands)
      for (var rk = 0; rk < rKeys.length && rk < 256; rk++) {
        var rKey = String(rKeys[rk] || "")
        var rVal = String(data.resolvedCommands[rKeys[rk]] || "")
        if (rKey && rVal) resolved[rKey] = rVal
      }
    }
    return {
      projects: projects,
      availableCommands: Array.isArray(data.availableCommands) ? data.availableCommands.slice(0, 256).map(String) : [],
      resolvedCommands: resolved
    }
  } catch (e) {
    return null
  }
}

// --------------------------------------------------------------- merge

var TYPE_META = {
  godot: { icon: "\ue65f", label: "Godot" },
  node: { icon: "\ue718", label: "Node" },
  deno: { icon: "\uf121", label: "Deno" },
  rust: { icon: "\ue7a8", label: "Rust" },
  go: { icon: "\ue626", label: "Go" },
  python: { icon: "\ue73c", label: "Python" },
  nix: { icon: "\uf313", label: "Nix" },
  cmake: { icon: "\ue794", label: "CMake" },
  ruby: { icon: "\ue739", label: "Ruby" },
  php: { icon: "\ue73d", label: "PHP" },
  make: { icon: "\ue673", label: "Make" },
  just: { icon: "\uf0ad", label: "Just" }
}

function primaryType(types) {
  if (!Array.isArray(types)) return ""
  for (var i = 0; i < types.length; i++) {
    if (TYPE_META[types[i]]) return types[i]
  }
  return ""
}

function typeIcon(types) {
  var t = primaryType(types)
  return t ? TYPE_META[t].icon : ""
}

function typeLabel(types) {
  var t = primaryType(types)
  return t ? TYPE_META[t].label : ""
}

// Configured tasks win over auto-detected ones with the same name.
function mergeTasks(auto, configured) {
  var out = []
  var seen = {}
  var i
  var conf = Array.isArray(configured) ? configured : []
  for (i = 0; i < conf.length; i++) {
    var c = conf[i]
    if (!c || !c.name) continue
    seen[String(c.name).toLowerCase()] = true
    out.push({ name: c.name, command: c.command || "", requires: c.requires || "", source: "config" })
  }
  var au = Array.isArray(auto) ? auto : []
  for (i = 0; i < au.length; i++) {
    var a = au[i]
    if (!a || !a.name || seen[String(a.name).toLowerCase()]) continue
    seen[String(a.name).toLowerCase()] = true
    out.push({ name: a.name, command: a.command || "", requires: a.requires || "", source: "auto" })
  }
  return out
}

function buildProject(path, name, git, meta, config, godot, types, autoTasks) {
  var explicitEditor = meta && meta.editor && config.editors[meta.editor] ? meta.editor : ""
  var labelId = explicitEditor
  if (!labelId && godot && config.editors.godot) labelId = "godot"
  if (!labelId) labelId = config.defaultEditor
  var editor = config.editors[labelId]
  return {
    name: String((meta && meta.name) || name || basename(path)),
    path: path,
    editor: explicitEditor,
    editorId: labelId,
    editorLabel: editor ? editor.label : labelId,
    godot: !!godot,
    types: Array.isArray(types) ? types.slice() : [],
    tags: meta && Array.isArray(meta.tags) ? meta.tags.slice() : [],
    tasks: mergeTasks(autoTasks, meta && meta.tasks),
    pinned: !!(meta && meta.pinned),
    group: meta ? meta.group || "" : "",
    workspace: meta ? meta.workspace : null,
    git: git || null
  }
}

function mergeProjects(scanned, config, home, preferences) {
  var explicit = config.projects || []
  var byPath = {}
  var i
  for (i = 0; i < explicit.length; i++) byPath[pathKey(explicit[i].path)] = explicit[i]

  var prefs = parsePreferences(preferences).projects
  var addedMap = {}
  for (var prefPath in prefs) {
    if (prefs[prefPath].added) addedMap[pathKey(prefPath)] = true
  }

  var out = []
  var used = {}
  var list = Array.isArray(scanned) ? scanned : []
  for (i = 0; i < list.length; i++) {
    var s = list[i]
    var key = pathKey(s.path)
    if (used[key]) continue
    var meta = byPath[key]
    var isManual = !!addedMap[key]
    var aliases = s.aliases || []
    for (var j = 0; j < aliases.length; j++) {
      var alias = pathKey(aliases[j])
      if (!meta && byPath[alias]) meta = byPath[alias]
      if (addedMap[alias]) isManual = true
      used[alias] = true
    }
    used[key] = true
    var project = buildProject(s.path, s.name, s.git, meta, config, s.godot, s.types, s.tasks)
    project.aliases = aliases
    project.manual = !meta && isManual
    out.push(project)
  }

  // Configured projects the scan didn't return (discovery off, path missing,
  // or outside every root) still appear, just without git data.
  for (i = 0; i < explicit.length; i++) {
    var key2 = pathKey(explicit[i].path)
    if (used[key2]) continue
    used[key2] = true
    var confProj = buildProject(explicit[i].path, explicit[i].name, null, explicit[i], config, false, [], [])
    confProj.manual = false
    out.push(confProj)
  }

  // Manually added folder projects (persisted in preferences.json) also show
  // immediately before the next scan returns.
  for (var addedPath in addedMap) {
    if (used[addedPath]) continue
    used[addedPath] = true
    var manProj = buildProject(addedPath, basename(addedPath), null, null, config, false, [], [])
    manProj.manual = true
    out.push(manProj)
  }
  return out
}

// ------------------------------------------------------------ ranking

function frecencyScore(entry, now) {
  if (!isObject(entry)) return 0
  var count = Number(entry.count || 0)
  var last = Number(entry.last || 0)
  if (!count || !last) return 0
  var hours = Math.max(0, (Number(now || 0) - last) / 3600000)
  var recency = 1 / (1 + hours / 24)
  return count * recency
}

function projectFrecency(project, usage, now) {
  var paths = [project.path].concat(project.aliases || [])
  var best = 0
  for (var i = 0; i < paths.length; i++) {
    var entry = usage[paths[i]] || usage[pathKey(paths[i])]
    var score = frecencyScore(entry, now)
    if (score > best) best = score
  }
  return best
}

function rankProjects(projects, usage, now) {
  var list = Array.isArray(projects) ? projects.slice() : []
  var u = isObject(usage) ? usage : {}
  list.sort(function (a, b) {
    if (a.pinned !== b.pinned) return a.pinned ? -1 : 1
    var sa = projectFrecency(a, u, now)
    var sb = projectFrecency(b, u, now)
    if (Math.abs(sa - sb) > 1e-9) return sb - sa
    return String(a.name).localeCompare(String(b.name))
  })
  return list
}

// Fuzzy subsequence score. Returns 0 when query is not a subsequence.
// Higher is better; contiguous and word-boundary matches score highest.
function fuzzyScore(text, query) {
  var t = String(text || "").toLowerCase()
  var q = String(query || "").toLowerCase()
  if (!q) return 0
  if (!t) return 0
  var ti = 0, score = 0, streak = 0
  for (var qi = 0; qi < q.length; qi++) {
    var ch = q.charAt(qi)
    var found = -1
    for (var j = ti; j < t.length; j++) {
      if (t.charAt(j) === ch) { found = j; break }
    }
    if (found < 0) return 0
    if (found === ti) { streak++; score += 3 + streak } else { streak = 0; score += 1 }
    if (found === 0 || /[ \/_.-]/.test(t.charAt(found - 1))) score += 4
    ti = found + 1
  }
  if (t.indexOf(q) >= 0) score += 25
  score -= (t.length - q.length) * 0.05
  return score > 0 ? score : 0.001
}

function projectMatchScore(p, query) {
  var fields = [
    [p.name, 3],
    [(p.tags || []).join(" "), 2],
    [p.group || "", 2],
    [p.path, 1],
    [p.editorLabel, 1],
    [p.git ? p.git.branch : "", 1]
  ]
  var best = 0
  for (var i = 0; i < fields.length; i++) {
    var s = fuzzyScore(fields[i][0], query) * fields[i][1]
    if (s > best) best = s
  }
  return best
}

function parseFilterQuery(query) {
  var tokens = String(query || "").trim().split(/\s+/).filter(function (t) { return t.length > 0 })
  var filters = { dirty: false, pinned: false, git: false, groups: [], types: [] }
  var words = []
  for (var i = 0; i < tokens.length; i++) {
    var tok = tokens[i]
    var low = tok.toLowerCase()
    if (low === "@dirty") filters.dirty = true
    else if (low === "@pinned") filters.pinned = true
    else if (low === "@git") filters.git = true
    else if (low.indexOf("group:") === 0 && tok.length > 6) filters.groups.push(low.slice(6))
    else if (low.indexOf("type:") === 0 && tok.length > 5) filters.types.push(low.slice(5))
    else words.push(tok)
  }
  return { filters: filters, text: words.join(" ") }
}

function matchesFilterTokens(p, filters) {
  if (filters.dirty && !(p.git && p.git.dirty)) return false
  if (filters.pinned && !p.pinned) return false
  if (filters.git && !p.git) return false
  for (var i = 0; i < filters.groups.length; i++) {
    if (String(p.group || "").toLowerCase().indexOf(filters.groups[i]) < 0) return false
  }
  for (var j = 0; j < filters.types.length; j++) {
    var want = filters.types[j]
    var hasType = (p.types || []).some(function (t) { return String(t).toLowerCase().indexOf(want) >= 0 })
    if (!hasType) return false
  }
  return true
}

function hasFilterToken(query, token) {
  var want = String(token || "").toLowerCase()
  var tokens = String(query || "").trim().split(/\s+/)
  for (var i = 0; i < tokens.length; i++) {
    if (tokens[i].toLowerCase() === want) return true
  }
  return false
}

function toggleFilterToken(query, token) {
  var want = String(token || "").trim()
  if (!want) return String(query || "")
  var low = want.toLowerCase()
  var tokens = String(query || "").trim().split(/\s+/).filter(function (t) { return t.length > 0 })
  var kept = []
  var removed = false
  for (var i = 0; i < tokens.length; i++) {
    if (tokens[i].toLowerCase() === low) { removed = true; continue }
    kept.push(tokens[i])
  }
  if (!removed) kept.push(want)
  return kept.join(" ")
}

function filterProjects(projects, query) {
  var list = Array.isArray(projects) ? projects : []
  var q = String(query || "").trim()
  if (!q) return list.slice()
  var parsed = parseFilterQuery(q)
  var scored = []
  for (var i = 0; i < list.length; i++) {
    if (!matchesFilterTokens(list[i], parsed.filters)) continue
    var s = parsed.text ? projectMatchScore(list[i], parsed.text) : 1
    if (s > 0) scored.push({ p: list[i], s: s })
  }
  scored.sort(function (a, b) {
    if (a.p.pinned !== b.p.pinned) return a.p.pinned ? -1 : 1
    if (Math.abs(a.s - b.s) > 1e-9) return b.s - a.s
    return String(a.p.name).localeCompare(String(b.p.name))
  })
  var out = []
  for (var k = 0; k < scored.length; k++) out.push(scored[k].p)
  return out
}

function groupProjects(projects) {
  var sections = Object.create(null)
  var ungrouped = []
  for (var i = 0; i < projects.length; i++) {
    var project = projects[i]
    if (!project.group) {
      ungrouped.push(project)
      continue
    }
    var key = project.group.toLowerCase()
    if (!sections[key]) sections[key] = {name: project.group, projects: []}
    sections[key].projects.push(project)
  }

  var rows = []
  Object.keys(sections).sort(function (a, b) { return a.localeCompare(b) }).forEach(function (key) {
    var section = sections[key]
    section.projects.forEach(function (project) { rows.push({project: project, section: section.name}) })
  })
  ungrouped.forEach(function (project) { rows.push({project: project, section: ""}) })
  return rows
}

function matchingGroups(projects, query) {
  var names = Object.create(null)
  var needle = groupName(query).toLowerCase()
  projects.forEach(function (project) {
    var name = project.group
    if (!name) return
    var key = name.toLowerCase()
    if (key.indexOf(needle) !== -1 && !names[key]) names[key] = name
  })
  return Object.keys(names).sort(function (a, b) { return a.localeCompare(b) })
    .map(function (key) { return names[key] })
}

function preferredGroup(value, projects) {
  var name = groupName(value)
  for (var i = 0; i < projects.length; i++) {
    if (projects[i].group && projects[i].group.toLowerCase() === name.toLowerCase()) return projects[i].group
  }
  return name
}

function lastUsedProject(projects, usage) {
  var latest = null
  var latestTime = 0
  for (var i = 0; i < projects.length; i++) {
    var project = projects[i]
    var paths = [project.path].concat(project.aliases || [])
    for (var j = 0; j < paths.length; j++) {
      var entry = usage[paths[j]] || usage[pathKey(paths[j])]
      if (entry && entry.last > latestTime) {
        latest = project
        latestTime = entry.last
      }
    }
  }
  return latest
}

function escapeHtml(text) {
  return String(text == null ? "" : text)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
}

// Markdown-free HTML with matched characters wrapped in <b> for QML StyledText.
function highlightHtml(text, query) {
  var t = String(text == null ? "" : text)
  var q = String(query || "").trim().toLowerCase()
  if (!q) return escapeHtml(t)
  var tl = t.toLowerCase()
  var positions = []
  var ti = 0
  for (var qi = 0; qi < q.length; qi++) {
    var found = -1
    for (var j = ti; j < tl.length; j++) {
      if (tl.charAt(j) === q.charAt(qi)) { found = j; break }
    }
    if (found < 0) return escapeHtml(t) // not a subsequence: no highlight
    positions.push(found)
    ti = found + 1
  }
  var mark = {}
  for (var k = 0; k < positions.length; k++) mark[positions[k]] = true
  var out = ""
  var open = false
  for (var x = 0; x < t.length; x++) {
    var isMark = !!mark[x]
    if (isMark && !open) { out += "<b>"; open = true }
    else if (!isMark && open) { out += "</b>"; open = false }
    out += escapeHtml(t.charAt(x))
  }
  if (open) out += "</b>"
  return out
}

// ------------------------------------------------------------ formatting

function gitSummary(git) {
  if (!git) return ""
  var branch = git.branch && git.branch !== "(detached)" ? git.branch : "detached"
  var s = branch
  if (git.dirty) s += "*"
  if (Number(git.ahead) > 0) s += " \u2191" + git.ahead
  if (Number(git.behind) > 0) s += " \u2193" + git.behind
  return s
}

function publicGitRemote(remote) {
  var r = String(remote || "")
  // Defense in depth for legacy scan data: launch only a credential-free URL.
  if (/[\x00-\x20\x7f\\]/.test(r)) return ""
  r = r.split(/[?#]/)[0]
  var host = "", path = "", scheme = "https://"
  var m = r.match(/^(https?|ssh|git):\/\/([^/]+)(\/.*)$/i)
  if (m) {
    host = m[2].substring(m[2].lastIndexOf("@") + 1)
    path = m[3]
    if (m[1].toLowerCase() === "http") scheme = "http://"
  } else {
    if (r.indexOf("://") >= 0) return ""
    m = r.match(/^(?:[^@/:]+@)?(\[[0-9A-Fa-f:.]+\]|[A-Za-z0-9][A-Za-z0-9.-]*):([^?#]+)$/)
    if (!m) return ""
    host = m[1]
    path = "/" + m[2].replace(/^\//, "")
  }
  if (!/^(?:[A-Za-z0-9][A-Za-z0-9.-]*|\[[0-9A-Fa-f:.]+\])(?::[0-9]+)?$/.test(host)) return ""
  return scheme + host + path
}

function remoteToWebUrl(remote) {
  return publicGitRemote(remote).replace(/\.git$/, "")
}

function projectRow(project) {
  var git = project.git
  return {
    name: project.name,
    path: project.path,
    editorLabel: project.editorLabel,
    icon: typeIcon(project.types),
    typeLabel: typeLabel(project.types),
    gitText: gitSummary(git),
    branch: git ? git.branch : "",
    dirty: !!(git && git.dirty),
    hasGit: !!git,
    hasRemote: !!(git && git.remote),
    pinned: !!project.pinned,
    project: project
  }
}

// -------------------------------------------------------------- actions

function commandAvailable(cmd, available) {
  var c = String(cmd || "")
  if (!c) return false
  var list = Array.isArray(available) ? available : []
  if (list.indexOf(c) >= 0) return true
  var base = c.split("/").pop()
  return list.indexOf(base) >= 0
}

function editorAvailable(editor, available) {
  var candidates = editorCommands(editor)
  for (var i = 0; i < candidates.length; i++) {
    if (commandAvailable(candidates[i], available)) return true
  }
  return false
}

function resolveEditorCommand(editor, available, resolved) {
  var candidates = editorCommands(editor)
  for (var i = 0; i < candidates.length; i++) {
    var cmd = candidates[i]
    if (commandAvailable(cmd, available)) {
      return (resolved && resolved[cmd]) ? String(resolved[cmd]) : cmd
    }
  }
  return editor ? String(editor.command || "") : ""
}

function availableEditors(config, available) {
  var out = []
  var editors = config.editors || {}
  for (var id in editors) {
    if (editorAvailable(editors[id], available)) out.push(id)
  }
  return out
}

function actionsFor(project, config, available, effectiveEditorId, resolvedCommands) {
  var actions = []
  var editorId = effectiveEditorId && config.editors[effectiveEditorId] ? effectiveEditorId : ""
  // Godot projects open in the Godot editor unless the user picked one.
  if (!editorId && project.godot && config.editors.godot
      && editorAvailable(config.editors.godot, available)) editorId = "godot"
  if (!editorId) editorId = config.defaultEditor
  var editor = config.editors[editorId] || config.editors[config.defaultEditor]

  if (editor) {
    var actionKind = "editor-gui"
    if (editor.kind === "terminal") actionKind = "editor-terminal"
    else if (editor.kind === "direct") actionKind = "editor-direct"
    actions.push({
      id: "editor:" + editorId,
      kind: actionKind,
      label: "Open in " + editor.label,
      hint: "Enter",
      enabled: editorAvailable(editor, available),
      editorId: editorId,
      command: resolveEditorCommand(editor, available, resolvedCommands)
    })
  }

  actions.push({
    id: "terminal",
    kind: "terminal",
    label: "Open terminal here",
    hint: "\u21e7Enter",
    enabled: commandAvailable("xdg-terminal-exec", available)
  })

  actions.push({
    id: "files",
    kind: "files",
    label: "Open file manager",
    hint: "\u2325Enter",
    enabled: commandAvailable("xdg-open", available)
  })

  var url = project.git ? remoteToWebUrl(project.git.remote) : ""
  actions.push({
    id: "github",
    kind: "github",
    label: url ? "Open repository in browser" : "No repository remote",
    hint: "Ctrl G",
    enabled: !!url,
    url: url
  })

  actions.push({
    id: "copy",
    kind: "copy",
    label: "Copy project path",
    hint: "Ctrl Y",
    enabled: commandAvailable("wl-copy", available)
  })

  if (project.git) {
    actions.push({
      id: "git:lazygit",
      kind: "terminal-cmd",
      label: "Open in lazygit",
      hint: "Ctrl \u21e7G",
      enabled: commandAvailable("lazygit", available),
      command: "lazygit"
    })
  }

  var tasks = project.tasks || []
  for (var i = 0; i < tasks.length; i++) {
    var t = tasks[i]
    var ok = !t.requires || commandAvailable(t.requires, available)
    actions.push({
      id: "task:" + t.name,
      kind: "task",
      label: "Run task: " + t.name,
      hint: i < 9 ? "Ctrl " + (i + 1) : "",
      enabled: ok,
      command: t.command,
      requires: t.requires || ""
    })
  }

  actions.push({id: "pin", kind: "pin", label: project.pinned ? "Unpin project" : "Pin project",
    hint: "Ctrl P", enabled: true})
  actions.push({id: "cycle-editor", kind: "cycle-editor", label: "Change editor",
    hint: "Ctrl E", enabled: availableEditors(config, available).length > 0})

  actions.push({id: "set-group", kind: "group", label: project.group ? "Move to group" : "Add to group",
    hint: "Ctrl M", enabled: true})
  if (project.group)
    actions.push({id: "clear-group", kind: "group", label: "Remove from group", enabled: true})
  if (project.manual)
    actions.push({id: "remove-manual", kind: "group", label: "Remove added project", enabled: true})
  var order = {Open: 0, Git: 1, Tasks: 2, Project: 3}
  for (var j = 0; j < actions.length; j++) {
    var action = actions[j]
    action.group = action.kind === "task" ? "Tasks"
      : (action.kind === "github" || action.kind === "terminal-cmd" ? "Git"
        : (["copy", "pin", "cycle-editor", "group"].indexOf(action.kind) >= 0 ? "Project" : "Open"))
    action.disabledReason = ""
    var required = []
    if (action.kind.indexOf("editor-") === 0) {
      if (!editorAvailable(editor, available) && editor.command) required.push(editor.command)
      if (editor.kind !== "direct") required.push("setsid", "uwsm-app")
      if (editor.kind === "terminal") required.push("xdg-terminal-exec")
    } else if (action.kind === "terminal") required = ["setsid", "uwsm-app", "xdg-terminal-exec"]
    else if (action.kind === "files") required = ["setsid", "uwsm-app", "xdg-open"]
    else if (action.kind === "github") required = ["setsid", "uwsm-app", "omarchy-launch-browser"]
    else if (action.kind === "terminal-cmd") required = ["setsid", "uwsm-app", "xdg-terminal-exec", "lazygit"]
    else if (action.kind === "copy") required = ["wl-copy"]
    else if (action.kind === "task") {
      if (action.requires) required.push(action.requires)
      var taskMode = config.taskMode || (config.tasksInTerminal === false ? "background" : "terminal")
      if (taskMode === "terminal") required.push("setsid", "uwsm-app", "xdg-terminal-exec")
      else if (taskMode !== "background") required.push("setsid")
      if (!action.command) action.disabledReason = "No command configured"
    }
    var missing = required.filter(function (cmd) { return !commandAvailable(cmd, available) })
    if (missing.length) action.disabledReason = "Missing: " + missing.join(", ")
    if (action.kind === "github" && !url) action.disabledReason = "No supported repository remote"
    if (action.kind === "cycle-editor" && !action.enabled) action.disabledReason = "No installed editors found"
    if (action.disabledReason) action.enabled = false
  }
  if (project.workspace && project.workspace.tasks.length) {
    var workspace = workspacePlan(project, config, available, actions[0], resolvedCommands)
    actions.splice(1, 0, {id: "workspace", kind: "workspace", group: "Open",
      label: "Open workspace", hint: "Ctrl W", commands: workspace.commands,
      disabledReason: workspace.error, enabled: !workspace.error})
  }
  if ((project.tasks || []).length || project.workspace) {
    actions.splice(project.workspace && project.workspace.tasks.length ? 2 : 1, 0,
      {id: "configure-workspace", kind: "workspace-setup", group: "Open",
        label: "Configure workspace", hint: project.workspace && project.workspace.tasks.length ? "" : "Ctrl W",
        enabled: true})
  }
  // Keep the editor first within Open and preserve task shortcut numbering.
  return actions.map(function (action, index) { return {action: action, index: index} })
    .sort(function (a, b) { return order[a.action.group] - order[b.action.group] || a.index - b.index })
    .map(function (entry) { return entry.action })
}

function workspacePlan(project, config, available, editorAction, resolvedCommands) {
  if (!editorAction || editorAction.kind.indexOf("editor-") !== 0 || !editorAction.enabled)
    return {error: (editorAction && editorAction.disabledReason) || "No available editor"}
  var commands = [commandFor(editorAction, project, config, null, available, resolvedCommands).argv]
  for (var i = 0; i < project.workspace.tasks.length; i++) {
    var name = project.workspace.tasks[i]
    var task = (project.tasks || []).find(function (task) { return task.name === name })
    if (!task || !task.command) return {error: "Missing workspace task: " + name}
    var missing = ["setsid", "uwsm-app", "xdg-terminal-exec"].concat(task.requires || [])
      .filter(function (tool) { return !commandAvailable(tool, available) })
    if (missing.length) return {error: "Missing: " + missing.join(", ")}
    commands.push(commandFor({kind: "task", command: task.command}, project, {taskMode: "terminal"}).argv)
  }
  return {commands: commands, error: ""}
}

// Returns { argv: [...] } for direct execution or { shell: "..." } for a
// string that must run under a shell, or { managed: {...} } for the task runner.
// null means "nothing to run".
function commandFor(action, project, config, forceMode, available, resolvedCommands) {
  if (!action) return null
  var path = project ? project.path : ""

  if (action.kind === "editor-gui" || action.kind === "editor-terminal" || action.kind === "editor-direct") {
    var editor = config.editors[action.editorId] || config.editors[config.defaultEditor]
    if (!editor) return null
    var args = editor.args || ["{path}"]
    var rendered = []
    for (var i = 0; i < args.length; i++) rendered.push(String(args[i]).replace("{path}", path))
    var execCmd = action.command || resolveEditorCommand(editor, available, resolvedCommands) || editor.command
    var cmd = [execCmd].concat(rendered)
    if (editor.kind === "terminal") {
      return { argv: ["setsid", "uwsm-app", "--", "xdg-terminal-exec", "--dir=" + path, "-e"].concat(cmd) }
    }
    if (editor.kind === "direct") return { argv: cmd }
    return { argv: ["setsid", "uwsm-app", "--"].concat(cmd) }
  }

  if (action.kind === "terminal")
    return { argv: ["setsid", "uwsm-app", "--", "xdg-terminal-exec", "--dir=" + path] }

  if (action.kind === "files")
    return { argv: ["setsid", "uwsm-app", "--", "xdg-open", path] }

  if (action.kind === "github") {
    if (!action.url) return null
    return { argv: ["setsid", "uwsm-app", "--", "omarchy-launch-browser", action.url] }
  }

  if (action.kind === "copy")
    return { shell: "printf %s " + shellQuote(path) + " | wl-copy" }

  if (action.kind === "terminal-cmd") {
    if (!action.command) return null
    return terminalArgv(path, "cd " + shellQuote(path) + " && " + action.command, "io.github.anky209e.project-manager.task")
  }

  if (action.kind === "task") {
    if (!action.command) return null
    var cmd = "cd " + shellQuote(path) + " && " + action.command
    var mode = forceMode || (config && config.taskMode ? config.taskMode : "managed")
    if (mode === "managed") return { managed: { path: path, command: action.command,
      label: action.label, projectName: project.name } }
    if (mode === "background") return { shell: cmd }
    return terminalArgv(path, cmd, "io.github.anky209e.project-manager.task")
  }

  return null
}

// Launch `command` in a terminal rooted at `dir`, keeping the window open so
// its output stays readable.
function terminalArgv(dir, command, appId) {
  var hold = "; st=$?; printf '\\n[exit %s] ' \"$st\"; read -r _"
  return {
    argv: [
      "setsid", "uwsm-app", "--", "xdg-terminal-exec",
      "--dir=" + dir, "--app-id=" + appId,
      "-e", "bash", "-lc", command + hold
    ]
  }
}

// --------------------------------------------------------- clone / create

function configuredRoots(config, home) {
  var raw = (config && config.discovery && config.discovery.roots) || []
  var out = []
  var seen = {}
  for (var i = 0; i < raw.length; i++) {
    var expanded = expandPath(raw[i], home)
    var key = pathKey(expanded)
    if (!expanded || seen[key]) continue
    seen[key] = true
    out.push(expanded)
  }
  if (out.length === 0) out.push(expandPath("~/Projects", home))
  return out
}

function defaultRoot(config, home) {
  return configuredRoots(config, home)[0]
}

function sanitizeProjectName(name) {
  var n = String(name || "").trim().replace(/^[-]+/, "")
  if (!n || /[\x00-\x1f\x7f]/.test(n) || n.indexOf("/") >= 0 || n === "." || n === "..") return ""
  return n
}

function cloneCommand(config, home, url, targetRoot) {
  var u = String(url || "").trim()
  if (/[\x00-\x1f\x7f]/.test(u) || !/^(https?:\/\/|git@|ssh:\/\/|git:\/\/|file:\/\/|\/)/.test(u)) return null
  var root = targetRoot ? expandPath(targetRoot, home) : defaultRoot(config, home)
  var cmd = 'mkdir -p -- "$1" && cd -- "$1" && GIT_TERMINAL_PROMPT=0 git clone -- "$2"'
  return {
    argv: ["bash", "-lc", cmd, "project-manager", root, u],
    managed: {
      path: root,
      command: "mkdir -p -- " + shellQuote(root) + " && GIT_TERMINAL_PROMPT=0 git clone --progress -- " + shellQuote(u),
      label: "Clone repository",
      projectName: root
    }
  }
}

function newProjectCommand(config, home, name, targetRoot) {
  var n = sanitizeProjectName(name)
  if (!n) return null
  var root = targetRoot ? expandPath(targetRoot, home) : defaultRoot(config, home)
  var dir = root.replace(/\/+$/, "") + "/" + n
  var command = 'mkdir -p -- "$1" || exit; '
    + 'if [[ -e "$2" || -L "$2" ]]; then echo "Project already exists" >&2; exit 1; fi; '
    + 'mkdir -- "$2" && git -C "$2" init'
  return { argv: ["bash", "-c", command, "project-manager", root, dir], path: dir }
}

function addFolderCommand(home, rawPath) {
  var s = String(rawPath || "").trim()
  if (!s || /[\x00-\x1f\x7f]/.test(s)) return null
  var expanded = expandPath(s, home)
  if (!expanded || expanded.charAt(0) !== "/") return null
  var script = 'dir="$1"; [[ -d $dir ]] || { echo "Folder does not exist" >&2; exit 1; }; realpath -e -- "$dir"'
  return { argv: ["bash", "-c", script, "project-manager", expanded], path: expanded }
}

function openConfigCommand(configPath, examplePath, config, available, resolvedCommands) {
  var cfg = config || defaultConfig()
  var editorId = cfg.defaultEditor
  var avail = availableEditors(cfg, available)
  if (avail.indexOf(editorId) < 0) editorId = avail[0] || ""
  var editor = editorId ? cfg.editors[editorId] : null
  if (!editor) return null
  var openArgv = commandFor(
    { kind: "editor-" + editor.kind, editorId: editorId, command: resolveEditorCommand(editor, available, resolvedCommands) },
    { path: configPath }, cfg
  ).argv
  var seed = 'mkdir -p -- "$(dirname "$1")"; if [[ ! -e "$1" && -f "$2" ]]; then cp -- "$2" "$1"; fi; exec "${@:3}"'
  return { argv: ["bash", "-c", seed, "project-manager", configPath, examplePath || ""].concat(openArgv) }
}

// ---------------------------------------------------------- preferences

function parsePreferences(raw) {
  try {
    var data = typeof raw === "string" ? JSON.parse(raw) : raw
    if (!isObject(data) || data.version !== 1 || !isObject(data.projects)) return {version: 1, projects: {}}
    var projects = {}
    for (var path in data.projects) {
      if (path.charAt(0) !== "/" || !isObject(data.projects[path])) continue
      var entry = data.projects[path], clean = {}
      if (typeof entry.pinned === "boolean") clean.pinned = entry.pinned
      if (typeof entry.editor === "string") clean.editor = entry.editor
      if (typeof entry.group === "string") clean.group = groupName(entry.group)
      if (Array.isArray(entry.workspaceTasks)) clean.workspaceTasks = workspaceTasks(entry.workspaceTasks)
      if (entry.added === true) clean.added = true
      projects[pathKey(path)] = clean
    }
    return {version: 1, projects: projects}
  } catch (e) { return {version: 1, projects: {}} }
}

function updatePreference(preferences, path, field, value) {
  var out = parsePreferences(preferences)
  var key = pathKey(path)
  if (key.charAt(0) !== "/") return out
  var entry = out.projects[key] || {}
  if (field === "pinned" && typeof value === "boolean") entry.pinned = value
  if (field === "editor" && typeof value === "string") entry.editor = value
  if (field === "group" && typeof value === "string") entry.group = groupName(value)
  if (field === "workspaceTasks" && Array.isArray(value)) entry.workspaceTasks = workspaceTasks(value)
  if (field === "added" && typeof value === "boolean") {
    if (value) entry.added = true
    else delete entry.added
  }
  if (Object.keys(entry).length === 0) delete out.projects[key]
  else out.projects[key] = entry
  return out
}

function applyPreferences(projects, preferences, config, available) {
  var prefs = parsePreferences(preferences).projects
  return projects.map(function (project) {
    var p = {}
    for (var key in project) p[key] = project[key]
    var saved = prefs[pathKey(p.path)] || {}
    if (typeof saved.pinned === "boolean") p.pinned = saved.pinned
    if (typeof saved.group === "string") p.group = saved.group
    if (Array.isArray(saved.workspaceTasks)) p.workspace = {tasks: saved.workspaceTasks}
    if (saved.editor && config.editors[saved.editor]) p.editor = saved.editor
    var id = p.editor
    if (!id && p.godot && config.editors.godot
        && editorAvailable(config.editors.godot, available)) id = "godot"
    if (!id) id = config.defaultEditor
    p.editorId = id
    p.editorLabel = config.editors[id] ? config.editors[id].label : id
    return p
  })
}

// ---------------------------------------------------------------- usage

function parseUsage(raw) {
  try {
    var data = JSON.parse(String(raw || "{}"))
    if (!isObject(data)) return {}
    var out = {}
    for (var k in data) {
      if (!isObject(data[k])) continue
      out[k] = { count: Number(data[k].count || 0) || 0, last: Number(data[k].last || 0) || 0 }
    }
    return out
  } catch (e) {
    return {}
  }
}

function recordUsage(usage, path, now) {
  var out = {}
  for (var k in usage) out[k] = usage[k]
  var entry = out[path] || { count: 0, last: 0 }
  out[path] = { count: (Number(entry.count || 0) || 0) + 1, last: Number(now || 0) }
  return out
}

if (typeof module !== "undefined") {
  module.exports = {
    groupProjects: groupProjects,
    preferredGroup: preferredGroup,
    matchingGroups: matchingGroups,
    lastUsedProject: lastUsedProject,
    parsePreferences: parsePreferences,
    updatePreference: updatePreference,
    applyPreferences: applyPreferences,
    isObject: isObject,
    expandPath: expandPath,
    basename: basename,
    pathKey: pathKey,
    shellQuote: shellQuote,
    defaultConfig: defaultConfig,
    normalizeConfig: normalizeConfig,
    scanArgs: scanArgs,
    parseScan: parseScan,
    mergeProjects: mergeProjects,
    rankProjects: rankProjects,
    frecencyScore: frecencyScore,
    filterProjects: filterProjects,
    hasFilterToken: hasFilterToken,
    toggleFilterToken: toggleFilterToken,
    gitSummary: gitSummary,
    remoteToWebUrl: remoteToWebUrl,
    projectRow: projectRow,
    fuzzyScore: fuzzyScore,
    projectMatchScore: projectMatchScore,
    highlightHtml: highlightHtml,
    escapeHtml: escapeHtml,
    typeIcon: typeIcon,
    typeLabel: typeLabel,
    primaryType: primaryType,
    commandAvailable: commandAvailable,
    editorAvailable: editorAvailable,
    resolveEditorCommand: resolveEditorCommand,
    availableEditors: availableEditors,
    actionsFor: actionsFor,
    commandFor: commandFor,
    terminalArgv: terminalArgv,
    configuredRoots: configuredRoots,
    defaultRoot: defaultRoot,
    sanitizeProjectName: sanitizeProjectName,
    cloneCommand: cloneCommand,
    newProjectCommand: newProjectCommand,
    addFolderCommand: addFolderCommand,
    openConfigCommand: openConfigCommand,
    parseUsage: parseUsage,
    recordUsage: recordUsage
  }
}
