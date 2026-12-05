"""Require one kernel report per exported theorem in the focused audit."""
from pathlib import Path
import re
import sys

prefix = 'Inv49.CanonicalFunding.'
expected = {
    'ceiling_append', 'mature_project', 'publish_project', 'final_project', 'successful',
    'Examples.finiteFunding', 'Examples.maximumAllowance', 'Examples.noPull',
}
for line in Path(sys.argv[1]).read_text().splitlines():
    match = re.fullmatch(
        r"'([^']+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line
    )
    if not match:
        raise SystemExit(f'Unexpected axiom output: {line}')
    name, axioms = match.groups()
    short = name.removeprefix(prefix)
    allowed = {'propext', 'Quot.sound', 'Classical.choice'} if short == 'successful' else {
        'propext', 'Quot.sound'
    }
    if short.startswith('Examples.'):
        allowed = {'propext', 'Quot.sound', 'Classical.choice'}
    if not name.startswith(prefix) or short not in expected or (
        axioms and set(axioms.split(', ')) - allowed
    ):
        raise SystemExit(f'Unexpected axiom report: {line}')
    expected.remove(short)
if expected:
    raise SystemExit(f'Missing axiom reports: {sorted(expected)}')
