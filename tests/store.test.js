const assert = require('node:assert/strict')
const { test } = require('node:test')
const Store = require('../ProjectStore.js')

test('configured project names survive discovery', () => {
  const config = Store.normalizeConfig({ projects: [
    { path: '/tmp/demo', name: 'Custom name' },
    { path: '/tmp/other' }
  ] }, '/home/test')
  const projects = Store.mergeProjects([
    { path: '/tmp/demo', name: 'demo' },
    { path: '/tmp/other', name: 'other' }
  ], config)
  assert.deepEqual(projects.map(p => p.name), ['Custom name', 'other'])
})

test('clone commands finish after Git and propagate errors', () => {
  const fs = require('node:fs')
  const os = require('node:os')
  const path = require('node:path')
  const cp = require('node:child_process')
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'project-manager-clone-'))
  try {
    const source = path.join(dir, 'source')
    cp.execFileSync('git', ['init', '-q', source])
    const root = path.join(dir, 'new root')
    const config = Store.normalizeConfig({discovery: {roots: [root]}}, dir)
    const command = Store.cloneCommand(config, dir, source).argv
    assert.equal(cp.spawnSync(command[0], command.slice(1)).status, 0)
    assert.ok(fs.existsSync(path.join(root, 'source', '.git')))
    assert.notEqual(cp.spawnSync(command[0], command.slice(1)).status, 0)
  } finally { fs.rmSync(dir, {recursive: true, force: true}) }
})

test('creating projects refuses an existing destination', () => {
  const fs = require('node:fs')
  const os = require('node:os')
  const path = require('node:path')
  const cp = require('node:child_process')
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'project-manager-create-'))
  try {
    const root = path.join(dir, 'project root')
    const existing = path.join(root, 'existing project')
    fs.mkdirSync(existing, {recursive: true})
    const config = Store.normalizeConfig({discovery: {roots: [root]}}, dir)
    const create = name => {
      const [program, ...args] = Store.newProjectCommand(config, dir, name).argv
      return cp.spawnSync(program, args, {encoding: 'utf8'})
    }
    const collision = create('existing project')
    assert.notEqual(collision.status, 0)
    assert.match(collision.stderr, /Project already exists/)
    assert.equal(fs.existsSync(path.join(existing, '.git')), false)
    assert.equal(create("fresh project's folder").status, 0)
    assert.ok(fs.existsSync(path.join(root, "fresh project's folder", '.git')))
  } finally { fs.rmSync(dir, {recursive: true, force: true}) }
})

test('scanner aliases preserve metadata and suppress duplicate configured paths', () => {
  const config = Store.normalizeConfig({projects: [
    {path: '~/linked/../linked/demo/', name: 'Linked project', pinned: true,
      editor: 'nvim', tags: ['custom'], tasks: {Build: 'make'}}
  ]}, '/home/test')
  const scan = Store.parseScan(JSON.stringify({projects: [
    {path: '/real/demo', name: 'demo', aliases: ['/home/test/linked/../linked/demo/']}
  ]}))
  const projects = Store.mergeProjects(scan.projects, config)
  assert.equal(projects.length, 1)
  assert.equal(projects[0].path, '/real/demo')
  assert.equal(projects[0].name, 'Linked project')
  assert.equal(projects[0].pinned, true)
  assert.equal(projects[0].editor, 'nvim')
  assert.deepEqual(projects[0].tags, ['custom'])
  assert.equal(projects[0].tasks[0].command, 'make')
})

test('preferences persist explicit unpin and editor choices without changing config', () => {
  const config = Store.normalizeConfig({projects: [{path: '/tmp/demo', pinned: true}]}, '/home/test')
  const original = Store.mergeProjects([], config)
  let prefs = Store.parsePreferences('')
  prefs = Store.updatePreference(prefs, '/tmp/demo/', 'pinned', false)
  prefs = Store.updatePreference(prefs, '/tmp/demo', 'editor', 'nvim')
  const restored = Store.parsePreferences(JSON.stringify(prefs))
  const projects = Store.applyPreferences(original, restored, config, ['nvim'])
  assert.equal(projects[0].pinned, false)
  assert.equal(projects[0].editorId, 'nvim')
  assert.equal(projects[0].editorLabel, 'Neovim')
  assert.equal(original[0].pinned, true)
  assert.equal(original[0].editor, '')
  assert.equal(config.projects[0].pinned, true)
})

