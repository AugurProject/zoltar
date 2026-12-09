"""Check the reviewed INV-58 source snapshot and its Lean projection."""

import argparse
import hashlib
from pathlib import Path
import re
import subprocess

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'


def check_sources() -> None:
    for entry in (HERE / 'sources.sha256').read_text().splitlines():
        expected, relative = entry.split('  ', 1)
        actual = hashlib.sha256((ROOT / relative).read_bytes()).hexdigest()
        if actual != expected:
            raise SystemExit(f'Source drift from {BASELINE}: {relative}')
    print(f'INV-58 catalogue and source digests match {BASELINE}', flush=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', default='lean', help='Lean 4.36.0 executable')
    args = parser.parse_args()
    check_sources()

    version = subprocess.check_output([args.lean, '--version'], text=True)
    if not version.startswith('Lean (version 4.36.0,'):
        raise SystemExit(f'Expected Lean 4.36.0. Found {version.strip()}')

    output = subprocess.run(
        [args.lean, '-DwarningAsError=true', str(HERE / 'Inv58.lean')],
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    )
    print(output.stdout, end='')
    output.check_returncode()
    expected = {
        'Inv58.single_success',
        'Inv58.single_transfer',
        'Inv58.anyone_delivers_to_sponsor',
        'Inv58.unauthorized_redirect',
        'Inv58.both_transfer',
        'Inv58.single_preserves_other',
        'Inv58.failed_first_leg',
        'Inv58.failed_second_leg',
        'Inv58.blocked_oracle_send',
        'Inv58.blocked_escrow_send',
        'Inv58.failed_single_restores',
        'Inv58.independent_after_failed_batch',
        'Inv58.max_withdrawal',
    }
    reports = re.findall(
        r"^'([^']+)' (?:does not depend on any axioms|depends on axioms: \[(.*?)\])$",
        output.stdout, re.MULTILINE,
    )
    if {name for name, _ in reports} != expected or len(reports) != len(expected):
        raise SystemExit('Incomplete or unexpected theorem axiom reports')
    for name, deps in reports:
        if deps and set(deps.split(', ')) - {'propext', 'Quot.sound'}:
            raise SystemExit(f'Unexpected axioms for {name}: {deps}')



if __name__ == '__main__':
    main()
