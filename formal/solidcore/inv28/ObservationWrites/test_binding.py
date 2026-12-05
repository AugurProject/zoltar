"""Reject an extra accepted-branch write even after updating the source digest."""
from hashlib import sha256
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import replay


class AcceptedBranchTest(unittest.TestCase):
    def test_equal_time_report_keeps_dispatch_authority(self):
        event = b'emit PriceCandidateAccepted(reportId, candidatePrice, lastPrice, priceTimestamp, canonicalUpdated);'
        self.check_mutation(event, event + b'\n\t\t\tif (!canonicalUpdated) accepted = false;',
                            'Accepted branch tail changed')

    def test_initializer_preserves_acceptance(self):
        source = (replay.ROOT / replay.FEED).read_bytes()
        start = source.index(b'bool canonicalOperations =')
        declaration = source[start:source.index(b';', start) + 1]
        replacement = b'bool canonicalOperations = accepted && priceTimestamp == lastSettlementTimestamp && (accepted = false);'
        self.check_mutation(declaration, replacement, 'Accepted prefix changed')

    def check_mutation(self, original, replacement, error):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            here = root / replay.HERE.relative_to(replay.ROOT)
            here.mkdir(parents=True)
            pins = []
            for line in (replay.HERE / 'inputs.sha256').read_text().splitlines():
                digest, path = line.split()
                data = (replay.ROOT / path).read_bytes()
                if path == replay.FEED:
                    self.assertEqual(data.count(original), 1)
                    data = data.replace(original, replacement)
                    digest = sha256(data).hexdigest()
                target = root / path
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(data)
                pins.append(f'{digest}  {path}')
            (here / 'inputs.sha256').write_text('\n'.join(pins) + '\n')
            catalogue = Path('docs/reference/invariants.html')
            (root / catalogue).parent.mkdir(parents=True, exist_ok=True)
            (root / catalogue).write_bytes((replay.ROOT / catalogue).read_bytes())
            with patch.object(replay, 'ROOT', root), patch.object(replay, 'HERE', here):
                compiled = replay.compile_sources(os.environ.get('SOLC', 'solc'), replay.pinned_sources())
                with self.assertRaisesRegex(SystemExit, error):
                    replay.generate(*compiled)


if __name__ == '__main__':
    unittest.main()