test('malformed preferences and removed editors fall back safely', () => {
  const config = Store.normalizeConfig({}, '/home/test')
  const projects = Store.mergeProjects([{path: '/tmp/demo'}], config)
  for (const raw of ['bad json', 'null', '{"version":9,"projects":{}}']) {
    assert.deepEqual(Store.parsePreferences(raw), {version: 1, projects: {}})
  }
  const preferences = {version: 1, projects: {'/tmp/demo': {editor: 'removed', pinned: 'yes'}}}
  assert.equal(Store.applyPreferences(projects, preferences, config, [])[0].editorId, 'omarchy')
  assert.equal(Store.applyPreferences(projects, preferences, config, [])[0].pinned, false)
})

test('actions are grouped without changing task shortcut order and explain missing tools', () => {
  const config = Store.normalizeConfig({}, '/home/test')
  const project = {path: '/tmp/demo', name: 'Demo', tasks: [
    {name: 'Build', command: 'make', requires: 'make'},
    {name: 'Test', command: 'make test', requires: 'make'}
  ]}
  const actions = Store.actionsFor(project, config, ['setsid'])
  assert.deepEqual([...new Set(actions.map(a => a.group))], ['Open', 'Git', 'Tasks', 'Project'])
  assert.equal(actions[0].kind, 'editor-direct')
  assert.equal(actions[0].enabled, false)
  assert.match(actions[0].disabledReason, /omarchy-launch-editor/)
  const tasks = actions.filter(a => a.kind === 'task')
  assert.deepEqual(tasks.map(t => t.hint), ['Ctrl 1', 'Ctrl 2'])
  assert.match(tasks[0].disabledReason, /make/)
  const enabled = Store.actionsFor(project, config, ['setsid', 'make']).filter(a => a.kind === 'task')
  assert.equal(enabled[0].enabled, true)
})

test('task execution defaults to managed, with legacy modes preserved', () => {
  const project = {path: "/tmp/project 'quoted'", name: 'Demo'}
  const task = {kind: 'task', command: 'echo hi', label: 'Test'}
  const managed = Store.normalizeConfig({}, '/home/test')
  assert.equal(managed.taskMode, 'managed')
  assert.equal(Store.commandFor(task, project, managed).managed.path, project.path)
  assert.ok(Store.commandFor(task, project, Store.normalizeConfig({tasksInTerminal: true}, '')).argv.includes('xdg-terminal-exec'))
  assert.ok(Store.commandFor(task, project, Store.normalizeConfig({tasksInTerminal: false}, '')).shell.includes('echo hi'))
  assert.equal(Store.normalizeConfig({taskMode: 'managed', tasksInTerminal: true}, '').taskMode, 'managed')
})

test('matching pinned projects stay first in search results', () => {
  const projects = [
    {name: 'Demo', path: '/tmp/demo', pinned: false},
    {name: 'A demo project', path: '/tmp/pinned', pinned: true}
  ]
  assert.equal(Store.filterProjects(projects, 'demo')[0].path, '/tmp/pinned')
  assert.equal(Store.filterProjects(projects, 'no match').length, 0)
})

test('browser links discard remote credentials, query strings and fragments', () => {
  const cases = [
    ['https://user:secret@example.com/org/repo.git?token=secret#secret', 'https://example.com/org/repo'],
    ['https://user:secret@example.com/org/repo.git.git', 'https://example.com/org/repo.git'],
    ['HTTP://token@localhost:3000/org/repo', 'http://localhost:3000/org/repo'],
    ['ssh://user:secret@example.com/org/repo.git', 'https://example.com/org/repo'],
    ['git://user:secret@example.com/org/repo.git', 'https://example.com/org/repo'],
    ['git@example.com:org/repo.git', 'https://example.com/org/repo'],
    ['git@[::1]:org/repo.git', 'https://[::1]/org/repo'],
    ['https://user:secret@/org/repo', ''],
    ['file:///tmp/repo', ''],
    ['https://example.com/org/repo\nsecret', ''],
    ['https://example.com/org\\repo', '']
  ]
  for (const [remote, expected] of cases) {
    assert.equal(Store.remoteToWebUrl(remote), expected)
    const config = Store.normalizeConfig({}, '/home/test')
    const parsed = Store.parseScan(JSON.stringify({projects: [{path: '/tmp/demo', git: {remote}}]}))
    assert.equal(Store.remoteToWebUrl(parsed.projects[0].git.remote), expected)
    const project = parsed.projects[0]
    const action = Store.actionsFor(project, config, ['setsid', 'uwsm-app', 'omarchy-launch-browser'])
      .find(a => a.kind === 'github')
    assert.equal(action.enabled, Boolean(expected))
    if (expected) assert.equal(Store.commandFor(action, project, config).argv.at(-1), expected)
    assert.ok(!JSON.stringify(parsed).includes('secret'))
  }
})

