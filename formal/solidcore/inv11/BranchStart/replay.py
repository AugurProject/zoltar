"""Replay the source-bound branch start readback at 817787ad72."""

import argparse
import json
import os
from pathlib import Path
import re
import runpy
from tempfile import TemporaryDirectory
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
BASE = '817787ad72f1619008937566962181b7b76c538d'
PCQ = {'propext', 'Classical.choice', 'Quot.sound'}


def bind(formal, work, solc, tool, require):
    opts = runpy.run_path(str(formal / 'inv12/Choices/check.py'))
    sources = opts['solidity_inputs']()
    path = 'solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol'
    contract = 'SecurityPoolForkCoordinator'
    output = json.loads(tool([solc, '--standard-json', '--no-import-callback'], data=json.dumps({
        'language': 'Solidity', 'sources': sources, 'settings': {
            'remappings': [f'@openzeppelin/={opts["OZ"]}'],
            'outputSelection': {'*': {'': ['ast']}, path: {contract: ['storageLayout']}},
        },
    })))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    layout = output['contracts'][path][contract]['storageLayout']
    types = layout['types']
    fields = {field['label']: field for field in layout['storage']}

    def mapping(name, slot):
        field = fields[name]
        kind = types[field['type']]
        require(int(field['slot']) == slot and field['offset'] == 0 and kind['encoding'] == 'mapping'
                and types[kind['key']]['label'] == 'uint248', f'Unexpected mapping {name}')
        return {member['label']: member for member in types[kind['value']]['members']}

    branch, fork = mapping('branches', 3), mapping('forks', 2)
    constants = {'branchBase': 3, 'forkBase': 2}
    for members, name, symbol, slot, offset, kind in (
        (branch, 'chosenCommitment', 'chosenOffset', 3, 0, 'uint256'),
        (branch, 'parentCash', 'parentCashOffset', 4, 0, 'uint256'),
        (branch, 'parent', 'parentOffset', 0, 0, 'uint248'),
        (branch, 'prepared', 'preparedOffset', 5, 0, 'bool'),
        (branch, 'started', 'startedOffset', 5, 1, 'bool'),
        (fork, 'cash', 'cashOffset', 2, 0, 'uint256'),
        (fork, 'commitment', 'commitmentOffset', 1, 0, 'uint256'),
        (fork, 'frozen', 'frozenOffset', 7, 0, 'bool'),
    ):
        field = members[name]
        require((int(field['slot']), field['offset'], types[field['type']]['label']) ==
                (slot, offset, kind), f'Unexpected packed field {name}')
        constants[symbol] = slot
        if kind == 'bool':
            constants[name + 'Byte'] = offset

    coord, = (node for node in output['sources'][path]['ast']['nodes'] if node.get('name') == contract)
    defs = {node['name']: node for node in coord['nodes'] if 'name' in node}
    source = sources[path]['content'].encode()

    def text(node):
        start, length, _ = map(int, node['src'].split(':'))
        return ' '.join(source[start:start + length].decode().split()).removesuffix(';')

    def body(name):
        return defs[name]['body']['statements']

    def check(name, expected):
        require(list(map(text, body(name))) == expected, f'Unexpected {name} statement sequence')

    check('startBranch', ['_freeze(parent)', 'child = _prepare(parent, outcome)', '_start(child)'])
    require([text(n) for n in defs['startBranch']['modifiers']] == ['nonReentrant'], 'Missing start lock')
    check('nonReentrant', ["require(!entered, 'Fork operation active')", 'entered = true', '_', 'entered = false'])
    check('_freeze', [
        'Fork storage fork = forks[universeId]', 'if (fork.frozen) return',
        'uint256 forkTime = zoltar.getForkTime(universeId)',
        "require(forkTime != 0, 'Native fork missing')",
        "require(clocks[universeId].ready, 'Prepare source branch first')",
        'SecurityPoolCapitalLedger capital = securityPool.capitalLedger(universeId)',
        'capital.freeze()',
        '(fork.cash, fork.units) = securityPool.settlement().sealUniverse(universeId, _securityPoolTimeAt(universeId, forkTime))',
        'capital.synchronizeDemand(fork.cash)', 'securityPool.reporters().freezeFork(universeId)',
        'fork.backing = capital.frozenBackingAttoRep()', 'fork.commitment = capital.frozenCommitmentAttoEth()',
        'fork.frozen = true', 'emit ForkFrozen(universeId, fork.backing, fork.cash, fork.units)',
    ])
    check('_prepare', [
        'child = zoltar.getChildUniverseId(parent, outcome)', 'Branch storage branch = branches[child]',
        'if (branch.prepared) return child',
        'uint256 anchor = zoltar.getForkRecapitalizationDeadline(parent)',
        "require(anchor <= type(uint48).max, 'Fork clock exhausted')",
        'clocks[child] = UniverseClock({securityPoolTimeAnchor: _securityPoolTimeAt(parent, zoltar.getForkTime(parent)), wallAnchor: uint48(anchor), registered: true, ready: false})',
        'securityPool.prepareForkChild(parent, outcome)', 'branch.parent = parent',
        'branch.outcome = outcome', 'branch.prepared = true', 'uint64 root = branches[parent].fixedRoot',
        '(, uint256 questionId, , , ) = zoltar.universes(parent)',
        'if (fixedTree.get(root, questionId) == 0) { // Valid scalar outcomes have reserved zero bits below bit 255; categorical // outcomes are bounded by the label count. Neither can be uint256.max. root = fixedTree.set(root, questionId, outcome + 1); }',
        'branch.fixedRoot = root',
    ])
    start = body('_start')
    # AST top-level order includes the guarded auction/burn and the event after it.
    check('_start', [
        'Branch storage branch = branches[child]', 'if (branch.started) return',
        "require(block.timestamp >= zoltar.getForkChoiceDeadline(branch.parent), 'Fork choices still open')",
        'Fork storage fork = forks[branch.parent]', 'branch.started = true',
        'SecurityPoolCapitalLedger childCapital = securityPool.capitalLedger(child)',
        'uint256 migratingPrincipalAttoRep = _prepareSourceMigration(branch.parent, fork)',
        'if (migratingPrincipalAttoRep != 0) { uint256[] memory outcomes = new uint256[](1); outcomes[0] = branch.outcome; zoltar.splitMigrationRep(branch.parent, migratingPrincipalAttoRep, outcomes); }',
        'IERC20 token = IERC20(address(zoltar.getRepToken(child)))',
        'if (branch.chosenBacking != 0) token.safeTransfer(address(childCapital), branch.chosenBacking)',
        '(, uint256 forkQuestionId, , , ) = zoltar.universes(branch.parent)',
        'securityPool.reporters().createChild(branch.parent, branch.outcome, forkQuestionId, branch.fixedRoot == branches[branch.parent].fixedRoot)',

        'uint256 inventoryAttoRep = migratingPrincipalAttoRep - branch.chosenBacking',
        'if (inventoryAttoRep != 0 && !_createBranchRepairAuctionIfNeeded(child, branch, fork, token, inventoryAttoRep)) '
        'zoltar.burnRep(child, inventoryAttoRep)',
        'emit BranchStarted(child, branch.parentCash)',
    ])
    require([text(n) for n in body('_prepareSourceMigration')][:1] ==
            ['migratingPrincipalAttoRep = fork.backing'], 'Unexpected migration source')
    migration = body('_prepareSourceMigration')[1]
    require(text(migration['condition']) == '!fork.migrationPrepared'
            and text(migration['trueBody']['statements'][0]) == 'fork.migrationPrepared = true',
            'Unexpected migration flag write')
    auction = body('_createBranchRepairAuctionIfNeeded')
    require([text(n) for n in auction[:3]] == [
        'SecurityPoolSettlement settlement = securityPool.settlement()',
        'uint256 targetCash = settlement.ledger().requiredForkCash(settlement.bookIds(branch.parent))',
        'uint256 settlementShortfallAttoEth = targetCash - branch.parentCash',
    ] and [text(n) for n in auction[3]['trueBody']['statements']][1:] == [
        'branch.repairAuction = repairAuction', 'token.safeTransfer(address(repairAuction), inventoryAttoRep)',
        'return true',
    ], 'Unexpected auction read or write before emit')
    emit = start[-1]['eventCall']
    require(emit['expression']['referencedDeclaration'] == defs['BranchStarted']['id']
            and [arg['typeDescriptions']['typeString'] for arg in emit['arguments']] == ['uint248', 'uint256']
            and emit['arguments'][1]['referencedDeclaration'] == branch['parentCash']['astId'],
            'Unexpected resolved BranchStarted operand')

    def walk(node):
        if isinstance(node, dict):
            yield node
            for value in node.values():
                yield from walk(value)
        elif isinstance(node, list):
            for value in node:
                yield from walk(value)

    tracked = {f['astId'] for f in (branch['chosenCommitment'], branch['parentCash'],
                                   fork['cash'], fork['commitment'], fork['frozen'])}
    writes = []
    for name, function in defs.items():
        for node in walk(function.get('body')):
            lhs = node.get('leftHandSide') if node.get('nodeType') == 'Assignment' else None
            if node.get('operator') in ('++', '--', 'delete'):
                lhs = node.get('subExpression')
            if lhs and any(n.get('referencedDeclaration') in tracked for n in walk(lhs)):
                writes.append((name, text(node)))
    require(writes == [
        ('_freeze', '(fork.cash, fork.units) = securityPool.settlement().sealUniverse(universeId, _securityPoolTimeAt(universeId, forkTime))'),
        ('_freeze', 'fork.commitment = capital.frozenCommitmentAttoEth()'),
        ('_freeze', 'fork.frozen = true'),
        ('choose', 'branch.chosenCommitment += commitment'),
        ('choose', 'branch.parentCash = Math.mulDiv(fork.cash, branch.chosenCommitment, fork.commitment)'),
    ], f'Unexpected tracked field writers: {writes}')
    (work / 'BranchLayout.lean').write_text('namespace Inv11.BranchStart\n' + ''.join(
        f'def {name} : Nat := {value}\n' for name, value in constants.items()) + 'end Inv11.BranchStart\n')


