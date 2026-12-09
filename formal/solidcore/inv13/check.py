"""Check the Inv13 source boundary and rebuild the Lean proof in a clean directory."""
import json
import os
from pathlib import Path
import posixpath
import re
import shutil
import subprocess
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[3]
PACKAGE = Path(__file__).resolve().parent
BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
POOL = 'solidity/contracts/statoblast/'
COORD = POOL + 'SecurityPoolForkCoordinator.sol'
UTILS = POOL + 'SecurityPoolUtils.sol'
MATH = POOL + 'openOracle/openzeppelin/contracts/utils/math/Math.sol'
BOOK = POOL + 'SecurityPoolSettlementBook.sol'
SETTLEMENT = POOL + 'SecurityPoolSettlement.sol'
SHARES = POOL + 'tokens/ShareToken.sol'
COLLATERAL = 'solidity/contracts/Collateral.sol'
ORACLE = POOL + 'openOracle/'
VENDOR_ALIAS = '@openzeppelin/contracts/'


def run(args, **kwargs):
    return subprocess.check_output(args, cwd=ROOT, timeout=90, **kwargs)


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def source_check():
    sources = {}

    def load(path):
        if path in sources:
            return
        disk_path = path
        if path.startswith(VENDOR_ALIAS):
            disk_path = ORACLE + path.removeprefix('@')
        data = (ROOT / disk_path).read_bytes()
        require(data == run(['git', 'show', f'{BASELINE}:{disk_path}']),
                f'Inv13 Solidity source differs from {BASELINE}: {disk_path}')
        src = data.decode()
        if disk_path.startswith(ORACLE):
            # Match createMainCompilerSources for the oracle declarations.
            src = src.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.39;', 1)
        sources[path] = {'content': src}
        for target in re.findall(r'\bimport\s+[^;]*?[\x27"]([^\x27"]+)[\x27"]\s*;', src):
            if target.startswith('.'):
                target = posixpath.normpath(posixpath.join(posixpath.dirname(path), target))
            load(target)

    for path in (COORD, SHARES, POOL + 'SecurityPool.sol'):
        load(path)

    native = os.environ.get('SOLC') or shutil.which('solc')
    solc = [native] if native else ['node', 'solidity/node_modules/solc/solc.js']
    version = run([*solc, '--version']).decode().strip()
    require('0.8.39+commit.ce47f2c8' in version, f'Expected Solidity 0.8.39: {version}')
    request = {'language': 'Solidity', 'sources': sources,
               'settings': {'outputSelection': {'*': {'': ['ast']}}}}
    encoded = json.dumps(request).encode()
    if native:
        output = run([*solc, '--standard-json'], input=encoded)
    else:
        # The JS CLI may truncate piped standard-json output. Use its compiler API.
        output = run(['node', '-e', "process.stdout.write(require('./solidity/node_modules/solc')"
                      ".compile(require('node:fs').readFileSync(0, 'utf8')))"], input=encoded)
    result = json.loads(output[output.index(b'{'):])
    errors = [item['formattedMessage'] for item in result.get('errors', [])
              if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))

    def functions(path, name, contract=None):
        contract = contract or Path(path).stem
        return [fn for node in result['sources'][path]['ast']['nodes']
                if node.get('name') == contract for fn in node['nodes']
                if fn.get('name') == name and fn['nodeType'] == 'FunctionDefinition']

    def parameter_types(fn):
        return [param['typeDescriptions']['typeString']
                for param in fn['parameters']['parameters']]

    def nodes(value):
        if isinstance(value, dict):
            yield value
            for child in value.values():
                yield from nodes(child)
        elif isinstance(value, list):
            for child in value:
                yield from nodes(child)

    def calls(fn, callee):
        return [node for node in nodes(fn['body']) if node.get('nodeType') == 'FunctionCall'
                and node['expression'].get('referencedDeclaration') == callee['id']]

    def snippet(path, node):
        start, length, _ = map(int, node['src'].split(':'))
        data = sources[path]['content'].encode()[start:start + length].decode()
        return ' '.join(data.split())

    def call_args(path, fn, callee):
        return [tuple(snippet(path, arg) for arg in call['arguments'])
                for call in calls(fn, callee)]

    helper, = functions(UTILS, 'cumulativeShare')
    floor, = (fn for fn in functions(MATH, 'mulDiv')
              if parameter_types(fn) == ['uint256'] * 3)
    require(parameter_types(helper) == ['uint256'] * 4, 'cumulativeShare signature')
    params = [param['id'] for param in helper['parameters']['parameters']]
    ret, = helper['body']['statements']
    expr = ret['expression']
    require(helper['body']['nodeType'] == 'Block' and ret['nodeType'] == 'Return'
            and expr['nodeType'] == 'BinaryOperation' and expr['operator'] == '-'
            and expr['typeDescriptions']['typeString'] == 'uint256',
            'cumulativeShare checked subtraction')
    for operand, position in [(expr['leftExpression'], params[2]),
                              (expr['rightExpression'], params[1])]:
        require(operand['nodeType'] == 'FunctionCall'
                and operand['expression']['referencedDeclaration'] == floor['id']
                and [arg['referencedDeclaration'] for arg in operand['arguments']]
                == [params[0], position, params[3]], 'cumulativeShare floor operand')

    record, = functions(COORD, '_recordRecovery')
    require(call_args(COORD, record, helper) == [
        ('question.units', 'beforeShares', 'afterShares', 'question.outcomeSupplyAttoShares'),
        ('fork.neutralCash', 'fork.recoveredUnits', 'fork.recoveredUnits + units', 'fork.units'),
    ], 'recovery quotient arguments')
    public, = functions(COORD, 'recoverUnchosenCash')
    question, = functions(COORD, '_recoveryQuestion')
    freeze, = functions(COORD, '_freeze')
    live, = functions(BOOK, 'hasLiveForkRecoveryRight')
    scaled, = functions(BOOK, 'scaledQuestion')
    withdraw, = functions(SETTLEMENT, 'withdrawForkRecoveryCash')
    seal, = functions(SETTLEMENT, 'sealUniverse')
    send, = functions(COLLATERAL, 'send')
    consume, = functions(COORD, 'consumeSecurityPoolRecoveryCompleteSets', 'ISecurityPoolRecoveryShares')
    require(public['visibility'] == 'external'
            and [mod['modifierName']['name'] for mod in public['modifiers']] == ['nonReentrant'],
            'public recovery entry')
    for fn, callee, args in (
        (public, freeze, ('source',)),
        (public, question, ('source', 'questionId')),
        (public, consume, ('source', 'msg.sender', 'shares')),
        (public, record, ('source', 'questionId', 'question', 'shares')),
        (public, send, ('securityPool().collateralToken()', 'msg.sender', 'cash')),
        (question, scaled, ('bookId', 'questionId')),
        (question, live, ('bookId', 'questionId', '0')),
        (question, withdraw, ('source', 'fork.neutralCash')),
        (freeze, seal, ('universeId', '_forkAwareTimeAt(universeId, forkTime)')),
    ):
        require(call_args(COORD, fn, callee) == [args],
                f"source call {fn['name']} → {callee['name']}")
    concrete_consume, = functions(SHARES, 'consumeSecurityPoolRecoveryCompleteSets')
    require(consume['functionSelector'] == concrete_consume['functionSelector'],
            'ShareToken complete-set selector')

    def body_statements(fn):
        require(fn['body']['nodeType'] == 'Block', f"Expected checked block: {fn['name']}")
        return [snippet(COORD, statement) for statement in fn['body']['statements']]

    require(body_statements(record) == [
        'Fork storage fork = forks[source]',
        'uint256 beforeShares = recoveredQuestionShares[source][questionId]',
        'uint256 afterShares = beforeShares + shares',
        "require(afterShares <= question.outcomeSupplyAttoShares, 'Recovery exceeds source supply')",
        'recoveredQuestionShares[source][questionId] = afterShares',
        'uint256 units = SecurityPoolUtils.cumulativeShare(question.units, beforeShares, afterShares, question.outcomeSupplyAttoShares)',
        'if (fork.units != 0) cash = SecurityPoolUtils.cumulativeShare(fork.neutralCash, fork.recoveredUnits, fork.recoveredUnits + units, fork.units)',
        'fork.recoveredUnits += units',
    ], 'checked per-source recovery storage transition')
    require(body_statements(public) == [
        '_freeze(source)',
        "require(block.timestamp >= _choiceDeadline(source), 'Fork choices still open')",
        'SecurityPoolSettlementBook.Question memory question = _recoveryQuestion(source, questionId)',
        'IQuestionLedger pool = securityPool().getQuestionLedger(questionId, source)',
        'ISecurityPoolRecoveryShares(address(pool.shareToken())).consumeSecurityPoolRecoveryCompleteSets(source, msg.sender, shares)',
        'cash = _recordRecovery(source, questionId, question, shares)',
        'Collateral.send(securityPool().collateralToken(), msg.sender, cash)',
        'emit NeutralCashRecovered(source, questionId, msg.sender, shares, cash)',
    ], 'public ordered recovery transition')
    require(public['returnParameters']['parameters'][0]['name'] == 'cash',
            'public named payout return')
    # The choice deadline is the coordinator's: the later of the native fork and the
    # branch's wall anchor, plus the choice window, once the branch clock is ready.
    deadline, = functions(COORD, '_choiceDeadline')
    public_deadline, = functions(COORD, 'getForkChoiceDeadline')
    require(body_statements(deadline) == [
        'deadline = getForkChoiceDeadline(universeId)',
        "require(deadline != 0, 'Fork schedule unavailable')",
    ] and body_statements(public_deadline) == [
        'uint256 forkTime = zoltar().getForkTime(universeId)',
        'UniverseClock memory clock = clocks[universeId]',
        'if (forkTime == 0 || !clock.ready) return 0',
        'return Math.max(forkTime, clock.wallAnchor) + FORK_CHOICE_TIME',
    ], 'coordinator choice deadline')
    choose, = functions(COORD, 'choose')
    require("require(block.timestamp < _choiceDeadline(source), 'Fork choice window closed')"
            in body_statements(choose), 'choices close at the recovery deadline')
    print(f'Solidity 0.8.39 AST and {len(sources)} pinned sources checked at {BASELINE[:10]}')