test('project groups precede ungrouped pins and keep ranking within each group', () => {
  const config = Store.normalizeConfig({projects: [
    {name: 'Loose', path: '/tmp/loose', pinned: true},
    {name: 'Server', path: '/tmp/server', group: 'Work'},
    {name: 'Client', path: '/tmp/client', group: 'work', pinned: true}
  ]}, '/home/test')
  const prefs = Store.updatePreference({}, '/tmp/server', 'group', ' Work ')
  const projects = Store.rankProjects(Store.applyPreferences(Store.mergeProjects([], config), prefs, config, []), {}, 0)
  const grouped = Store.groupProjects(projects)
  assert.deepEqual(grouped.map(row => row.project.name), ['Client', 'Server', 'Loose'])
  assert.equal(grouped[0].section, grouped[1].section)
  assert.deepEqual(Store.filterProjects(projects, 'work').map(p => p.name), ['Client', 'Server'])
  assert.equal(Store.preferredGroup(' WORK ', projects).toLowerCase(), 'work')
  assert.equal(Store.matchingGroups(projects, 'OR').length, 1)
  assert.equal(Store.matchingGroups(projects, 'next').length, 0)
  const cleared = Store.updatePreference(prefs, '/tmp/server', 'group', '')
  assert.equal(Store.applyPreferences(projects, cleared, config, []).find(p => p.name === 'Server').group, '')
})

test('resume picks the most recently used available project across path aliases', () => {
  const projects = [{path: '/first'}, {path: '/second', aliases: ['/linked/']}]
  assert.equal(Store.lastUsedProject(projects, {'/missing': {last: 99}, '/first': {last: 4}, '/linked': {last: 8}}),
    projects[1])
  assert.equal(Store.lastUsedProject(projects, {}), null)
})

test('workspace launches the saved editor and the named tasks in separate terminals', () => {
  const config = Store.normalizeConfig({projects: [
    {path: '/tmp/example', workspace: {tasks: ['build', 'test', 'build']},
      tasks: {build: 'make build', test: 'make test'}}
  ]}, '/home/test')
  const project = Store.mergeProjects([], config)[0]
  const available = ['code', 'setsid', 'uwsm-app', 'xdg-terminal-exec']
  const workspace = (tools, editor = 'vscode') => Store.actionsFor(project, config, tools, editor)
    .find(action => action.id === 'workspace')
  const action = workspace(available)
  assert.equal(action.enabled, true)
  assert.deepEqual(action.commands[0].slice(-2), ['code', project.path])
  assert.equal(action.commands.length, 3)
  assert.ok(action.commands.slice(1).every(argv => argv.includes('xdg-terminal-exec')))
  assert.match(action.commands[1].at(-1), /make build/)
  assert.match(action.commands[2].at(-1), /make test/)
  assert.match(workspace(available.slice(0, -1)).disabledReason, /xdg-terminal-exec/)
  assert.match(workspace(available, 'nvim').disabledReason, /nvim/)
  project.tasks.pop()
  assert.match(workspace(available).disabledReason, /Missing workspace task: test/)
})

test('workspace task selections persist and can override configured defaults', () => {
  const config = Store.normalizeConfig({projects: [{path: '/tmp/project', workspace: {tasks: ['Build']}}]}, '')
  const projects = Store.mergeProjects([], config)
  const prefs = Store.updatePreference({}, '/tmp/project', 'workspaceTasks', ['Test', 'Test', 4])
  const reopened = Store.parsePreferences(JSON.stringify(prefs))
  assert.deepEqual(Store.applyPreferences(projects, reopened, config, [])[0].workspace.tasks, ['Test'])
  const cleared = Store.updatePreference(reopened, '/tmp/project', 'workspaceTasks', [])
  assert.deepEqual(Store.applyPreferences(projects, cleared, config, [])[0].workspace.tasks, [])
})

