#!/usr/bin/env python3
"""Exercise the public judge-only CLI against independent archive fixtures."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

PROJECT = Path(__file__).resolve().parents[2]
CASE = PROJECT / 'code/cases/blocking/grpc-1424'
SCRIPT = CASE / 'code/xu-observe-leak.sh'
SOURCES = {'buggy': '39c8c3866d926d95e11c03508bf83d00f2963f91',
           'fixed': '4e56696c6c5a8cd7b711a1eb8936463559361da5'}
PROBE_SHA = hashlib.sha256((CASE / 'probe/xu_dialcontext_leak_test.go').read_bytes()).hexdigest()


class ArchiveJudgement(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='xu-archive-test-')
        self.addCleanup(self.tmp.cleanup)
        self.work = Path(self.tmp.name)
        self.archive = self.work / 'archive'
        for side in SOURCES:
            for mode, ns in [('cancel', [1, 10]), ('noblock', [1, 10]), ('deadline', [1])]:
                for n in ns:
                    for run in range(1, 4):
                        d = self.archive / side / mode / ('N%d' % n) / ('round%d' % run)
                        d.mkdir(parents=True)
                        target = n if side == 'buggy' and mode != 'noblock' else 0
                        metrics = dict(version=side, context_mode=mode, n=n, round=run,
                                       returned_calls=n, context_errors=n, target_stacks_before=0,
                                       target_stacks_after=target, observation_window_ms=200,
                                       lbwatcher_stacks_after=0, goroutines_before=2,
                                       goroutines_after=2 + target,
                                       per_call=[{'target_stacks_after': target}] * n)
                        env = dict(version=side, source_sha=SOURCES[side], probe_sha256=PROBE_SHA,
                                   exit_code=0, verdict='OK', raw_log='/old-machine/stdout.log')
                        self.write(d / 'metrics.json', metrics)
                        self.write(d / 'env.json', env)
                        for name in ['stdout.log', 'dump_before.dump.txt', 'dump_after.dump.txt']:
                            (d / name).write_text('fixture\n', encoding='utf-8')
        self.record = self.archive / 'fixed/cancel/N1/round1'

    @staticmethod
    def write(path, value):
        path.write_text(json.dumps(value), encoding='utf-8')

    def judge(self, expected, archive=None):
        env = dict(os.environ, XU_OBS_JUDGE_ONLY='1', XU_OBS_LOG=str(archive or self.archive),
                   XU_OBS_RES=str(self.work / 'results'))
        result = subprocess.run(['bash', str(SCRIPT)], env=env, text=True,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30)
        self.assertEqual(result.returncode, expected, result.stdout)
        return result.stdout

    def test_valid_relocated_archive(self):
        self.assertIn('RESULT: OBSERVED', self.judge(0))
        summary = (self.work / 'results/summary.csv').read_text()
        self.assertNotIn('/old-machine/', summary)

    def test_real_committed_archive_still_passes(self):
        self.assertIn('RESULT: OBSERVED', self.judge(0, CASE / 'logs/xu/leak-observation'))

    def test_failed_or_unattributed_process_is_rejected(self):
        path = self.record / 'env.json'
        original = json.loads(path.read_text())
        changes = [{'exit_code': 1}, {'verdict': 'TEST_FAIL(rc=1)'},
                   {'exit_code': '0'}, {'source_sha': 'incorrect'},
                   {'probe_sha256': 'incorrect'}, {'version': 'buggy'}]
        for change in changes:
            with self.subTest(change=change):
                changed = dict(original, **change)
                self.write(path, changed)
                self.judge(4)
        self.write(path, original)

    def test_required_files_cannot_be_missing(self):
        for filename in ['env.json', 'stdout.log', 'dump_before.dump.txt', 'dump_after.dump.txt', 'metrics.json']:
            with self.subTest(filename=filename):
                path = self.record / filename
                content = path.read_bytes()
                path.unlink()
                self.judge(4)
                path.write_bytes(content)

    def test_malformed_or_invalid_metrics_are_rejected(self):
        path = self.record / 'metrics.json'
        original = json.loads(path.read_text())
        for value in ['broken JSON', dict(original, target_stacks_after=None), dict(original, per_call='wrong')]:
            with self.subTest(value=str(value)[:50]):
                if isinstance(value, str):
                    path.write_text(value)
                else:
                    self.write(path, value)
                self.judge(4)

    def test_missing_and_empty_matrix_are_rejected(self):
        self.judge(4, self.work / 'empty-archive')
        path = self.record / 'metrics.json'
        metrics = json.loads(path.read_text())
        self.write(path, dict(metrics, round=2))
        self.judge(4)

    def test_control_and_buggy_outcomes_keep_distinct_exit_codes(self):
        path = self.record / 'metrics.json'
        original = json.loads(path.read_text())
        self.write(path, dict(original, target_stacks_after=1))
        self.judge(3)
        self.write(path, original)
        path = self.archive / 'buggy/cancel/N1/round1/metrics.json'
        original = json.loads(path.read_text())
        self.write(path, dict(original, target_stacks_after=0))
        self.judge(2)
        self.write(path, dict(original, returned_calls=0))
        self.judge(4)


if __name__ == '__main__':
    unittest.main()
