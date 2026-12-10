import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / 'scripts' / 'dev-link.sh'
PLUGIN_ID = 'io.github.anky209e.project-manager'


class DevLinkTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.tmp = Path(self.temp.name)
        self.plugins_dir = self.tmp / 'plugins'
        self.bin = self.tmp / 'bin'
        self.bin.mkdir()
        self.log = self.tmp / 'calls.log'

        for name, body in {
            'omarchy': 'echo "omarchy $*" >> "$DEV_LINK_LOG"',
            'omarchy-shell': 'echo "omarchy-shell $*" >> "$DEV_LINK_LOG"',
        }.items():
            tool = self.bin / name
            tool.write_text('#!/bin/bash\n' + body + '\n')
            tool.chmod(0o755)

        self.env = dict(
            os.environ,
            HOME=str(self.tmp / 'home'),
            PATH=str(self.bin) + ':' + os.environ['PATH'],
            OMARCHY_PLUGINS_DIR=str(self.plugins_dir),
            DEV_LINK_LOG=str(self.log),
        )

    def run_cmd(self, *args, check=True):
        return subprocess.run(
            ['bash', str(SCRIPT), *args],
            env=self.env,
            text=True,
            capture_output=True,
            check=check,
        )

    def test_link_reload_and_unlink_fresh(self):
        target = self.plugins_dir / PLUGIN_ID
        self.run_cmd('link')
        self.assertTrue(target.is_symlink())
        self.assertEqual(target.resolve(), ROOT.resolve())

        self.run_cmd('reload')
        self.run_cmd('toggle')

        status = self.run_cmd('status').stdout
        self.assertIn('symlink ->', status)

        self.run_cmd('unlink')
        self.assertFalse(target.exists() or target.is_symlink())

        calls = self.log.read_text().splitlines()
        self.assertIn(f'omarchy plugin validate {ROOT}', calls)
        self.assertIn('omarchy-shell shell reloadPlugins', calls)
        self.assertIn(f'omarchy plugin enable {PLUGIN_ID}', calls)
        self.assertIn(f'omarchy-shell shell toggle {PLUGIN_ID}', calls)
        self.assertIn(f'omarchy plugin disable {PLUGIN_ID}', calls)

    def test_link_backs_up_and_restores_existing_install(self):
        target = self.plugins_dir / PLUGIN_ID
        backup = self.plugins_dir / f'.{PLUGIN_ID}.dev-backup'
        target.mkdir(parents=True)
        marker = target / 'installed.txt'
        marker.write_text('original')

        self.run_cmd('link')
        self.assertTrue(target.is_symlink())
        self.assertTrue(backup.is_dir())
        self.assertEqual((backup / 'installed.txt').read_text(), 'original')

        self.run_cmd('unlink')
        self.assertFalse(target.is_symlink())
        self.assertTrue(target.is_dir())
        self.assertFalse(backup.exists())
        self.assertEqual(marker.read_text(), 'original')

    def test_unlink_refuses_non_symlink_directory(self):
        target = self.plugins_dir / PLUGIN_ID
        target.mkdir(parents=True)
        res = self.run_cmd('unlink', check=False)
        self.assertNotEqual(res.returncode, 0)
        self.assertTrue(target.is_dir())


if __name__ == '__main__':
    unittest.main()