test('rankProjects respects usage recorded under project aliases and rejects control chars in prompts', () => {
  const ranked = Store.rankProjects([
    {name: 'Alpha', path: '/real/alpha', aliases: []},
    {name: 'Beta', path: '/real/beta', aliases: ['/linked/beta/']}
  ], {'/linked/beta': {count: 3, last: 1000}}, 1000)
  assert.equal(ranked[0].name, 'Beta')
  assert.equal(Store.sanitizeProjectName('bad\nname'), '')
  assert.equal(Store.cloneCommand({}, '/home/test', 'https://example.com/repo.git\necho'), null)
  const clone = Store.cloneCommand({}, '/home/test', 'https://example.com/repo.git')
  assert.equal(clone.argv.at(-1), 'https://example.com/repo.git')
  assert.ok(clone.argv.join(' ').includes('GIT_TERMINAL_PROMPT=0'))
  assert.ok(clone.managed && clone.managed.command.includes('git clone --progress'))
})

test('filterProjects supports @dirty, @pinned, @git, group:, and type: tokens', () => {
  const projects = [
    {name: 'Alpha', path: '/a', pinned: true, group: 'Work', types: ['rust'], git: {branch: 'main', dirty: true}},
    {name: 'Beta', path: '/b', pinned: false, group: 'Personal', types: ['node'], git: {branch: 'dev', dirty: false}},
    {name: 'Gamma', path: '/c', pinned: false, group: '', types: ['python'], git: null}
  ]
  assert.deepEqual(Store.filterProjects(projects, '@dirty').map(p => p.name), ['Alpha'])
  assert.deepEqual(Store.filterProjects(projects, '@pinned').map(p => p.name), ['Alpha'])
  assert.deepEqual(Store.filterProjects(projects, '@git').map(p => p.name), ['Alpha', 'Beta'])
  assert.deepEqual(Store.filterProjects(projects, 'group:work').map(p => p.name), ['Alpha'])
  assert.deepEqual(Store.filterProjects(projects, 'type:node dev').map(p => p.name), ['Beta'])
  assert.equal(Store.hasFilterToken('@dirty api', '@DIRTY'), true)
  assert.equal(Store.toggleFilterToken('api', '@dirty'), 'api @dirty')
  assert.equal(Store.toggleFilterToken('api @dirty', '@dirty'), 'api')
})

test('multi-root helpers, task terminal override, editor reset, and config command work', () => {
  const config = Store.normalizeConfig({discovery: {roots: ['~/Code', '~/Code/', '~/Work']}}, '/home/test')
  assert.deepEqual(Store.configuredRoots(config, '/home/test'), ['/home/test/Code', '/home/test/Work'])
  const created = Store.newProjectCommand(config, '/home/test', 'app', '/home/test/Work')
  assert.equal(created.path, '/home/test/Work/app')
  const taskCmd = Store.commandFor({kind: 'task', command: 'echo hi', label: 'Echo'}, {path: '/a', name: 'A'}, config, 'terminal')
  assert.ok(taskCmd.argv.includes('xdg-terminal-exec'))
  const clearedEditor = Store.updatePreference({version: 1, projects: {'/a': {editor: 'nvim'}}}, '/a', 'editor', '')
  assert.equal(Store.applyPreferences([{path: '/a', editor: '', godot: false}], clearedEditor, config, [])[0].editorId, 'omarchy')
  const cfgCmd = Store.openConfigCommand('/home/test/.config/omarchy/project-manager.json', '/tmp/example.json', config, ['omarchy-launch-editor'])
  assert.ok(cfgCmd.argv.includes('omarchy-launch-editor'))
})

test('parseScan enforces output size limits and bounds tasks and task names', () => {
  assert.equal(Store.parseScan('x'.repeat(2097153)), null)
  const manyTasks = Array.from({length: 40}, (_, i) => ({
    name: `task-${i}-\n` + 'n'.repeat(200),
    command: `echo ${i}`
  }))
  const parsed = Store.parseScan(JSON.stringify({
    projects: [{path: '/tmp/bounded', name: 'Demo\x1b[31m', tasks: manyTasks}]
  }))
  assert.equal(parsed.projects[0].tasks.length, 24)
  assert.ok(parsed.projects[0].tasks.every(t => t.name.length <= 160 && !/[\x00-\x1f\x7f]/.test(t.name)))
  assert.ok(!/[\x00-\x1f\x7f]/.test(parsed.projects[0].name))
})

