"""Compile the pinned source closure and emit the Lean storage projection."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import json

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE.parent))
import bind_source as binding

BASE = '0909d7166e77fc1360747c3a330e8f9103e1251e'
BOOK = 'SecurityPoolSettlementBook'
PRICING = 'SecurityPoolSettlementPricing'
SETTLEMENT = 'SecurityPoolSettlement'
ROOTS = (
    BOOK, SETTLEMENT, 'SecurityPoolForkCoordinator', 'SecurityPoolServices',
    'SecurityPoolCapitalLedger', 'SecurityPoolCapitalLifecycleDelegate',
)


def capture(args, **kwargs):
    return subprocess.check_output(args, cwd=REPO, **kwargs)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def project():
    binding.bind_catalogue((REPO / 'docs/reference/invariants.html').read_text())
    raw, sources = binding.source_inputs(REPO)
    compiler = os.environ.get('SOLC_035', 'solc-0.8.35')
    require(f'Version: {binding.SOLC_VERSION}.' in capture([compiler, '--version'], text=True),
            'Expected native solc ' + binding.SOLC_VERSION)
    request = {
        'language': 'Solidity', 'sources': sources,
        'settings': {'outputSelection': {'*': {'': ['ast']}}},
    }
    output = json.loads(capture([compiler, '--standard-json'], input=json.dumps(request), text=True))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    asts = output['sources']
    todo = [binding.CORE + name + '.sol' for name in ROOTS]
    checked = set()
    while todo:
        key = todo.pop()
        if key in checked:
            continue
        checked.add(key)
        local = key
        if key.startswith(binding.ALIAS):
            local = binding.VENDOR + key.removeprefix(binding.ALIAS)
        require(raw[local] == capture(['git', 'show', f'{BASE}:solidity/{local}']),
                'Source drift: ' + local)
        todo.extend(node['absolutePath'] for node in asts[key]['ast']['nodes']
                    if node['nodeType'] == 'ImportDirective')
    print(f'Checked {len(checked)} Solidity source keys against {BASE[:10]}', flush=True)

    def statements(contract, function):
        path = binding.CORE + contract + '.sol'
        [definition] = [node for node in asts[path]['ast']['nodes'] if node.get('name') == contract]
        [member] = [node for node in definition['nodes']
                    if node['nodeType'] == 'FunctionDefinition' and node.get('name') == function]
        content = sources[path]['content'].encode()
        result = []
        for node in member['body']['statements']:
            start, length, _ = map(int, node['src'].split(':'))
            result.append(' '.join(content[start:start + length].decode().split()))
        return result

    # Lower the ordered tracked writes. Reject additions as well as altered writes.
    child = statements(BOOK, 'createChildBook')
    require(child == [
        'Book storage source = _book(sourceBookId)',
        "require(source.isSealed, 'Settlement source not sealed')",
        "require(fundedCashAttoEth <= requiredForkCash(sourceBookId), 'Child cash exceeds liabilities')",
        'bookId = ++lastBookId',
        'Book storage child = books[bookId]',
        'fundingTargets[bookId] = _childTarget(sourceBookId, source)',
        'child.cashAttoEth = fundedCashAttoEth',
        'child.units = source.units',
        *[f'child.{field} = source.{field}' for field in
          ('questionRoot', 'finalityRoot', 'frozenRoot', 'securityPoolTimestamp', 'feeRateRoot', 'feeModeRoot')],
        'child.minimumFinalAfter = source.securityPoolTimestamp',
        'child.feeTimeOffset = source.feeTimeOffset',
        'child.finalizedUnitsPrefix = source.finalizedUnitsPrefix',
        '_setFeeMode(child, false)',
        'emit BookCreated(bookId, sourceBookId, fundedCashAttoEth, _descaled(source.units))',
    ], 'Unexpected child writes')
    require(statements(BOOK, 'topUp') == [
        'Book storage book = _activeBook(bookId)', 'book.cashAttoEth += cashAttoEth',
        '_syncFeeMode(bookId, book)', 'emit SettlementBookRepaired(bookId, cashAttoEth)',
    ], 'Unexpected top-up writes')
    repair = statements(SETTLEMENT, '_repair')
    require(repair[:6] == [
        '(uint256 demand, , , , ) = ledger.totals(bookId)',
        'uint256 required = ledger.requiredCash(bookId)',
        "require(required > demand, 'No settlement deficit')",
        'cashAttoEth = required - demand',
        "require(cashAttoEth <= maximumCashAttoEth, 'Settlement deficit exceeds maximum')",
        'Collateral.pull(collateralToken, msg.sender, address(this), cashAttoEth)',
    ] and repair[6] == 'ledger.topUp(bookId, cashAttoEth)', 'Unexpected repair sizing')
    require(statements(SETTLEMENT, 'createChildUniverse')[5] ==
            'bookId = ledger.createChildBook(_bookId(sourceUniverseId), parentContributionAttoEth + repairAuctionCash)',
            'Unexpected child funding inputs')
    initialization = statements(SETTLEMENT, 'createChildUniverse')
    require(initialization[6:] == [
        'universes[childUniverseId].bookId = bookId',
        'ledger.setFeeClock(bookId, nativeTimestamp)',
        'if (finalAfter != 0) { (, uint64 frozenBookId) = ledger.scaledQuestion(bookId, fixedQuestionId); '
        'if (frozenBookId == 0) { (, , , uint48 timestamp, ) = ledger.totals(bookId); '
        'ledger.scheduleFinality(bookId, fixedQuestionId, finalAfter, timestamp, 0); } }',
    ], 'Unexpected child clock/finality calls')
    require(statements(SETTLEMENT, 'topUp') == [
        '(, SecurityPoolCapitalLedger capital) = _unforkedCapital(universeId)',
        'capital.checkpoint()',
        'uint64 bookId = _bookId(universeId)',
        '(, , , uint48 timestamp, ) = ledger.totals(bookId)',
        'if (ledger.freezeMatured(bookId, timestamp) != 0) capital.checkpoint()',
        'cashAttoEth = _repair(universeId, bookId, capital, maximumCashAttoEth)',
        'capital.checkpoint()',
    ], 'Unexpected public top-up order')
    # The published binder checks both pricing reads, the branch test and scale.
    return binding.emit_lean(sources, output), '''import Inv46
namespace ChildFunding
open Inv46

def put {α : Type} (slots : Nat → α) (id : Nat) (value : α) : Nat → α :=
  fun key => if key = id then value else slots key

structure Storage where
  lastId : Nat
  cash : Nat → Nat
  units : Nat → Nat
  carry : Nat → Nat
  target : Nat → Target

def read (s : Storage) (id : Nat) : Book :=
  ⟨s.units id, s.cash id, s.carry id, s.target id⟩

def scaledUnits (s : Storage) (id : Nat) := s.units id

def requiredCash (s : Storage) (id : Nat) :=
  required (s.units id) (s.target id) (s.carry id)

abbrev cashFunded (s : Storage) (id : Nat) : Prop := s.cash id ≥ requiredCash s id

abbrev runoff (s : Storage) (id : Nat) : Prop := s.cash id < requiredCash s id

def childTarget (s : Storage) (id : Nat) : Target :=
  if s.units id ≠ 0 ∧ requiredCash s id ≤ s.cash id then ⟨s.cash id * scale, s.units id⟩
  else s.target id

def requiredForkCash (s : Storage) (id : Nat) :=
  required (s.units id) (childTarget s id) 0

def createChildBook (s : Storage) (id amount : Nat) : Storage :=
  let fresh := s.lastId + 1
  let s := { s with lastId := fresh }
  let s := { s with target := put s.target fresh (childTarget s id) }
  let s := { s with cash := put s.cash fresh amount }
  { s with units := put s.units fresh (s.units id) }

-- Child clock and optional same-timestamp zero-resolution-fee scheduling
-- project to no writes to these slots.
def initializeChild (s : Storage) (id parentCash auctionCash : Nat) :=
  createChildBook s id (parentCash + auctionCash)

def topUp (s : Storage) (id amount : Nat) : Storage :=
  { s with cash := put s.cash id (s.cash id + amount) }

def deficit (s : Storage) (id : Nat) := requiredCash s id - s.cash id

def repair (s : Storage) (id : Nat) : Storage := topUp s id (deficit s id)

end ChildFunding
'''


def main():
    constants, projection = project()
    lean = os.environ.get('LEAN', 'lean')
    require('version 4.36.0,' in capture([lean, '--version'], text=True), 'Expected Lean 4.36.0')
    with tempfile.TemporaryDirectory(prefix='inv46-child-') as scratch:
        directory = Path(scratch)
        (directory / 'Inv46Source.lean').write_text(constants)
        (directory / 'Source.lean').write_text(projection)
        for file in (HERE.parent / 'Inv46.lean', HERE / 'Proof.lean', HERE / 'Examples.lean'):
            (directory / file.name).write_bytes(file.read_bytes())
        environment = dict(os.environ, LEAN_PATH=scratch)
        for module in ('Inv46Source', 'Inv46', 'Source', 'Proof', 'Examples'):
            check = subprocess.run(
                [lean, '-DwarningAsError=true', '-o', module + '.olean', module + '.lean'],
                cwd=scratch, env=environment, stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT, text=True,
            )
            print(check.stdout, end='', flush=True)
            check.check_returncode()
            if module == 'Proof':
                expected = {
                    'untouched_allocated_write', 'child_writes', 'topUp_frame', 'repair_exact',
                    'funded_child', 'runoff_child', 'inherited_prefixes', 'snapshot_prefixes',
                }
                for name in expected:
                    prefix = f"'ChildFunding.{name}' "
                    reports = [line[len(prefix):] for line in check.stdout.splitlines()
                               if line.startswith(prefix)]
                    require(len(reports) == 1 and
                            (reports[0] == 'does not depend on any axioms' or
                             reports[0].startswith('depends on axioms: [')),
                            f'Missing or malformed axiom report for {name}')
            for line in check.stdout.splitlines():
                if ' depends on axioms: [' in line:
                    axioms = line.partition(' depends on axioms: [')[2].removesuffix(']')
                    require(set(axioms.split(', ')) <= {'propext', 'Classical.choice', 'Quot.sound'},
                            'Unexpected axiom: ' + line)


if __name__ == '__main__':
    main()
