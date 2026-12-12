"""Check the pinned Solidity writer census and replay the logical allocation proof."""

import argparse
import io
import json
from pathlib import Path
import re
import subprocess
import tarfile

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
REVISION = '521ff4b25d7ba119e2ae18e10ac50df3a1358db7'
CONTRACTS = 'solidity/contracts/'
POOL = CONTRACTS + 'statoblast/'
ORACLE = POOL + 'openOracle/'
MATH = ORACLE + 'openzeppelin/contracts/utils/math/Math.sol'
TARGETS = (
    'SecurityPoolForkCoordinator', 'SecurityPoolCapitalLedger',
    'SecurityPoolCapitalLifecycleDelegate', 'SecurityPoolCapitalRepairAuctionDelegate',
    'SecurityPoolCapitalState', 'SecurityPoolCommitmentIndex',
    'SecurityPoolSettlement', 'SecurityPoolSettlementBook', 'SecurityPool',
)
REPORT = re.compile(r"'CashAllocation\.(\w+)' depends on axioms: \[([^\]]+)\]")


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def git(*args):
    return subprocess.check_output(['git', *args], cwd=REPO)


def walk(node):
    if isinstance(node, dict):
        if 'nodeType' in node:
            yield node
        for child in node.values():
            yield from walk(child)
    elif isinstance(node, list):
        for child in node:
            yield from walk(child)


