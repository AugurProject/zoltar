"""Compile the published projections and replay the INV-20 child-history proofs."""
import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import runpy
import shutil
import tempfile

HERE = Path(__file__).resolve().parent
CORE = HERE.parents[1]
ROOT = HERE.parents[3]


def check_inputs():
    for line in (HERE / 'inputs.sha256').read_text().splitlines():
        digest, name = line.split()
        if sha256((ROOT / name).read_bytes()).hexdigest() != digest:
            raise SystemExit(f'62fe9e7f1b input drift: {name}')


def bind_capital(sources, compiled, require):
    anchors = {
        'SecurityPool': {
            'prepareForkChild': ['capitalLedger[child]', '_createCapital(child).beginForkImport();'],
        },
        'SecurityPoolCapitalLifecycleDelegate': {
            'acceptPrice': ['if (!importing &&', 'if (!importing) commitmentIndex.observeHealthy'],
        },
        'SecurityPoolCommitmentIndex': {
            'operational': ['require(!importsOpen,'],
            'importPosition': ['batch == 0 || batch == currentBatch || batch == nextBatch'],
            'creditProportionalFees': ['if (eligible != 0)', 'require(!importsOpen,', '_creditFees('],
        },
        'SecurityPoolCommitmentTree': {
            '_rotateLeft': ['nodes[id].right = middle;', 'nodes[replacement].left = id;',
                            '_refresh(id);', '_refresh(replacement);'],
            '_rotateRight': ['nodes[id].left = middle;', 'nodes[replacement].right = id;',
                             '_refresh(id);', '_refresh(replacement);'],
        },
        'SecurityPoolCapitalRepairAuctionDelegate': {
            'install': ['require(importing &&', 'commitmentIndex.importPosition('],
            'materializeBid': ['require(!importing,', 'commitmentIndex.moveRepairAuctionShare('],
        },
    }
    for owner, functions in anchors.items():
        path = f'contracts/statoblast/{owner}.sol'
        contract, = (node for node in compiled[path]['ast']['nodes']
                     if node['nodeType'] == 'ContractDefinition' and node['name'] == owner)
        for name, fragments in functions.items():
            member, = (node for node in contract['nodes'] if node.get('name') == name
                       and node['nodeType'] in ('FunctionDefinition', 'ModifierDefinition'))
            start, length, _ = map(int, member['src'].split(':'))
            body = sources[path]['content'].encode()[start:start + length].decode()
            body = ' '.join(re.sub(r'/\*.*?\*/|//[^\n]*', '', body, flags=re.S).split())
            for fragment in fragments:
                _, found, body = body.partition(fragment)
                require(found, f'Missing typed source anchor {owner}.{name}: {fragment}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', default='lean')
    parser.add_argument('--solc', default='solc-0.8.35')
    args = parser.parse_args()
    lean, solc = (Path(shutil.which(x) or x).resolve() for x in (args.lean, args.solc))
    check_inputs()
    close = runpy.run_path(str(HERE.parent / 'ClosingRead/replay.py'))
    recovery = runpy.run_path(str(CORE / 'inv29/RecoveryTrace/replay.py'))
    obs = recovery['dependencies']()
    require = obs.require
    require('version 4.36.0,' in obs.run([lean, '--version']), 'Expected Lean 4.36.0')
    require('Version: 0.8.35+commit.47b9dedd.' in obs.run([solc, '--version']), 'Expected solc 0.8.35')
    ast, sources = obs.compile_sources(solc, obs.pinned_sources())
    bound = obs.generate(ast, sources)
    recovery['bind'](obs, ast, sources)
    slack = re.search(r'i\.settlementTime \+ \((if i\.chainId = \d+ then \d+ else \d+)\)', bound)
    require(slack, 'Missing generated validity window')
    close_sources = close['checked_inputs']()
    published = runpy.run_path(str(HERE.parent / 'bind_source.py'))
    request = {'language': 'Solidity', 'sources': close_sources,
               'settings': {'outputSelection': {'*': {'': ['ast']}}}}
    result = json.loads(obs.run([solc, '--standard-json'], input=json.dumps(request)))
    require('sources' in result and not any(x['severity'] == 'error' for x in result.get('errors', [])),
            'INV-20 source compilation failed')
    published['bind'](close_sources, result['sources'])
    close['bind_extra'](close_sources, result['sources'])
    bind_capital(close_sources, result['sources'], require)
    inv20, constants = close['definitions'](close_sources, published)
    modules = {
        'Inv28': CORE / 'inv28/Inv28.lean',
        'Model': CORE / 'inv28/ObservationWrites/Model.lean',
        'BoundSource': bound,
        'Proof': CORE / 'inv28/ObservationWrites/Proof.lean',
        'Inv29': CORE / 'inv29/Inv29.lean',
        'RecoverySource': f"""import Proof

namespace Inv29.RecoveryTrace
def sourceSlack (chainId : Nat) : Nat := {slack[1].replace('i.chainId', 'chainId')}
theorem sourceWindow (i : Inv28.ObservationWrites.Input) :
    Inv28.ObservationWrites.window i = i.settlementTime + sourceSlack i.chainId := rfl
end Inv29.RecoveryTrace
""",
        'RecoveryTrace': CORE / 'inv29/RecoveryTrace/RecoveryTrace.lean',
        'Inv20Source': inv20,
        'CloseConstants': constants,
        'Inv20': HERE.parent / 'Inv20.lean',
        'ClosingRead': HERE.parent / 'ClosingRead/Proof.lean',
        'Capital': HERE / 'Capital.lean',
        'Reports': HERE / 'Reports.lean',
        'Composition': HERE / 'Composition.lean',
        'Examples': HERE / 'Examples.lean',
    }
    with tempfile.TemporaryDirectory(prefix='inv20-child-') as tmp:
        work = Path(tmp)
        env = dict(os.environ, LEAN_PATH=str(work))
        for name, source in modules.items():
            content = source.read_text() if isinstance(source, Path) else source
            theorems = []
            if name in ('Capital', 'Reports', 'Composition'):
                theorems = re.findall(r'^(?:private )?theorem (\w+)', content, re.M)
                content += '\n' + '\n'.join(f'#print axioms ChildHistory.{t}' for t in theorems)
            (work / f'{name}.lean').write_text(content)
            output = obs.run([lean, '-DwarningAsError=true', '-o', f'{name}.olean', f'{name}.lean'],
                             cwd=work, env=env)
            if theorems:
                audits = re.findall(
                    r"^'ChildHistory\.(\w+)' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)$",
                    output, re.M)
                require(sorted(t for t, _ in audits) == sorted(theorems), f'Missing axiom audit in {name}')
                for theorem, axioms in audits:
                    require(set(axioms.split(', ')) - {''} <= {'propext', 'Classical.choice', 'Quot.sound'},
                            f'Unexpected axioms for {theorem}: {axioms}')
                print(output, end='')
    print('PASS: INV-20 child history')


if __name__ == '__main__':
    main()
