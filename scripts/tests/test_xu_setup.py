#!/usr/bin/env python3
"""Check personal setup isolation and rejection of invalid toolchains/downloads."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

PROJECT = Path(__file__).resolve().parents[2]
ENTRY = PROJECT / 'scripts/00_provision_linux.sh'


class PersonalSetup(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='xu-setup-test-')
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.tools = self.root / 'tools'

    def setup(self, *args, expected=0, **overrides):
        env = dict(os.environ, XU_TOOLS_DIR=str(self.tools), **overrides)
        result = subprocess.run(['bash', str(ENTRY), '--personal', *args], env=env,
                                text=True, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, timeout=30)
        self.assertEqual(result.returncode, expected, result.stdout)
        return result.stdout

    def test_help_does_not_install_or_enter_system_mode(self):
        text = self.setup('--help')
        self.assertIn('Go 1.6.4', text)
        self.assertIn('Go 1.22.9', text)
        self.assertIn('gRPC #1424', text)
        self.assertFalse(self.tools.exists())

    def test_unknown_option_does_not_install(self):
        self.setup('--with-repos', expected=2)
        self.assertFalse(self.tools.exists())

    def test_existing_wrong_version_is_preserved_and_rejected(self):
        exe = self.tools / 'go1.6.4/bin/go'
        exe.parent.mkdir(parents=True)
        original = '#!/usr/bin/env bash\necho "go version go1.0 linux/amd64"\n'
        exe.write_text(original)
        exe.chmod(0o755)
        self.assertIn('Expected Go 1.6.4', self.setup(expected=4))
        self.assertEqual(exe.read_text(), original)
        self.assertFalse((self.tools / 'go1.22.9').exists())

    def test_bad_download_hash_is_rejected_before_installation(self):
        mirror = self.root / 'mirror'
        mirror.mkdir()
        (mirror / 'go1.6.4.linux-amd64.tar.gz').write_bytes(b'invalid toolchain archive')
        self.setup(expected=4, XU_GO_DOWNLOAD_BASE=mirror.as_uri())
        self.assertFalse((self.tools / 'go1.6.4').exists())
        self.assertEqual(list(self.tools.iterdir()), [])


if __name__ == '__main__':
    unittest.main()