def lean_check():
    lean = os.environ.get('LEAN', 'lean')
    prefix = run([lean, '--print-prefix']).decode().strip()
    lean = str(Path(prefix) / 'bin' / 'lean')
    version = run([lean, '--version']).decode().strip()
    require(version.startswith('Lean (version 4.36.0,'), f'Expected Lean 4.36.0: {version}')
    print(version, flush=True)
    reports = {
        'FiniteClaims': set(),
        'WordBounds': {'next_units_within_total', 'claim_word_bounds', 'cash_bounds_of_within_total'},
        'PublicRecovery': {'observed_catalogue', 'observed_order_and_split'},
    }
    with TemporaryDirectory(prefix='inv13-') as build:
        env = dict(os.environ, LEAN_PATH=build)
        for module in ('FiniteClaims', 'WordBounds', 'PublicRecovery'):
            output = subprocess.check_output(
                [lean, '-DwarningAsError=true', '--threads=1', '-o', str(Path(build) / (module + '.olean')),
                 module + '.lean'], cwd=PACKAGE, env=env, timeout=90)
            print(output.decode(), end='')
            audited = {}
            for name, axioms in re.findall(
                    r"^'Inv13Finite\.(\w+)' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)$",
                    output.decode(), re.MULTILINE):
                audited[name] = set(axioms.split(', ')) - {''}
            require(audited.keys() == reports[module], f'Unexpected theorem reports in {module}: {list(audited)}')
            for name, axioms in audited.items():
                require(axioms <= {'propext', 'Classical.choice', 'Quot.sound'},
                        f'Unexpected proof dependencies in {name}: {axioms}')
    print('Inv13 Lean proof checked')


if __name__ == '__main__':
    source_check()
    lean_check()
