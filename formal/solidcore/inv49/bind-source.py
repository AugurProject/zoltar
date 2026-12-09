"""Compile the pinned import closure and lower the admission arithmetic."""
import json
from pathlib import Path
import re
import subprocess
import sys

REVISION = '4e35331bccf864d51559617cd82986ab517b20bc'
ROOT = 'solidity/contracts/'
POOL = ROOT + 'statoblast/'
ENTRY = POOL + 'SecurityPoolReporterLedger.sol'
ORACLE = POOL + 'openOracle/'
OZ_ALIAS = '@openzeppelin/contracts/'
OZ_VENDOR = ORACLE + 'openzeppelin/contracts/'
IMPORT = re.compile(r'^import\s+[^;]*?["\']([^"\']+)["\']\s*;', re.MULTILINE)


def check(condition, message):
    if not condition:
        raise SystemExit(message)


def main(repo, solc):
    repo = Path(repo).resolve()
    listing = subprocess.check_output(
        ['git', 'ls-tree', '-r', REVISION, '--', ROOT], cwd=repo, text=True
    )
    blobs = {}
    for line in listing.splitlines():
        metadata, path = line.split('\t', 1)
        _, kind, oid = metadata.split()
        if kind == 'blob':
            blobs[path] = oid

    def load(path):
        content = (repo / path).read_bytes()
        oid = subprocess.check_output(
            ['git', 'hash-object', '--stdin'], cwd=repo, input=content
        ).decode().strip()
        check(blobs.get(path) == oid, f'Solidity input differs from {REVISION}: {path}')
        return content.decode()

    todo = [
        ENTRY, POOL + 'QuestionForker.sol', POOL + 'QuestionLedger.sol',
        POOL + 'SecurityPool.sol', POOL + 'SecurityPoolForkCoordinator.sol',
        POOL + 'factories/SecurityPoolFactory.sol', ROOT + 'GenesisReputationToken.sol',
    ]
    sources = {}
    while todo:
        path = todo.pop()
        if path in sources:
            continue
        source = load(path)
        # The main compiler profile compiles the imported OpenOracle sources at 0.8.39.
        sources[path] = (source.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.39;')
                         if path.startswith(ORACLE) else source)
        for imported in IMPORT.findall(source):
            if imported.startswith(OZ_ALIAS):
                todo.append(OZ_VENDOR + imported.removeprefix(OZ_ALIAS))
            else:
                check(imported.startswith('.'), f'Unexpected import: {imported}')
                todo.append((repo / Path(path).parent / imported).resolve().relative_to(repo).as_posix())

    version = subprocess.check_output([solc, '--version'], text=True)
    check(re.search(r'^Version: 0\.8\.39\+commit\.ce47f2c8(?:\.|$)', version, re.MULTILINE),
          'Expected solc 0.8.39+commit.ce47f2c8')
    payload = {
        'language': 'Solidity',
        'sources': {path: {'content': source} for path, source in sources.items()},
        'settings': {
            'remappings': [OZ_ALIAS + '=' + OZ_VENDOR],
            'outputSelection': {'*': {'': ['ast']}},
        },
    }
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json', '--no-import-callback'], input=json.dumps(payload), text=True, cwd=repo
    ))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    check(not errors, '\n'.join(errors))

    def item(file, contract, name, kind='FunctionDefinition'):
        ast = output['sources'][file]['ast']
        owner, = [node for node in ast['nodes']
                  if node['nodeType'] == 'ContractDefinition' and node['name'] == contract]
        result, = [node for node in owner['nodes']
                   if node['nodeType'] == kind and node['name'] == name]
        return result

    def compact(node, path=ENTRY):
        start, length, _ = map(int, node['src'].split(':'))
        source = sources[path].encode()[start:start + length].decode()
        return ' '.join(source.rstrip(';').split())

    def ordered(file, contract, function, expected):
        statements = item(file, contract, function)['body']['statements']
        check([compact(node, file) for node in statements] == expected,
              f'Unexpected {contract}.{function} trace')
        return statements

    ordered(POOL + 'QuestionForker.sol', 'QuestionForker', 'forkZoltarWithOwnEscalationGame', [
        'ISecurityPool securityPool = ISecurityPool(questionLedger.securityPoolFactory().securityPoolOf(questionLedger))',
        '(bool isFixed, ) = _inheritedFixedOutcome(securityPool, questionLedger)',
        "require(!isFixed, 'Forked')",
        'securityPool.forkWithReporterQuestion(questionLedger, msg.sender)',
        'questionLedger.activateForkMode()',
    ])
    route = ordered(POOL + 'SecurityPool.sol', 'SecurityPool', 'forkWithReporterQuestion', [
        '_pool(address(pool))',
        "require(msg.sender == pool.questionForker(), 'Only canonical native forker')",
        "require(pool.escalationGame().canTriggerOwnFork(), 'Reporter game cannot fork')",
        'uint248 universeId = pool.universeId()',
        'reporters.triggerFork(universeId, pool.questionId(), payer)',
    ])
    ordered(ENTRY, 'SecurityPoolReporterLedger', '_writeQuestion', [
        'uint64 id = ++lastQuestionStateId',
        'questions[id] = state',
        'book.questionRoot = questionMap.set(book.questionRoot, questionId, id)',
    ])
    ordered(ENTRY, 'SecurityPoolReporterLedger', '_sealFork', [
        '_sealBook(universeId, book)',
        'uint256 prepared = zoltar().getMigrationRepBalanceAttoRep(address(this), universeId)',
        "require(prepared <= book.liveAttoRep, 'Reporter migration exceeds live inventory')",
        'uint256 remaining = book.liveAttoRep - prepared',
        'if (remaining != 0) { IERC20(address(zoltar().getRepToken(universeId))).safeApprove(address(zoltar()), remaining); zoltar().addRepToMigrationBalance(universeId, remaining); }',
        'emit ReporterForkFrozen(universeId, book.liveAttoRep, book.finalAttoRep)',
    ])

    trigger = item(ENTRY, 'SecurityPoolReporterLedger', 'triggerFork')
    check(route[-1]['expression']['expression']['referencedDeclaration'] == trigger['id'],
          'SecurityPool must call the concrete reporter ledger entry')
    statements = trigger['body']['statements']
    expected = [
        '(Book storage book, Question memory state) = _liveQuestion(universeId, questionId, 0)',
        "require(state.balanceAttoRep != 0, 'Triggering question lacks fork admission REP')",
        'uint256 threshold = zoltar().getForkThresholdAttoRep(universeId)',
        'IERC20 repToken = IERC20(address(zoltar().getRepToken(universeId)))',
        None,
        None,
        'state.balanceAttoRep -= haircut',
        'state.winnerHaircutPaidByFork = true',
        'book.liveAttoRep -= haircut',
        '_changeFinality(book, state.finalAfter, haircut, false)',
        '_writeQuestion(book, questionId, state)',
        'emit ReporterBalanceChanged(universeId, questionId, state.balanceAttoRep)',
        'repToken.safeApprove(address(zoltar()), threshold)',
        'zoltar().forkUniverse(universeId, questionId, threshold)',
        '_sealFork(universeId, book)',
    ]
    check(len(statements) == len(expected) and all(
        wanted is None or compact(node) == wanted
        for node, wanted in zip(statements, expected)
    ), 'Unexpected triggerFork trace')
    check([m['modifierName']['name'] for m in trigger['modifiers']] == ['onlySecurityPool'],
          'Unexpected triggerFork authority')
    branch = statements[4]
    check(branch['nodeType'] == 'IfStatement' and branch.get('falseBody') is None,
          'Expected a single shortfall branch')
    top_up = branch['trueBody']['statements']
    check(len(top_up) == 5 and [compact(node) for node in top_up[1:]] == [
        'repToken.safeTransferFrom(payer, address(this), shortfall)',
        '_changeFinality(book, state.finalAfter, shortfall, true)',
        'state.balanceAttoRep = threshold',
        'book.liveAttoRep += shortfall',
    ], 'Unexpected top-up effects')

    def lower(node):
        kind = node['nodeType']
        if kind == 'Identifier' and node['name'] == 'threshold':
            return 'threshold'
        if kind == 'MemberAccess' and compact(node) == 'state.balanceAttoRep':
            return 'escrow'
        if kind == 'FunctionCall' and compact(node) == 'zoltar().forkBurnDivisor()':
            return 'divisor'
        if kind == 'BinaryOperation' and node['operator'] in {'<', '-', '/'}:
            left = lower(node['leftExpression'])
            right = lower(node['rightExpression'])
            return f'({left} {node["operator"]} {right})'
        raise SystemExit(f'Unsupported admission expression: {compact(node)}')

    def initializer(node, name):
        check(node['nodeType'] == 'VariableDeclarationStatement'
              and [decl['name'] for decl in node['declarations']] == [name],
              f'Expected declaration of {name}')
        return lower(node['initialValue'])

    guard = lower(branch['condition'])
    amount = initializer(top_up[0], 'shortfall')
    funded = lower(top_up[3]['expression']['rightHandSide'])
    haircut = initializer(statements[5], 'haircut')
    print(f'''-- Generated from solc AST at {REVISION}.
namespace Inv49.Source

def pulls (payer escrow threshold : Nat) : List (Nat × Nat) :=
  if {guard} then [(payer, {amount})] else []

def funded (escrow threshold : Nat) : Nat :=
  if {guard} then {funded} else escrow

def haircut (threshold divisor : Nat) : Nat := {haircut}

end Inv49.Source''')
    print(f'Checked {len(sources)} pinned Solidity inputs and compiled admission AST', file=sys.stderr)


if __name__ == '__main__':
    main(*sys.argv[1:])
