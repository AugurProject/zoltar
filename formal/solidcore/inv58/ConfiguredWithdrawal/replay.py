"""Rebuild the direct REPv2 withdrawal proof using verified token and logger records."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import runpy
import subprocess
from tempfile import TemporaryDirectory
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
FORMAL = HERE.parents[1]
ROOT = FORMAL.parents[1]
BASE = '7f150772e8'


# Run the manifest checker exactly as published at BASE, against the deployment
# manifests it verified there. Later revisions retarget it to newer factories.
ARCHIVED_CHECK = ('formal/solidcore/inv49/GenesisFunding/check-external.py', 'formal/solidcore/inv64/check-genesis-rep.py',
                  'docs/mainnet-deployment-addresses.json', 'docs/mainnet-no-deployment-addresses.json')


def verify_records(directory):
    with TemporaryDirectory(prefix='inv58-configured-check-') as tmp:
        archive = subprocess.check_output(['git', 'archive', BASE, '--', *ARCHIVED_CHECK], cwd=ROOT)
        subprocess.run(['tar', '-xf', '-', '-C', tmp], input=archive, check=True)
        subprocess.run(['python3', '-IB', Path(tmp) / ARCHIVED_CHECK[0], '--records', directory], check=True)
    identity = runpy.run_path(str(FORMAL / 'inv64/check-genesis-rep.py'))
    for _, _, _, _, token, _ in identity['PROFILES']:
        source = json.loads((directory / (token + '.source')).read_bytes())['source_code']
        if hashlib.sha256(source.encode()).hexdigest() != identity['PINS']['ReputationToken'][0]:
            raise SystemExit('Unexpected REPv2 source digest')
        normalized = ' '.join(source.split())
        for clause in (
            'function transfer(address _recipient, uint256 _amount) public returns (bool) { '
            '_transfer(msg.sender, _recipient, _amount); return true; }',
            'balances[_sender] = balances[_sender].sub(_amount); '
            'balances[_recipient] = balances[_recipient].add(_amount); '
            'emit Transfer(_sender, _recipient, _amount); onTokenTransfer(_sender, _recipient, _amount);',
        ):
            if clause not in normalized:
                raise SystemExit('Unexpected configured direct transfer')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--records', type=Path, required=True)
    parser.add_argument('--lean', required=True)
    parser.add_argument('--solc', required=True)
    args = parser.parse_args()
    inputs = [FORMAL / 'inv58/Inv58.lean', HERE.parent / 'Withdrawal/Accounting.lean',
              HERE.parent / 'Withdrawal/replay.py', FORMAL / 'inv64/check-genesis-rep.py']
    PR3.require_clean(ROOT, BASE, inputs)
    verify_records(args.records.resolve())
    if not subprocess.check_output([args.lean, '--version'], text=True).startswith('Lean (version 4.36.0,'):
        raise SystemExit('Expected Lean 4.36.0')
    if '0.8.35+commit.47b9dedd' not in subprocess.check_output([args.solc, '--version'], text=True):
        raise SystemExit('Expected native solc 0.8.35')
    escrow = runpy.run_path(str(inputs[2]))
    escrow['bind_source'](*escrow['compile_sources'](args.solc))
    with TemporaryDirectory() as directory:
        work = Path(directory)
        env = dict(os.environ, LEAN_PATH=str(work))
        for source in [*inputs[:2], HERE / 'Direct.lean']:
            (work / source.name).write_bytes(source.read_bytes())
            result = subprocess.run([args.lean, '-DwarningAsError=true', '-o',
                                     source.stem + '.olean', source.name],
                                    cwd=work, env=env, text=True, stdout=subprocess.PIPE)
            if result.returncode:
                raise SystemExit(result.stdout)
        output = result.stdout
        if output != (HERE / 'axioms.txt').read_text():
            raise SystemExit('Unexpected direct withdrawal axiom reports:\n' + output)
        print(output, end='')


if __name__ == '__main__':
    main()
