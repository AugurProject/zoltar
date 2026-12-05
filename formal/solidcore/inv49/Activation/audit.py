"""Check the exact kernel dependency report for each exported proof."""
from pathlib import Path
import sys

actual = Path(sys.argv[1]).read_text().splitlines()
expected = Path(__file__).with_name('axioms.txt').read_text().splitlines()
if actual != expected:
    raise SystemExit('Activation axiom report differs from the checked report')