def compile_sources(solc):
    paths = [POOL + name + '.sol' for name in TARGETS]
    paths.extend(CONTRACTS + name + '.sol' for name in ('Zoltar', 'UniverseIds'))
    paths.append(MATH)
    archive = git('archive', REVISION, CONTRACTS)
    with tarfile.open(fileobj=io.BytesIO(archive)) as bundle:
        sources = {}
        for member in bundle:
            if member.isfile() and member.name.endswith('.sol'):
                content = bundle.extractfile(member).read().decode()
                if member.name.startswith(ORACLE):
                    content = content.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.35;', 1)
                sources[member.name] = {'content': content}
    request = {
        'language': 'Solidity', 'sources': sources,
        'settings': {
            'remappings': ['@openzeppelin/=' + ORACLE + 'openzeppelin/'],
            'outputSelection': {path: {'': ['ast']} for path in paths},
        },
    }
    result = json.loads(subprocess.check_output(
        [solc, '--standard-json', '--no-import-callback'], input=json.dumps(request), text=True))
    errors = [item['formattedMessage'] for item in result.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    return sources, result['sources']


def source_span(sources, files, node):
    offset, length, file_index = map(int, node['src'].split(':'))
    data = sources[files[file_index]]['content'].encode()
    return data[offset:offset + length].decode()


def writes(function, fields):
    for node in walk(function.get('body')):
        kind = node['nodeType']
        if kind == 'Assignment':
            target = node['leftHandSide']
        elif kind == 'UnaryOperation' and node['operator'] in ('++', '--', 'delete'):
            target = node['subExpression']
        else:
            continue
        if any(part.get('referencedDeclaration') in fields for part in walk(target)):
            yield node


def census(sources, ast):
    files = {info['id']: name for name, info in ast.items()}
    contracts = {node['name']: node for name in files.values()
                 for node in ast[name].get('ast', {}).get('nodes', [])
                 if node['nodeType'] == 'ContractDefinition'}
    coordinator = contracts['SecurityPoolForkCoordinator']
    require(coordinator['linearizedBaseContracts'] == [coordinator['id']],
            'Unexpected coordinator inheritance')
    nodes = coordinator['nodes']
    structs = {node['name']: node for node in nodes if node['nodeType'] == 'StructDefinition'}
    members = {'Fork': {'frozen', 'cash', 'commitment'}, 'Branch': {'chosenCommitment', 'parentCash'}}
    rows = {node['id'] for node in nodes if node.get('name') in {'forks', 'branches', 'choices'}}
    fields = rows | {node['id'] for name, names in members.items()
                     for node in structs[name]['members'] if node['name'] in names}
    capital_fields = {node['id'] for node in contracts['SecurityPoolCapitalState']['nodes']
                      if node.get('name') in {'frozen', 'frozenCommitmentAttoEth'}}
    require(len(fields) == 8 and len(capital_fields) == 2, 'Tracked declaration drift')
    functions = {node['id']: node for node in nodes if node['nodeType'] == 'FunctionDefinition'}
    lines = []
    internal_edges = {}
    for function in functions.values():
        name = function['name'] or function['kind']
        lines.append(f'{name}')
        body = function['body']
        require(not any(node['nodeType'] == 'InlineAssembly' or node.get('memberName') == 'delegatecall'
                        for node in walk(body)), f'Unexpected raw storage execution in {name}')
        for node in writes(function, fields):
            lines.append('  write ' + source_span(sources, files, node))
        calls = [functions[ref]['name'] for node in walk(body) if node['nodeType'] == 'FunctionCall'
                 if (ref := node['expression'].get('referencedDeclaration')) in functions]
        internal_edges[name] = calls
        for call in calls:
            lines.append('  call ' + call)
    for name in TARGETS:
        if name == 'SecurityPoolForkCoordinator':
            continue
        for function in contracts[name]['nodes']:
            if function['nodeType'] != 'FunctionDefinition':
                continue
            for node in writes(function, capital_fields):
                lines.append(f'{name}.{function["name"]} write ' + source_span(sources, files, node))
    guard, = [node for node in nodes if node.get('name') == 'nonReentrant']
    expected_guard = """{
		require(!entered, 'Fork operation active');
		entered = true;
		_;
		entered = false;
	}"""
    require(source_span(sources, files, guard['body']) == expected_guard, 'Lock semantics drift')
    # Every external entry that reaches an allocation writer or the start read
    # must hold the coordinator lock throughout its internal calls.
    def reaches(name, seen):
        if name in {'_freeze', '_start', 'choose'}:
            return True
        return name not in seen and any(reaches(call, seen | {name}) for call in internal_edges[name])

    for function in functions.values():
        name = function['name'] or function['kind']
        if function['visibility'] in {'public', 'external'} and reaches(name, set()):
            require(any(mod['modifierName']['referencedDeclaration'] == guard['id']
                        for mod in function['modifiers']), f'Unlocked allocation entry {name}')
    for name in ('forks', 'branches'):
        mapping, = [node for node in nodes if node.get('name') == name]
        require(mapping['visibility'] == 'public' and mapping['typeName']['nodeType'] == 'Mapping',
                f'Expected generated getter for {name}')
    return '\n'.join(lines) + '\n'


def check_operands(sources, ast):
    files = {info['id']: name for name, info in ast.items()}
    blocks = {}

    def shape(contract, function, clauses):
        if contract not in blocks:
            declarations = [node for info in ast.values() for node in info.get('ast', {}).get('nodes', [])
                            if node.get('name') == contract and node['nodeType'] == 'ContractDefinition']
            declaration, = declarations
            blocks[contract] = declaration['nodes']
        node, = [node for node in blocks[contract]
                 if node['nodeType'] == 'FunctionDefinition' and node['name'] == function]
        body = ' '.join(source_span(sources, files, node['body']).split())
        start = 0
        for clause in clauses:
            found = body.find(clause, start)
            require(found >= 0, f'Source operand drift: {contract}.{function}: {clause}')
            start = found + len(clause)
        return node

    coordinator = 'SecurityPoolForkCoordinator'
    shape(coordinator, '_freeze', (
        'Fork storage fork = forks[universeId];', 'if (fork.frozen) return;',
        'SecurityPoolCapitalLedger capital = securityPool.capitalLedger(universeId);', 'capital.freeze();',
        '(fork.cash, fork.units) = securityPool.settlement().sealUniverse(universeId, _securityPoolTimeAt(universeId, forkTime));',
        'capital.synchronizeDemand(fork.cash);', 'fork.commitment = capital.frozenCommitmentAttoEth();',
        'fork.frozen = true;',
    ))
    choose = shape(coordinator, 'choose', (
        '_freeze(source);', 'require(block.timestamp < zoltar.getForkChoiceDeadline(source)',
        'require(!choices[source][msg.sender].recorded', 'uint248 child = _prepare(source, outcome);',
        'SecurityPoolCapitalLedger parentCapital = securityPool.capitalLedger(source);',
        '= parentCapital.exportChoice(msg.sender);', 'uint256 commitment = position.commitment;',
        'Fork storage fork = forks[source];', 'Branch storage branch = branches[child];',
        'branch.chosenCommitment += commitment;', 'require(fork.commitment != 0',
        'branch.parentCash = Math.mulDiv(fork.cash, branch.chosenCommitment, fork.commitment);',
        'choices[source][msg.sender] = Choice(outcome, true);',
        'securityPool.capitalLedger(child).importChoice(msg.sender, position, target);',
        'emit BranchChosen(source, msg.sender, outcome, rep, commitment);',
    ))
    math, = [node for node in ast[MATH]['ast']['nodes']
             if node['nodeType'] == 'ContractDefinition' and node['name'] == 'Math']
    floor, = [node for node in math['nodes']
              if node.get('name') == 'mulDiv' and len(node['parameters']['parameters']) == 3]
    call, = [node for node in walk(choose['body'])
             if node['nodeType'] == 'FunctionCall' and node['expression'].get('memberName') == 'mulDiv']
    require(call['expression']['referencedDeclaration'] == floor['id'], 'Wrong mulDiv overload')
    shape(coordinator, '_prepare', (
        'child = zoltar.getChildUniverseId(parent, outcome);', 'Branch storage branch = branches[child];',
        'if (branch.prepared) return child;', 'securityPool.prepareForkChild(parent, outcome);',
        'branch.parent = parent;', 'branch.outcome = outcome;', 'branch.prepared = true;',
    ))
    shape(coordinator, '_start', (
        'Branch storage branch = branches[child];', 'if (branch.started) return;',
        'require(block.timestamp >= zoltar.getForkChoiceDeadline(branch.parent)',
        'branch.started = true;', '_prepareSourceMigration(branch.parent, fork);',
        'emit BranchStarted(child, branch.parentCash);',
    ))
    shape(coordinator, '_initializeChildSettlement', (
        'settlement.createChildUniverse(branch.parent, child, branch.parentCash, raisedAttoEth,',
    ))
    shape('Zoltar', 'getChildUniverseId', ('return UniverseIds.child(universeId, outcomeIndex);',))
    shape('Zoltar', 'getForkChoiceDeadline', (
        'uint256 forkTime = universes[universeId].forkTime;',
        'return forkTime == 0 ? 0 : forkTime + Constants.FORK_CHOICE_TIME;',
    ))
    shape('Zoltar', 'forkUniverse', (
        'require(universe.forkTime == 0,', 'universe.forkTime = block.timestamp;',
    ))
    shape('UniverseIds', 'child', ('return uint248(uint256(keccak256(abi.encode(universeId, outcomeIndex))));',))
    shape('SecurityPool', 'prepareForkChild', (
        'uint248 child = zoltar.getChildUniverseId(parent, outcome);',
        'if (address(zoltar.getRepToken(child)) == address(0)) zoltar.deployChild(parent, outcome);',
        '_createCapital(child).beginForkImport();',
    ))
    shape('SecurityPoolCapitalLedger', 'freeze', (
        'if (frozen) return;', '_checkpointAccounting();',
        '(frozenBackingAttoRep, frozenCommitmentAttoEth) = commitmentIndex.totals();', 'frozen = true;',
    ))
    shape('SecurityPoolCommitmentIndex', 'totals', (
        'Node storage active = nodes[roots[0]];', 'Node storage current = nodes[_currentRoot()];',
        'Node storage next = nodes[roots[nextBatch]];',
        'active.commitment + current.commitment + next.commitment',
    ))
    shape('SecurityPoolCapitalLedger', 'exportChoice', (
        'abi.decode(DelegateCall.invoke(address(lifecycleDelegate), abi.encodeCall(lifecycleDelegate.exportChoice, (owner)))',
    ))
    shape('SecurityPoolCapitalLifecycleDelegate', 'exportChoice', (
        '_settleOwner(owner);', 'uint96 id = account.positionId;', 'commitmentIndex.accountOf(id)',
        'commitment: position.commitment,', 'remainingCommitment: position.remainingCommitment,',
    ))
    shape('SecurityPoolCapitalState', '_settleOwner', (
        'uint96 id = account.positionId;', 'commitmentIndex.claim(id);',
        'if (commitment == 0) account.positionId = 0;',
    ))
    shape('SecurityPoolCommitmentIndex', 'claim', (
        '_touch(id);', 'leaf.ethFees = 0;', 'if (!leaf.retired) commitment = leaf.commitment;',
    ))
    shape('SecurityPoolCommitmentIndex', 'accountOf', (
        '(bool retired, uint256 ethFees) = _preview(position.node);',
        'account.commitment = leaf.commitment;',
    ))
    shape('SecurityPoolCapitalLifecycleDelegate', 'importChoice', (
        'require(position.commitment != 0 && position.rep != 0,',
        'commitmentIndex.importPosition(owner, position.rep, position.commitment,',
    ))
    shape('SecurityPoolSettlement', 'sealUniverse', (
        'uint64 bookId = _bookId(universeId);', 'ledger.sealForFork(bookId, timestamp);',
        'cashAttoEth = _collectFees(bookId).demandAttoEth;',
        'universes[universeId].availableForkCashAttoEth = cashAttoEth;',
    ))
    shape('SecurityPoolSettlement', '_collectFees', (
        '(snapshot.demandAttoEth, , feesAttoEth, snapshot.timestamp, ) = ledger.totals(bookId);',
    ))
    shape('SecurityPoolSettlementBook', 'totals', ('return ( book.cashAttoEth,',))
    shape('SecurityPoolSettlement', 'createChildUniverse', (
        'available - parentContributionAttoEth;',
        'ledger.createChildBook(_bookId(sourceUniverseId), parentContributionAttoEth + repairAuctionCash);',
    ))


def check_published_slices():
    # The published arithmetic and operand refinements apply to unchanged
    # source bodies. Their stronger physical/compiled premises are separate.
    for revision, files in (
        ('9b1cb1725a7c53c85b4e02e3065b2d246efb02d1', (
            POOL + 'SecurityPoolForkCoordinator.sol',
            ORACLE + 'openzeppelin/contracts/utils/math/Math.sol',
        )),
        ('817787ad72f1619008937566962181b7b76c538d', (POOL + 'SecurityPoolForkCoordinator.sol',)),
    ):
        for file in files:
            require(git('show', f'{revision}:{file}') == git('show', f'{REVISION}:{file}'),
                    f'Published source slice drift: {revision}:{file}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', required=True)
    parser.add_argument('--solc', required=True)
    args = parser.parse_args()
    require('version 4.36.0,' in subprocess.check_output([args.lean, '--version'], text=True),
            'Expected Lean 4.36.0')
    require('Version: 0.8.35+commit.47b9dedd.' in subprocess.check_output([args.solc, '--version'], text=True),
            'Expected solc 0.8.35')
    sources, ast = compile_sources(args.solc)
    actual_census = census(sources, ast)
    require(actual_census == (HERE / 'writers.txt').read_text(), 'Writer census drift:\n' + actual_census)
    check_operands(sources, ast)
    check_published_slices()
    output = subprocess.check_output(
        [args.lean, '-DwarningAsError=true', str(HERE / 'CashAllocation.lean')], text=True)
    require(not REPORT.sub('', output).strip(), f'Unexpected Lean output:\n{output}')
    rows = [f'{name}: {", ".join(sorted(axioms.split(", ")))}' for name, axioms in REPORT.findall(output)]
    require('\n'.join(sorted(rows)) + '\n' == (HERE / 'theorems.axioms').read_text(),
            f'Exact axiom report drift:\n{output}')
    print(actual_census, end='')
    print(output, end='')
    print('INV-11 CashAllocation scoped replay passed')


if __name__ == '__main__':
    main()
