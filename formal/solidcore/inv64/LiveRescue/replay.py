"""Rebind the live rescue inequalities to the Solidity compiler AST and replay Lean."""
import argparse
from contextlib import redirect_stdout
import importlib.util
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
INV64 = HERE.parent
REPO = INV64.parents[2]
FORMAL_PR3 = REPO / 'formal/solidcore/inv-pr3'
BASE = '007d38df2d340043442fd757e9dc2a3a08d80bff'
FUNDING_BASE = '792b1ad096488db56925320e150e054d7571751e'


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def guards(compiled):
    def statements(contract, function):
        key = f'contracts/statoblast/{contract}.sol'
        definition, = (n for n in compiled[key]['ast']['nodes']
                       if n.get('name') == contract and n['nodeType'] == 'ContractDefinition')
        body, = (n['body'] for n in definition['nodes']
                 if n.get('name') == function and n['nodeType'] == 'FunctionDefinition')
        return body['statements']

    names = {
        'amount': 'amount', 'securityMultiplierBps': 'multiplier',
        'conservativePrice': 'price', 'maximumHealthyPriceOf': 'maxHealthy',
        'liquidationPrice': 'price', 'priceValidUntil': 'expiry',
    }
    members = {('position', 'rep'): 'p.rep', ('position', 'commitment'): 'p.commitment',
               ('position', 'maxHealthyPrice'): 'p.maxPrice', ('block', 'timestamp'): 'now'}

    def expr(node):
        kind = node['nodeType']
        if kind == 'Identifier':
            return names[node['name']]
        if kind == 'MemberAccess':
            return members[node['expression']['name'], node['memberName']]
        if kind == 'FunctionCall':
            args = [expr(a) for a in node['arguments']]
            return '(' + ' '.join([expr(node['expression']), *args]) + ')'
        if kind == 'BinaryOperation':
            op = {'<': '<', '>=': '≥', '+': '+'}[node['operator']]
            return f"({expr(node['leftExpression'])} {op} {expr(node['rightExpression'])})"
        raise ValueError(f'Unsupported rescue expression {kind}')

    branch = statements('SecurityPoolCapitalLedger', '_deposit')[6]['falseBody']['statements'][1]
    require = branch['trueBody']['statements'][1]['expression']
    valid, = statements('SecurityPoolCapitalState', 'isPriceValid')
    return f"""import Inv64
namespace Inv64.LiveRescue
abbrev distressed (p : Position) (price : Nat) := {expr(branch['condition'])}
abbrev fresh (now expiry : Nat) := {expr(valid['expression'])}
abbrev backed (p : Position) (amount multiplier price : Nat) := {expr(require['arguments'][0])}
end Inv64.LiveRescue
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', required=True)
    parser.add_argument('--lean', required=True)
    parser.add_argument('--records', type=Path, help='directory of cached Blockscout verification records')
    args = parser.parse_args()
    version = subprocess.check_output([args.lean, '--version'], text=True)
    if not version.startswith('Lean (version 4.36.0,'):
        raise SystemExit('Expected Lean 4.36.0')
    source = load('source', INV64 / 'bind-source.py')
    dispatch = load('dispatch', INV64 / 'CanonicalRescue/bind.py')
    price = load('price', INV64 / 'ObservedPrice/replay.py')
    source.BASELINE = BASE
    sources, compiled = source.compile_sources(REPO, args.solc)
    dispatch.check_dispatch(sources, compiled)
    price.bind_price_writes(sources, compiled)
    arithmetic = io.StringIO()
    with redirect_stdout(arithmetic):
        source.bind(sources, compiled)
    modules = {
        'Inv64Source': arithmetic.getvalue(),
        'Inv64': (INV64 / 'Inv64.lean').read_text(),
        'CanonicalRescue': (INV64 / 'CanonicalRescue/CanonicalRescue.lean').read_text(),
        'ObservedPrice': (INV64 / 'ObservedPrice/ObservedPrice.lean').read_text(),
        'Guard': guards(compiled),
        'LiveRescue': (HERE / 'LiveRescue.lean').read_text(),
    }
    with tempfile.TemporaryDirectory(prefix='inv64-live-rescue-') as tmp:
        # The published external-transfer library pins an older whole Solidity tree.
        # Build it from that revision and bind the actual rescue/REP modules above.
        old = Path(tmp) / 'published'
        old.mkdir()
        paths = ('solidity/contracts', 'docs/reference/invariants.html',
                 'docs/mainnet-deployment-addresses.json', 'docs/mainnet-no-deployment-addresses.json',
                 'formal/solidcore/inv39', 'formal/solidcore/inv49', 'formal/solidcore/inv64')
        archive = subprocess.check_output(['git', 'archive', FUNDING_BASE, '--', *paths], cwd=REPO)
        subprocess.run(['tar', '-x', '-C', str(old)], input=archive, check=True)
        # Archived proofs compile with their reviewed PR3 migration where the archived bytes
        # are the registered pre-migration snapshot; other archived bytes stay historical.
        shutil.copytree(FORMAL_PR3, old / 'formal/solidcore/inv-pr3',
                        ignore=shutil.ignore_patterns('__pycache__', 'test_*', 'register.py', 'README.md'))
        PR3.overlay(old, REPO)
        gitdir = subprocess.check_output(['git', 'rev-parse', '--absolute-git-dir'], cwd=REPO, text=True).strip()
        env = dict(os.environ, GIT_DIR=gitdir, GIT_WORK_TREE=str(old), LEAN=args.lean, SOLC_035=args.solc)
        genesis = old / 'formal/solidcore/inv49/GenesisFunding'
        identity = load('identity', INV64 / 'check-genesis-rep.py')
        factories = {'yes': '0x6E551CdfD7911F2391402117e935F8a22AEB06B7',
                     'no': '0xfA8F85Fe7015A3263feb6B5E3a3bFC18ce1d0217'}
        for profile, manifest, zoltar, _, token, _ in identity.PROFILES:
            path = REPO / 'docs' / (manifest + '-deployment-addresses.json')
            identity.check_configuration(json.loads(path.read_bytes()), path, profile, zoltar,
                                         factories[profile], token)
        evidence = [sys.executable, '-IB', str(genesis / 'check-external.py')]
        if args.records:
            evidence.extend(['--records', str(args.records)])
        subprocess.run(evidence, check=True, env=env)
        subprocess.run(['bash', str(genesis / 'build.sh'), tmp], check=True,
                       env=env)
        for name, body in modules.items():
            path = Path(tmp) / f'{name}.lean'
            if name in ('Inv64Source', 'Inv64', 'CanonicalRescue'):
                # ExternalRep imported these modules. Compare definitions before
                # reusing their compiled objects. The generated header names a revision.
                inherited = path.read_text()
                if name == 'Inv64Source':
                    inherited = inherited.split('\n', 1)[1]
                    body = body.split('\n', 1)[1]
                if inherited != body:
                    raise SystemExit(f'Current {name} differs from the external REP dependency')
                continue
            path.write_text(body)
            result = subprocess.run([args.lean, '-DwarningAsError=true', '-o', f'{name}.olean',
                                     f'{name}.lean'], cwd=tmp, env=dict(os.environ, LEAN_PATH=tmp),
                                    text=True, stdout=subprocess.PIPE)
            print(result.stdout, end='')
            result.check_returncode()
        expected = ["'Inv64.LiveRescue." + root + "' depends on axioms: [" + axioms + "]"
                    for root, axioms in [('threshold', 'propext, Classical.choice, Quot.sound'),
                                         ('catalogue', 'propext, Classical.choice, Quot.sound'),
                                         ('pull_frame', 'propext, Quot.sound'),
                                         ('rejected', 'propext, Classical.choice, Quot.sound'),
                                         ('native_balance_frame', 'propext'),
                                         ('successful', 'propext, Quot.sound')]]
        if result.stdout.splitlines() != expected:
            raise SystemExit('Unexpected theorem axiom report')
    print(f'PASS: current source rescue guards, price history and REP frame at {BASE}')


if __name__ == '__main__':
    main()
