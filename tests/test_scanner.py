import json
import os
import shutil
import sys
from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / 'project-manager.sh'


class ScannerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        self.env = dict(os.environ, PATH=str(self.bin) + ':' + os.environ['PATH'])

    def tool(self, name, body='exit 0'):
        path = self.bin / name
        path.write_text('#!/bin/bash\n' + body + '\n')
        path.chmod(0o755)

    def scan(self, *args):
        return json.loads(subprocess.check_output(
            ['bash', str(SCRIPT), 'scan', *map(str, args)], env=self.env, text=True))

    def test_generated_task_tools_are_available(self):
        self.tool('npm')
        (self.root / 'package.json').write_text('{"scripts":{"test":"true"}}')
        result = self.scan('--', self.root)
        self.assertIn('npm', result['availableCommands'])
        self.assertIn('npm', [t['requires'] for t in result['projects'][0]['tasks']])

    def test_script_names_are_literal_arguments(self):
        capture = self.root / 'args.json'
        self.tool('npm', 'python3 -c \'import json,sys; json.dump(sys.argv[1:],open(sys.argv[1],"w"))\' "$CAPTURE" "$@"')
        name = "dev; touch INJECTED $(touch SUBSTITUTED) 'quoted'"
        (self.root / 'package.json').write_text(json.dumps({'scripts': {name: 'true'}}))
        result = self.scan('--', self.root)
        command = result['projects'][0]['tasks'][1]['command']
        subprocess.run(['bash', '-c', command], cwd=self.root,
                       env=dict(self.env, CAPTURE=str(capture)), check=True)
        self.assertEqual(json.loads(capture.read_text())[1:], ['run', '--', name])
        self.assertFalse((self.root / 'INJECTED').exists())
        self.assertFalse((self.root / 'SUBSTITUTED').exists())

    def git(self, *args):
        return subprocess.run(['git', *map(str, args)], check=True,
                              capture_output=True, text=True)

    def test_discovers_worktrees_and_submodules(self):
        repo = self.root / 'repo'
        self.git('init', repo)
        self.git('-C', repo, '-c', 'user.name=Test', '-c', 'user.email=test@example.com',
                 'commit', '--allow-empty', '-m', 'Initial')
        worktree = self.root / 'worktree'
        self.git('-C', repo, 'worktree', 'add', worktree)
        self.git('-c', 'protocol.file.allow=always', '-C', repo,
                 'submodule', 'add', repo, 'sub')
        result = self.scan('--root', self.root)
        projects = {p['path']: p for p in result['projects']}
        for path in (repo, worktree, repo / 'sub'):
            self.assertIn(str(path), projects)
            self.assertIsNotNone(projects[str(path)]['git'])

    def test_discovers_newline_paths_including_trailing_newlines(self):
        repo = self.root / 'line\nbreak\n'
        self.git('init', repo)
        result = self.scan('--root', self.root)
        self.assertEqual([p['path'] for p in result['projects']], [str(repo)])
        self.assertEqual(result['projects'][0]['name'], repo.name)

    def test_git_status_uses_discovery_overrides(self):
        self.git('init', self.root)
        self.git('-C', self.root, 'config', 'filter.example.required', 'true')
        self.env['GIT_DIR'] = str(self.root / 'missing')
        log = self.record_dependency_arguments()
        project = self.scan('--', self.root)['projects'][0]
        self.assertIsNotNone(project['git'])
        argv = next(record['argv'] for record in map(json.loads, log.read_text().splitlines())
                    if Path(record['argv'][0]).name == 'git' and 'status' in record['argv'])
        for argument in ('--no-optional-locks', '--no-lazy-fetch', 'core.fsmonitor=false',
                         'filter.example.clean=', 'filter.example.process=', 'filter.example.required=false'):
            self.assertIn(argument, argv)

    def test_canonical_projects_include_configured_aliases(self):
        repo = self.root / 'real' / 'repo'
        repo.mkdir(parents=True)
        self.git('init', repo)
        alias = self.root / 'linked'
        alias.symlink_to(repo.parent, target_is_directory=True)
        configured = str(alias / 'repo') + '/../repo/'
        result = self.scan('--root', self.root, '--', configured, repo)
        self.assertEqual(len(result['projects']), 1)
        project = result['projects'][0]
        self.assertEqual(project['path'], str(repo))
        self.assertIn(configured, project['aliases'])

    def test_make_and_just_tasks_coexist_with_language_tasks(self):
        (self.root / 'package.json').write_text('{"scripts":{"test":"true"}}')
        (self.root / 'Makefile').write_text('build:\n\ttrue\n')
        (self.root / '.justfile').write_text(
            'export TOKEN := "value"\n'
            'value := "text"\n'
            'set shell := ["bash", "-c"]\n'
            'import "shared.just"\n'
            '[private]\n'
            'build:\n    true\n'
            '@quiet: build\n    true\n'
            'test arg:\n    true\n'
            '# comment:\n'
        )
        project = self.scan('--', self.root)['projects'][0]
        self.assertEqual(project['types'], ['node', 'make', 'just'])
        names = {t['name'] for t in project['tasks']}
        self.assertIn('npm run test', names)
        self.assertIn('make build', names)
        self.assertEqual({n for n in names if n.startswith('just ')},
                         {'just build', 'just quiet'})

    def record_dependency_arguments(self):
        log = self.root / 'dependency-arguments.jsonl'
        self.env['SCANNER_ARGV_LOG'] = str(log)
        # Instrument actual child argv before exec, without recording the user's
        # environment. All credential markers in these tests are synthetic.
        for name in ('git', 'jq', 'sed', 'grep', 'head', 'sort', 'basename',
                     'realpath', 'find', 'mktemp', 'rm', 'awk'):
            executable = shutil.which(name)
            self.assertIsNotNone(executable)
            wrapper = self.bin / name
            wrapper.write_text(
                '#!' + sys.executable + '\n'
                'import json, os, sys\n'
                'with open("/proc/self/cmdline", "rb") as source:\n'
                '    proc_argv = source.read().decode().split("\\0")\n'
                'with open(os.environ["SCANNER_ARGV_LOG"], "a") as log:\n'
                '    log.write(json.dumps({"argv": sys.argv, "procCmdline": proc_argv, "secretInEnvironment": '
                'any("SCANNER_TEST_SECRET_" in v for v in os.environ.values())}) + "\\n")\n'
                + 'os.execv(' + repr(executable) + ', [' + repr(executable) + '] + sys.argv[1:])\n'
            )
            wrapper.chmod(0o755)
        return log

    def test_remote_credentials_never_reach_child_arguments_or_scan_output(self):
        self.git('init', self.root)
        remote = ('https://SCANNER_TEST_SECRET_USER:SCANNER_TEST_SECRET_PASSWORD@'
                  'example.com/owner/repo.git?token=SCANNER_TEST_SECRET_QUERY'
                  '#SCANNER_TEST_SECRET_FRAGMENT')
        self.git('-C', self.root, 'config', 'remote.origin.url', remote)
        log = self.record_dependency_arguments()
        process = subprocess.run(['bash', str(SCRIPT), 'scan', '--root', str(self.root)],
                                 env=self.env, capture_output=True, text=True, check=True)
        self.assertNotIn('SCANNER_TEST_SECRET_', process.stdout + process.stderr)
        result = json.loads(process.stdout)
        self.assertEqual(result['projects'][0]['git']['remote'],
                         'https://example.com/owner/repo.git')
        self.assertNotIn('SCANNER_TEST_SECRET_', json.dumps(result))
        records = [json.loads(line) for line in log.read_text().splitlines()]
        self.assertTrue(any(Path(r['argv'][0]).name == 'jq' for r in records))
        self.assertNotIn('SCANNER_TEST_SECRET_', json.dumps(records))
        self.assertFalse(any(r['secretInEnvironment'] for r in records))
        # Do not change the actual Git remote; only the displayed/exported URL.
        actual = self.git('-C', self.root, 'config', '--get', 'remote.origin.url')
        self.assertEqual(actual.stdout.strip(), remote)

    def test_remote_sanitization_preserves_links_and_drops_unsupported_values(self):
        self.git('init', self.root)
        cases = [
            ('https://user:password@example.com/org/repo.git', 'https://example.com/org/repo.git'),
            ('https://token@example.com/org/repo.git?access_token=secret#fragment', 'https://example.com/org/repo.git'),
            ('HTTPS://user:p%40ss@example.com:8443/org/repo.git', 'https://example.com:8443/org/repo.git'),
            ('http://user:pass@localhost:3000/org/repo', 'http://localhost:3000/org/repo'),
            ('https://user@host@evil.example/org/repo', 'https://evil.example/org/repo'),
            ('https://user:pass@[::1]:443/org/repo.git', 'https://[::1]:443/org/repo.git'),
            ('ssh://git:password@example.com/org/repo.git', 'https://example.com/org/repo.git'),
            ('git://user:password@example.com/org/repo.git', 'https://example.com/org/repo.git'),
            ('git@example.com:org/repo.git', 'https://example.com/org/repo.git'),
            ('private-user@example.com:/org/repo.git', 'https://example.com/org/repo.git'),
            ('example.com:org/repo.git', 'https://example.com/org/repo.git'),
            ('git@[::1]:org/repo.git', 'https://[::1]/org/repo.git'),
            ('/tmp/local-repo', ''),
            ('file:///tmp/local-repo', ''),
            ('ext::unrecognized transport', ''),
            ('https://password@/org/repo', ''),
            ('https://user:pass@exa%6dple.com/org/repo', ''),
            ('https://user:pass@example.com/org/repo\nextra', ''),
            ('https://user:pass@example.com/owner\\repo', ''),
        ]
        for remote, expected in cases:
            with self.subTest(remote=remote):
                self.git('-C', self.root, 'config', 'remote.origin.url', remote)
                project = self.scan('--', self.root)['projects'][0]
                self.assertEqual(project['git']['remote'], expected)

    def test_repository_without_remote_has_empty_public_url(self):
        self.git('init', self.root)
        project = self.scan('--', self.root)['projects'][0]
        self.assertEqual(project['git']['remote'], '')

    def test_detects_bun_lock_and_python_pytest_fallback(self):
        node_dir = self.root / 'bun-app'
        node_dir.mkdir()
        (node_dir / 'package.json').write_text('{"scripts":{"dev":"true"}}')
        (node_dir / 'bun.lock').write_text('{}')
        py_dir = self.root / 'py-app'
        py_dir.mkdir()
        (py_dir / 'pyproject.toml').write_text('[project]\nname = "py-app"\n')
        # Ensure uv is not found in a clean PATH without system uv
        self.env['PATH'] = str(self.bin) + ':/usr/bin:/bin'
        if shutil.which('uv', path='/usr/bin:/bin') is None:
            result = self.scan('--', node_dir, py_dir)
            by_path = {p['path']: p for p in result['projects']}
            self.assertIn('bun run dev', [t['name'] for t in by_path[str(node_dir)]['tasks']])
            self.assertEqual([t['name'] for t in by_path[str(py_dir)]['tasks']], ['pytest'])
        else:
            result = self.scan('--', node_dir)
            self.assertIn('bun run dev', [t['name'] for t in result['projects'][0]['tasks']])

    def test_detects_deno_packagemanager_and_venv_pytest(self):
        deno_dir = self.root / 'deno-app'
        deno_dir.mkdir()
        (deno_dir / 'deno.json').write_text('{"tasks":{"dev":"deno run main.ts"}}')

        pnpm_dir = self.root / 'pnpm-app'
        pnpm_dir.mkdir()
        (pnpm_dir / 'package.json').write_text('{"packageManager":"pnpm@9.0.0","scripts":{"build":"true"}}')

        venv_py = self.root / 'venv-py'
        (venv_py / '.venv' / 'bin').mkdir(parents=True)
        (venv_py / 'pyproject.toml').write_text('[project]\nname="v"\n')
        venv_pytest = venv_py / '.venv' / 'bin' / 'pytest'
        venv_pytest.write_text('#!/bin/sh\nexit 0\n')
        venv_pytest.chmod(0o755)

        result = self.scan('--', deno_dir, pnpm_dir, venv_py)
        by_path = {p['path']: p for p in result['projects']}
        self.assertIn('deno', by_path[str(deno_dir)]['types'])
        self.assertIn('deno task dev', [t['name'] for t in by_path[str(deno_dir)]['tasks']])
        self.assertIn('pnpm run build', [t['name'] for t in by_path[str(pnpm_dir)]['tasks']])
        self.assertEqual([t['name'] for t in by_path[str(venv_py)]['tasks']], ['pytest (.venv)'])

    def test_deno_discovery_bounds_large_manifests_and_caps_task_names(self):
        oversized = self.root / 'deno-huge'
        oversized.mkdir()
        padding = 'x' * 70000
        (oversized / 'deno.json').write_text(json.dumps({
            'tasks': {'dev': 'deno run main.ts', 'note': padding}
        }))
        log = self.record_dependency_arguments()
        huge_project = self.scan('--', oversized)['projects'][0]
        self.assertEqual([t['name'] for t in huge_project['tasks']], ['deno test', 'deno check'])
        jq_calls = [json.loads(line) for line in log.read_text().splitlines()
                    if Path(json.loads(line)['argv'][0]).name == 'jq']
        # No jq invocation should directly open the oversized manifest path.
        self.assertFalse(any(str(oversized / 'deno.json') in call['argv'] for call in jq_calls))

        bounded = self.root / 'deno-many'
        bounded.mkdir()
        tasks = {
            '*': 'deno eval "1"',
            'bad\ntask': 'deno eval "2"',
            'k' * 150: 'deno eval "3"',
        }
        for idx in range(25):
            tasks[f't{idx:02d}'] = f'deno eval "{idx}"'
        (bounded / 'deno.json').write_text(json.dumps({'tasks': tasks}))
        bounded_project = self.scan('--', bounded)['projects'][0]
        names = [t['name'] for t in bounded_project['tasks']]
        self.assertEqual(len(names), 8)
        self.assertIn('deno task *', names)
        self.assertTrue(all(len(name) <= 140 for name in names))
        self.assertFalse(any('\n' in name for name in names))
        self.assertFalse(any('k' * 150 in name for name in names))

    def test_node_make_and_just_bound_oversized_manifests_and_long_names(self):
        oversized_node = self.root / 'node-huge'
        oversized_node.mkdir()
        (oversized_node / 'package.json').write_text(json.dumps({
            'scripts': {'dev': 'true', 'blob': 'x' * 70000}
        }))
        oversized_make = self.root / 'make-huge'
        oversized_make.mkdir()
        (oversized_make / 'Makefile').write_text('build:\n\ttrue\n# ' + ('a' * 70000) + '\n')

        long_node = self.root / 'node-long'
        long_node.mkdir()
        (long_node / 'package.json').write_text(json.dumps({
            'scripts': {'s' * 150: 'true', 'test': 'true'}
        }))

        result = self.scan('--', oversized_node, oversized_make, long_node)
        by_path = {p['path']: p for p in result['projects']}
        self.assertEqual([t['name'] for t in by_path[str(oversized_node)]['tasks']], ['Install dependencies'])
        self.assertEqual([t['name'] for t in by_path[str(oversized_make)]['tasks']], ['make (default)'])
        self.assertEqual([t['name'] for t in by_path[str(long_node)]['tasks']], ['Install dependencies', 'npm run test'])

    def test_git_status_streams_branch_ahead_behind_and_dirty(self):
        origin = self.root / 'origin.git'
        self.git('init', '--bare', origin)
        repo = self.root / 'repo'
        self.git('init', repo)
        self.git('-C', repo, 'config', 'user.name', 'Test')
        self.git('-C', repo, 'config', 'user.email', 'test@example.com')
        (repo / 'a.txt').write_text('one\n')
        self.git('-C', repo, 'add', 'a.txt')
        self.git('-C', repo, 'commit', '-m', 'init')
        branch = self.git('-C', repo, 'rev-parse', '--abbrev-ref', 'HEAD').stdout.strip()
        self.git('-C', repo, 'remote', 'add', 'origin', str(origin))
        self.git('-C', repo, 'push', '-u', 'origin', branch)
        (repo / 'b.txt').write_text('two\n')
        self.git('-C', repo, 'add', 'b.txt')
        self.git('-C', repo, 'commit', '-m', 'ahead1')
        for i in range(10):
            (repo / f'dirty-{i}.txt').write_text('untracked\n')
        git_info = self.scan('--', repo)['projects'][0]['git']
        self.assertEqual(git_info['branch'], branch)
        self.assertEqual(git_info['ahead'], 1)
        self.assertEqual(git_info['behind'], 0)
        self.assertTrue(git_info['dirty'])

    def test_detects_editor_aliases_and_user_fallback_bin_dirs(self):
        self.tool('zeditor')
        self.tool('plain')
        fake_home = self.root / 'home'
        toolbox = fake_home / '.local' / 'share' / 'JetBrains' / 'Toolbox' / 'scripts'
        toolbox.mkdir(parents=True)
        toolbox_idea = toolbox / 'idea'
        toolbox_idea.write_text('#!/bin/sh\nexit 0\n')
        toolbox_idea.chmod(0o755)

        self.env['HOME'] = str(fake_home)
        result = self.scan('--editor-command', 'zeditor',
                           '--editor-command', 'plain',
                           '--editor-command', 'idea',
                           '--editor-command', 'nonexistent-editor')
        self.assertIn('zeditor', result['availableCommands'])
        self.assertIn('plain', result['availableCommands'])
        self.assertIn('idea', result['availableCommands'])
        self.assertNotIn('nonexistent-editor', result['availableCommands'])
        self.assertEqual(result['resolvedCommands'].get('idea'), str(toolbox_idea))


if __name__ == '__main__':
    unittest.main()
