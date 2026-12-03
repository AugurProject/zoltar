"""Replay the source-bound SuccessfulQuote endpoints and compare exact axiom sets."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
BASE = '6bfeb5523c27a6834274111d0ce1239052b445a6'
MODEL_HASH = '0a1477df4ed513ea75dd46168e43b988174cedfb2ed8a09649e2a483cef0734f'


def git(*args):
    return subprocess.check_output(['git', *args], cwd=HERE)


def published(path):
    return git('show', f'{BASE}:{path}')


def bind(work, solc):
    binder = 'formal/solidcore/inv48/CurrentFunding'
    (work / 'bind_source.py').write_bytes(published(f'{binder}/bind_source.py'))
    manifest = json.loads(published(f'{binder}/sources.json'))
    manifest['contracts/GenesisReputationToken.sol'] = ''
    for path in manifest:
        data = published(f'solidity/{path}')
        destination = work / 'solidity' / path
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(data)
        # Bind the exact source bytes from the pinned revision.
        manifest[path] = hashlib.sha256(data).hexdigest()
    (work / 'sources.json').write_text(json.dumps(manifest))
    subprocess.run(['python3', 'bind_source.py', 'solidity', solc, 'SourceConstants.lean'],
                   cwd=work, check=True)


def check_axioms(output):
    prefix = 'Inv48.SuccessfulQuote.'
    actual = {}
    pattern = r"^'" + re.escape(prefix) + r"(\w+)' (?:depends on axioms: \[(.*?)\]|does not depend on any axioms)$"
    for match in re.finditer(pattern, output, re.MULTILINE | re.DOTALL):
        theorem, axioms = match.groups()
        if theorem in actual:
            raise SystemExit(f'Duplicate axiom report for {theorem}')
        actual[theorem] = sorted(re.split(r',\s*', axioms)) if axioms else []
    expected = json.loads((HERE / 'axioms.json').read_text())
    if actual != expected:
        raise SystemExit(f'Exact axiom comparison failed: {actual}')


def replay(work, lean, solc, model):
    if not subprocess.check_output([lean, '--version'], text=True).startswith('Lean (version 4.28.0,'):
        raise SystemExit('Expected Lean 4.28.0')
    bind(work, solc)
    content = model.read_bytes()
    if hashlib.sha256(content).hexdigest() != MODEL_HASH:
        raise SystemExit('Unexpected Inv32Generated source digest')
    # The generated model ends in a diagnostic check. Its declarations alone
    # are needed here. Import the model directly to avoid INV-32's fixtures.
    declarations, diagnostic = content.rsplit(b'\n#eval ', 1)
    if not diagnostic.startswith(b'match SolidCore.Solidity.TypeCheck.CheckedInput.contract '):
        raise SystemExit('Unexpected generated model diagnostic')
    (work / 'Inv32Generated.lean').write_bytes(declarations + b'\n')
    dependencies = {
        'Inv32Generated': None,
        'Inv32ExecutionBridge': 'inv32/Inv32ExecutionBridge.lean',
        'Inv32Division': 'inv32/Inv32Division.lean',
        'Inv32Rounding': 'inv32/Inv32Rounding.lean',
        'Inv03Budget': 'inv03/Inv03Budget.lean',
        'Inv39History': 'inv39/Inv39History.lean',
        'Inv39Balances': 'inv39/Inv39Balances.lean',
        'Inv48Minimum': 'inv48/Inv48Minimum.lean',
    }
    for name, path in dependencies.items():
        if path:
            source = published(f'formal/solidcore/{path}')
            if name == 'Inv32ExecutionBridge':
                if not source.startswith(b'import Inv32Source\n'):
                    raise SystemExit('Unexpected INV-32 bridge import')
                source = source.replace(b'import Inv32Source\n', b'import Inv32Generated\n', 1)
            (work / f'{name}.lean').write_bytes(source)
    for name in ('Quote', 'Ledger', 'Funding', 'Audit'):
        (work / f'{name}.lean').write_bytes((HERE / f'{name}.lean').read_bytes())

    env = os.environ.copy()
    env['LEAN_PATH'] = os.pathsep.join(filter(None, (str(work), env.get('LEAN_PATH'))))
    for name in (*dependencies, 'SourceConstants', 'Quote', 'Ledger', 'Funding', 'Audit'):
        warnings = [] if name in dependencies else ['-DwarningAsError=true']
        print(f'Checking {name}', flush=True)
        output = subprocess.run(
            [lean, '-j1', '-s', '131072', '-DElab.async=false', *warnings,
             '-o', f'{name}.olean', f'{name}.lean'],
            cwd=work, env=env, check=False, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        print(output.stdout, end='', flush=True)
        output.check_returncode()
        if name == 'Audit':
            check_axioms(output.stdout)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', default=os.environ.get('LEAN', 'lean'))
    parser.add_argument('--solc', default=os.environ.get('SOLC_035', 'solc'))
    parser.add_argument('--inv32-model', type=Path, required=True,
                        help='Checked TwoWayConstantProductMathHarness Lean model (Inv32Generated)')
    args = parser.parse_args()
    with TemporaryDirectory(prefix='inv48-successful-quote-') as directory:
        replay(Path(directory), args.lean, args.solc, args.inv32_model.resolve())