def audit(out, namespace, expected):
    pattern = rf"'{re.escape(namespace)}\.([\w.]+)' (?:depends on axioms: \[([^\]]+)\]|does not depend on any axioms)"
    matches = re.findall(pattern, out)
    found = {name: set(axioms.replace(',', ' ').split()) for name, axioms in matches}
    if len(matches) != len(found) or found != expected or re.sub(pattern, '', out).strip():
        raise SystemExit(f'Unexpected exact axiom reports:\n{out}')
    print(out, end='', flush=True)


def replay(repo, work, lean, solc, core):
    formal = repo / 'formal/solidcore'
    published = runpy.run_path(str(formal / 'inv12/CommittedAllocation/replay.py'))
    dependencies = published['replay']
    with patch.dict(dependencies.__globals__, {
        'AXIOMS': {'CommittedAllocation': published['AXIOMS']['CommittedAllocation']},
    }):
        dependencies(repo, work, lean, solc, core)
    choice = runpy.run_path(str(formal / 'inv11/ChoiceWrites/replay.py'))
    tool = choice['tool']
    bind(formal, work, solc, tool, choice['require'])
    paths = [work, work / 'delivery', core / '.lake/build/lib/lean',
             *sorted((core / '.lake/packages').glob('*/.lake/build/lib/lean'))]
    env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, paths)))
    env.pop('LEAN_SRC_PATH', None)

    def build(module):
        return tool([lean, '-DwarningAsError=true', '-o', module + '.olean', module + '.lean'],
                    cwd=work, env=env)

    build('BranchLayout')
    (work / 'BranchReadback.lean').write_bytes((HERE / 'BranchReadback.lean').read_bytes())
    audit(build('BranchReadback'), 'Inv11.BranchStart', READBACK_AXIOMS)
    # Extend the published fixture in the same module to use its private stream prefixes.
    fixture = (formal / 'inv12/CommittedAllocation/Fixtures.lean').read_text()
    end = fixture.index('\nset_option', fixture.index('  exact tail\n', fixture.index('private theorem suffix')))
    (work / 'BranchFixture.lean').write_text(
        'import BranchReadback\n' + fixture[:end] + '\nend Inv12.CommittedAllocation.Fixtures\n'
        + (HERE / 'ReadbackFixture.lean').read_text())

    audit(build('BranchFixture'), 'Inv12.CommittedAllocation.Fixtures', FIXTURE_AXIOMS)


READBACK_AXIOMS = {
    'framed': {'propext'},
    'packedRefines': {'propext'},
    'startOperand': {'propext'},
    'readback': PCQ,
    'groupedReadback': PCQ,
    'reorderedReadback': PCQ,
}
FIXTURE_AXIOMS = {'twoPrefixReadback': PCQ, 'untouchedReadback': PCQ}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('lean', 'solc', 'solidcore'):
        parser.add_argument(f'--{name}', type=Path, required=True)
    args = parser.parse_args()
    published = runpy.run_path(str(HERE.parents[1] / 'inv12/CommittedAllocation/replay.py'))
    archive = published['archive']
    with TemporaryDirectory(prefix='inv11-branch-start-') as scratch:
        repo, work = Path(scratch) / 'source', Path(scratch) / 'build'
        repo.mkdir()
        work.mkdir()
        with patch.dict(archive.__globals__, {'BASE': BASE}):
            archive(repo)
        replay(repo, work, args.lean.resolve(), args.solc.resolve(), args.solidcore.resolve())
    print('INV-11 branch start replay passed')


if __name__ == '__main__':
    main()
