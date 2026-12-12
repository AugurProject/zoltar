"""Bind the 6cbd126b8c source projection and replay only Eligibility's proof imports."""

from hashlib import sha256
import os
from pathlib import Path
import re
import runpy
import subprocess
import tempfile
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
PIN = '6cbd126b8ccd468735593434ee3197c4737656c9'
CORE = HERE.parents[1]
INV54 = HERE.parent
INV18 = CORE / 'inv18'
# Exact old and new digests of the documentation-only INV-51 source revision.
REVIEWED = 'formal/solidcore/inv51/reviewed_sources.py'
REVIEWED_SHA256 = 'b9a0606f2de3b3ea9c06b0f8f8206930f60c272d00c733170013a82ed892a168'


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def pinned(path):
    relative = path.relative_to(ROOT).as_posix()
    expected = subprocess.check_output(['git', 'show', f'{PIN}:{relative}'], cwd=ROOT)
    actual = path.read_bytes()
    require(PR3.matches(relative, expected, actual), f'{relative} differs from {PIN}')
    return actual.decode()


def pinned_lean(path):
    relative = path.relative_to(ROOT).as_posix()
    expected = subprocess.check_output(['git', 'show', f'{PIN}:{relative}'], cwd=ROOT)
    actual = path.read_bytes()
    reviewed = (ROOT / REVIEWED).read_bytes()
    require(sha256(reviewed).hexdigest() == REVIEWED_SHA256, f'{REVIEWED} differs from its pinned digest')
    audited = {}
    exec(compile(reviewed, REVIEWED, 'exec'), audited)
    require(PR3.matches(relative, expected, actual, ROOT,
                        inner=lambda old, new: audited['matches'](ROOT, relative, old, new)),
            f'{relative} differs from {PIN} and its audited documentation revision')
    return actual.decode()


def bind_source():
    opening = runpy.run_path(str(INV54 / 'OpeningWrites/replay.py'))
    opening['pinned'].__globals__['pinned'] = lambda path: pinned(ROOT / path)
    committed = runpy.run_path(str(INV54 / 'CommittedHistory/replay.py'))
    committed['bind_catalogue_and_engine'].__globals__['pinned'] = pinned
    inv54 = runpy.run_path(str(INV54 / 'check.py'))
    committed['bind_catalogue_and_engine'](inv54, require)

    original_members = opening['members']

    def members(compiled, path, owner):
        declarations = original_members(compiled, path, owner)
        if owner == opening['ENGINE']:
            engine_checks(compiled, path, owner, declarations)
        if owner == opening['CONTROLLER']:
            controller_checks(path, declarations)
        return declarations

    def bindings(path, declarations, requirements):
        source = pinned(ROOT / path)
        for name, fragments in requirements.items():
            body = opening['source_text'](source, declarations[name]['body'])
            for fragment in fragments:
                require(fragment in body, f'{name} source binding drift: {fragment}')

    def nodes(value):
        if isinstance(value, dict):
            yield value
            for child in value.values():
                yield from nodes(child)
        elif isinstance(value, list):
            for child in value:
                yield from nodes(child)

    def writers(declarations, field):
        ident = declarations[field]['id']
        return {name for name, declaration in declarations.items()
                for node in nodes(declaration.get('body'))
                if node.get('nodeType') == 'Assignment'
                and any(part.get('referencedDeclaration') == ident
                        for part in nodes(node['leftHandSide']))}

    def engine_checks(compiled, path, owner, declarations):
        abi = compiled['contracts'][path][owner]['abi']
        quote, = [item for item in abi if item.get('name') == 'earlyRefundAttoEth']
        require(quote['stateMutability'] == 'view'
                and [item['type'] for item in quote['inputs']] == ['uint256']
                and [item['type'] for item in quote['outputs']] == ['uint256'],
                'Public quote ABI drift')
        for field in ('lotAttoEth', 'targetLots', 'inventoryAttoRep', 'repGrid', 'closesAt'):
            require(writers(declarations, field) == {'startRepairAuction'}, f'Engine {field} writer drift')
        require(declarations['bids']['typeName']['keyType']['name'] == 'uint256',
                'Logical bid mapping key drift')
        bindings(path, declarations, {
            'startRepairAuction': (
                'lotAttoEth_ > 0 && targetLots_ <= type(uint128).max / lotAttoEth_',
                'closesAt = closesAt_; lotAttoEth = lotAttoEth_; targetLots = targetLots_;'
                ' inventoryAttoRep = inventoryAttoRep_; maximumBidAttoRepPerLot = maximum; repGrid = repGrid_;',
            ),
            'submitBid': (
                'lots > 0 && lots <= type(uint128).max / lotAttoEth',
                'minimumAttoRepPerLot > 0 && minimumAttoRepPerLot % repGrid == 0',
                'bidCount < type(uint96).max',
                'bidId = ++bidCount; bids[bidId] = Bid({bidder: bidder, settled: false,'
                ' feesRemoved: false, lots: lots, minimumAttoRepPerLot: minimumAttoRepPerLot});',
                'nodes[bidId].subtreeLots = _amount128(lots); root = _insert(root, uint96(bidId));',
            ),
            '_before': ('return first < second || (first == second && a < b);',),
            '_insert': (
                'if (id == 0) return added;', '_refresh(id);',
                'return _rotateRight(id);', 'return _rotateLeft(id);', 'return id;',
            ),
            '_refresh': (
                'node.subtreeLots = _amount128(uint256(nodes[node.left].subtreeLots)'
                ' + bids[id].lots + nodes[node.right].subtreeLots);',
            ),
            '_rotateLeft': ('nodes[id].right = nodes[pivot].left; nodes[pivot].left = id; _refresh(id); _refresh(pivot);',),
            '_rotateRight': ('nodes[id].left = nodes[pivot].right; nodes[pivot].right = id; _refresh(id); _refresh(pivot);',),
            '_bidPrefix': (
                'while (id != target)', 'if (_before(target, id)) id = node.left;',
                'lots += nodes[node.left].subtreeLots + bids[id].lots;',
                'return lots + nodes[nodes[id].left].subtreeLots;',
            ),
            '_fundedLots': (
                'uint256 before = lots + nodes[node.left].subtreeLots;',
                'Math.min(maximumFilledLots, inventoryAttoRep / Math.max(bids[id].minimumAttoRepPerLot, floorAttoRepPerLot))',
                'if (capacity < before) id = node.left; else if (capacity <= before + bids[id].lots) return capacity;',
                'lots = before + bids[id].lots; id = node.right;',
            ),
            'previewFinalization': ('result.filledLots = _fundedLots(maximumFilledLots, floorAttoRepPerLot);',),
        })

    def controller_checks(path, declarations):
        for field in ('lotAttoEth', 'targetLots'):
            require(writers(declarations, field) == {'constructor', 'open'},
                    f'Controller {field} writer drift')
        require(declarations['inventoryAttoRep']['mutability'] == 'immutable',
                'Controller inventory immutability drift')
        bindings(path, declarations, {
            'constructor': ('engine = new SecurityPoolUniformPriceRepairAuction(address(this), collateralToken);',),
            'nonReentrant': ("require(!entered, 'Collateral repair auction operation active'); entered = true; _; entered = false;",),
            'open': ('engine.startRepairAuction(closesAt, lotAttoEth, targetLots, inventoryAttoRep, repGrid); opened = true;',),
            'submitBid': ('bidId = engine.submitBid(msg.sender, lots, minimumAttoRepPerLot);',),
            '_lotFloor': ('floor = Math.ceilDiv(required, repGrid) * repGrid;',),
        })
        require(all([m['modifierName']['name'] for m in declarations[name]['modifiers']] == ['nonReentrant']
                    for name in ('open', 'submitBid', 'refundBid', 'finalize')),
                'Controller lock coverage drift')

    opening['members'] = members
    runpy.run_path(str(INV54 / 'EngineHistory/source.py'))['check'](opening)
    print('PASS: pinned INV-54 claim, public ABI, controller routing, bid writes and allocation operands', flush=True)