test('editor detection supports plain, Arch zeditor alias, JetBrains IDEs, and resolvedCommands paths', () => {
  const config = Store.normalizeConfig({}, '/home/test')
  const available = ['omarchy-launch-editor', 'plain', 'zeditor', 'helix', 'idea', 'setsid', 'uwsm-app']
  const resolved = { idea: '/home/test/.local/share/JetBrains/Toolbox/scripts/idea' }
  const detected = Store.availableEditors(config, available)
  for (const id of ['omarchy', 'plain', 'zed', 'helix', 'idea']) {
    assert.ok(detected.includes(id), `Expected ${id} in availableEditors`)
  }
  assert.ok(!detected.includes('cursor'))

  const project = { path: '/tmp/app', name: 'App', tasks: [] }
  const zedAction = Store.actionsFor(project, config, available, 'zed', resolved)[0]
  assert.equal(zedAction.enabled, true)
  assert.deepEqual(Store.commandFor(zedAction, project, config).argv, ['setsid', 'uwsm-app', '--', 'zeditor', '/tmp/app'])

  const plainAction = Store.actionsFor(project, config, available, 'plain', resolved)[0]
  assert.deepEqual(Store.commandFor(plainAction, project, config).argv, ['setsid', 'uwsm-app', '--', 'plain', '--', '/tmp/app'])

  const ideaAction = Store.actionsFor(project, config, available, 'idea', resolved)[0]
  assert.deepEqual(Store.commandFor(ideaAction, project, config).argv, [
    'setsid', 'uwsm-app', '--', '/home/test/.local/share/JetBrains/Toolbox/scripts/idea', '/tmp/app'
  ])

  const args = Store.scanArgs(config, '/tmp/project-manager.sh', '/home/test')
  assert.ok(args.includes('zeditor'))
  assert.ok(args.includes('plain'))
  assert.ok(args.includes('idea'))

  // Legacy config with `{ zed: { command: 'zed' } }` (no `commands`) still inherits `zeditor` alias.
  const legacyCfg = Store.normalizeConfig({
    editors: {
      zed: { label: 'Zed', command: 'zed', args: ['{path}'], kind: 'gui' },
      customZed: undefined
    }
  }, '/home/test')
  assert.ok(Store.scanArgs(legacyCfg, '/tmp/project-manager.sh', '/home/test').includes('zeditor'))
  assert.ok(Store.availableEditors(legacyCfg, ['zeditor']).includes('zed'))

  // Explicit custom command override replaces aliases instead of inheriting them.
  const customCfg = Store.normalizeConfig({
    editors: { zed: { label: 'Custom Zed', command: '/opt/my-zed', args: ['{path}'], kind: 'gui' } }
  }, '/home/test')
  assert.deepEqual(customCfg.editors.zed.commands, ['/opt/my-zed'])
})

test('manually added project folders persist in preferences, join scanArgs, and can be removed', () => {
  const fs = require('node:fs')
  const os = require('node:os')
  const path = require('node:path')
  const cp = require('node:child_process')
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'project-manager-addfolder-'))
  try {
    const folder = path.join(tmp, 'manual-folder')
    fs.mkdirSync(folder)
    const cmd = Store.addFolderCommand('/home/test', folder)
    assert.ok(cmd)
    const run = cp.spawnSync(cmd.argv[0], cmd.argv.slice(1), { encoding: 'utf8' })
    assert.equal(run.status, 0)
    assert.equal(run.stdout.trim(), folder)

    const missing = Store.addFolderCommand('/home/test', path.join(tmp, 'does-not-exist'))
    assert.notEqual(cp.spawnSync(missing.argv[0], missing.argv.slice(1), { encoding: 'utf8' }).status, 0)
    assert.equal(Store.addFolderCommand('/home/test', 'relative/no-slash'), null)

    const config = Store.normalizeConfig({ discovery: { enabled: false } }, '/home/test')
    let prefs = Store.updatePreference({}, folder, 'added', true)
    assert.equal(Store.parsePreferences(JSON.stringify(prefs)).projects[folder].added, true)

    const scan = Store.scanArgs(config, '/tmp/project-manager.sh', '/home/test', prefs)
    assert.ok(scan.includes(folder))

    const merged = Store.mergeProjects([], config, '/home/test', prefs)
    assert.equal(merged.length, 1)
    assert.equal(merged[0].path, folder)
    assert.equal(merged[0].manual, true)
    assert.ok(Store.actionsFor(merged[0], config, []).some(a => a.id === 'remove-manual'))

    prefs = Store.updatePreference(prefs, folder, 'added', false)
    assert.equal(prefs.projects[folder], undefined)
    assert.equal(Store.mergeProjects([], config, '/home/test', prefs).length, 0)
  } finally { fs.rmSync(tmp, { recursive: true, force: true }) }
})
