"""Mutation tests for the SuccessfulQuote per-certificate axiom audit (no Lean)."""

import json
from pathlib import Path
import runpy
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
NATIVE = ['Inv32Newton.initial._native.bv_decide.ax_1', 'Inv32Newton.lowbitOfOdd._native.bv_decide.ax_1']


def outputs(mutation=None):
    old = json.loads((HERE / 'axioms.json').read_text())
    reports, natives = [], []
    for theorem, axioms in old.items():
        standard = [a for a in axioms if a not in ('Lean.ofReduceBool', 'Lean.trustCompiler')]
        native = NATIVE if 'Lean.ofReduceBool' in axioms else []
        if mutation == 'sorry' and theorem == 'liquidationFits':
            standard = [*standard, 'sorryAx']
        if mutation == 'unaudited' and native:
            native = [*native, 'Other.decl._native.bv_decide.ax_1']
        reports.append(f"'Inv48.SuccessfulQuote.{theorem}' depends on axioms: [{', '.join(sorted(standard + native))}]")
        for axiom in native:
            if axiom.startswith('Other.'):
                continue
            row = dict(module='Inv32ExecutionBridge', closed='true', uses='true', type='1234')
            row.update({'module': {'module': 'Inv32Generated'}, 'open': {'closed': 'false'},
                        'unused': {'uses': 'false'}, 'goal': {'type': '999'}}.get(mutation, {}))
            natives.append(f"x: info: NATIVE theorem=Inv48.SuccessfulQuote.{theorem} axiom={axiom} "
                           f"owner={axiom.split('._native')[0]} module={row['module']} kind=bv_decide "
                           f"closed={row['closed']} ownerUses={row['uses']} type={row['type']}")
    return '\n'.join(reports), '\n'.join(natives)


class NativeAuditTests(unittest.TestCase):
    def setUp(self):
        self.replay = runpy.run_path(str(HERE / 'replay.py'))
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.reviewed = Path(tmp.name) / 'axioms-4.36.json'
        report, natives = outputs()
        with self.assertRaises(SystemExit):
            self.replay['check_axioms'](report, self.replay['native_report'](natives), self.reviewed)
        self.check = self.replay['check_axioms']
        patcher = patch.dict(self.check.__globals__, REVIEWED_436=self.reviewed)
        patcher.start()
        self.addCleanup(patcher.stop)

    def run_check(self, mutation=None):
        report, natives = outputs(mutation)
        self.check(report, self.replay['native_report'](natives))

    def test_reviewed_report_passes(self):
        self.run_check()

    def test_mutations_fail_closed(self):
        for mutation in ('sorry', 'unaudited', 'module', 'open', 'unused', 'goal'):
            with self.subTest(mutation=mutation), self.assertRaises(SystemExit):
                self.run_check(mutation)

    def test_native_must_match_428_evaluation(self):
        report, natives = outputs()
        report = report.replace("'Inv48.SuccessfulQuote.created_distinct' depends on axioms: [propext]",
                                f"'Inv48.SuccessfulQuote.created_distinct' depends on axioms: [{NATIVE[0]}, propext]")
        with self.assertRaises(SystemExit):
            self.check(report, self.replay['native_report'](natives))

    def test_missing_reviewed_report_fails(self):
        self.reviewed.unlink()
        with self.assertRaises(SystemExit):
            self.run_check()


if __name__ == '__main__':
    unittest.main()