def proof_sources():
    public = runpy.run_path(str(INV18 / 'PublicHistory/check.py'))
    inv18 = public['BASE']
    close = runpy.run_path(str(CORE / 'inv20/ClosingRead/replay.py'))
    published = runpy.run_path(str(CORE / 'inv20/bind_source.py'))
    sources = close['checked_inputs']()
    inv20_source, constants = close['definitions'](sources, published)
    groups = (*inv18['PREREQUISITES'], (INV18, inv18['MODULES']),
              (INV18, ('PublicHistory/PublicHistory', 'CommittedClose/Inv18CommittedClose')),
              (INV54, ('ClosingRead/Inv54ClosingRead', 'Finalization/Inv54Finalization',
                       'CommittedHistory/Inv54CommittedHistory')),
              (CORE, ('inv20/Inv20', 'inv28/Inv28', 'inv20/ClosingRead/Proof')))
    by_name = {}
    for folder, modules in groups:
        for module in modules:
            path = folder / f'{module}.lean'
            by_name[path.stem] = path

    return by_name, {'Inv20Source': inv20_source, 'CloseConstants': constants}


def replay(build):
    lean = os.environ.get('LEAN', 'lean')
    version = subprocess.check_output([lean, '--version'], text=True)
    require(version.startswith('Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
    sources, generated = proof_sources()
    roots = ('Eligibility', 'PublicReads')
    sources.update({root: HERE / f'{root}.lean' for root in roots})
    audit = {}
    compiled = set()

    def compile_module(name):
        if name in compiled:
            return
        if name in generated:
            code = generated[name]
        elif sources[name].parent == HERE:
            code = sources[name].read_text()
        else:
            code = pinned_lean(sources[name])
        for dep in re.findall(r'^import (\S+)', code, re.M):
            if dep in sources or dep in generated:
                compile_module(dep)
        (build / f'{name}.lean').write_text(code)
        run = subprocess.run([lean, '-DwarningAsError=true', '-o', f'{name}.olean', f'{name}.lean'],
                             cwd=build, env=dict(os.environ, LEAN_PATH=str(build)),
                             capture_output=True, text=True, timeout=120)
        require(run.returncode == 0, f'{name}:\n{run.stdout}{run.stderr}')
        if name in roots:
            for theorem, group in re.findall(
                    r"^'([^']+)' (?:depends on axioms: \[(.*?)\]|does not depend on any axioms)$",
                    run.stdout, re.M):
                require(theorem not in audit, f'Duplicate audit: {theorem}')
                audit[theorem] = set(group.split(', ')) if group else set()
            print(run.stdout, end='', flush=True)
        compiled.add(name)

    for name in roots:
        compile_module(name)
    expected = {}
    groups = {'none': set(), 'prop': {'propext'},
              'standard': {'propext', 'Classical.choice', 'Quot.sound'}}
    for line in (HERE / 'axioms.txt').read_text().splitlines():
        theorem, group = line.split()
        expected[f'Inv54.Eligibility.{theorem}'] = groups[group]
    require(audit == expected, f'Axiom audit mismatch: expected {expected}, got {audit}')
    print(f'PASS: {len(compiled)} proof modules and {len(audit)} exact axiom checks', flush=True)


if __name__ == '__main__':
    bind_source()
    with tempfile.TemporaryDirectory(prefix='inv54-eligibility-') as tmp:
        replay(Path(tmp))
