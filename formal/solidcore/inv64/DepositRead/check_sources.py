"""Check the deposit projection against native solc ASTs for the pinned tree."""

from contextlib import redirect_stdout
import importlib.util
from pathlib import Path
import re
import sys


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def check(sources, compiled):
    files = {entry['id']: key for key, entry in compiled.items()}
    contracts = {
        node['name']: node for key, entry in compiled.items()
        if key.startswith('contracts/') and '/openOracle/' not in key
        for node in entry['ast']['nodes'] if node['nodeType'] == 'ContractDefinition'
    }

    def normalized(fragment):
        return ' '.join(re.sub(r'/\*.*?\*/|//[^\n]*', '', fragment, flags=re.S).split())

    def member(contract, name):
        node, = [node for node in contracts[contract]['nodes']
                 if node.get('name') == name and 'body' in node]
        return node

    def fragment(node):
        start, length, file_id = map(int, node['src'].split(':'))
        return normalized(sources[files[file_id]].encode()[start:start + length].decode())

    def exact(contract, name, body, modifiers=()):
        node = member(contract, name)
        actual = fragment(node['body'])
        assert actual == normalized('{ ' + body + ' }'), (contract, name, actual)
        assert tuple(m['modifierName']['name'] for m in node.get('modifiers', [])) == modifiers
        return node

    def clauses(contract, name, *expected):
        body = fragment(member(contract, name)['body'])
        for clause in expected:
            _, found, body = body.partition(clause)
            assert found, (contract, name, clause)

    ledger = 'SecurityPoolCapitalLedger'
    state = 'SecurityPoolCapitalState'
    index = 'SecurityPoolCommitmentIndex'
    tree = 'SecurityPoolCommitmentTree'
    exact(ledger, 'nonReentrant', """
        _requireInitialized();
        require(!entered, 'Capital operation active');
        entered = true;
        _;
        entered = false;
    """)
    exact(ledger, '_requireInitialized',
          "require(address(commitmentIndex) != address(0), 'Capital not initialized');")
    exact(ledger, '_requireOpen',
          "require(!importing && zoltar.getForkTime(universeId()) == 0, 'Capital universe inactive');")
    exact('Zoltar', 'getForkTime', 'return universes[universeId].forkTime;')
    exact('SecurityPool', 'priceFeed', 'return factory.sharedPriceFeeds(address(this), universeId);')
    exact(index, 'operational', "require(!importsOpen, 'Commitment imports are open'); _;")
    exact(state, '_settleOwner', """
        require(owner != address(repairAuctionCohort.adapter), 'Materialize an individual repair auction bidder');
        Owner storage account = owners[owner].account;
        uint96 id = account.positionId;
        if (id == 0) return;
        (uint256 rep, uint256 ethFees, uint256 commitment) = commitmentIndex.claim(id);
        account.freeAttoRep += rep;
        totalFreeAttoRep += rep;
        retirementCashAttoRep -= rep;
        account.feesAttoEth += ethFees;
        if (commitment == 0) account.positionId = 0;
    """)
    exact(index, 'claim', """
        _touch(id);
        Position storage position = positions[id];
        Node storage leaf = nodes[position.node];
        if (leaf.retired && !position.retiredRepClaimed) {
            releasedRep = leaf.rep;
            position.retiredRepClaimed = true;
        }
        ethFees = leaf.ethFees;
        leaf.ethFees = 0;
        if (!leaf.retired) commitment = leaf.commitment;
    """, ('onlyCapitalLedger', 'operational'))
    exact(index, 'accountOf', """
        Position storage position = positions[id];
        if (position.node == 0) return account;
        Node storage leaf = nodes[position.node];
        account.owner = position.owner;
        account.batch = position.batch;
        account.maxHealthyPrice = leaf.price;
        account.remainingCommitment = leaf.retainedCommitment;
        (bool retired, uint256 ethFees) = _preview(position.node);
        account.ethFees = ethFees;
        if (retired) {
            if (!position.retiredRepClaimed) account.releasedRep = leaf.rep;
        } else {
            account.rep = leaf.rep;
            account.commitment = leaf.commitment;
        }
    """)
    exact(tree, 'healthEpoch', """
        uint256 cursor = positions[id].node;
        while (cursor != 0) {
            Node storage node = nodes[cursor];
            if (epoch < node.healthEpoch) epoch = node.healthEpoch;
            cursor = node.parent;
        }
    """)
    clauses(tree, '_touch', 'uint256 cursor = positions[id].node;',
            "require(cursor != 0, 'Unknown commitment position');",
            'path[depth++] = cursor;', 'while (depth != 0) _push(path[--depth]);')
    clauses(tree, '_preview', 'retired = nodes[leafId].retired;', 'ethFees += node.ethFees;',
            'Math.mulDiv(ethFees, nodes[node.left].commitment, node.commitment)',
            'ethFees = child == node.left ? leftEth : ethFees - leftEth;')
    exact(tree, '_push', """
        Node storage node = nodes[id];
        if (node.left == 0) return;
        Node storage left = nodes[node.left];
        Node storage right = nodes[node.right];
        if (node.healthEpoch != 0) {
            if (left.healthEpoch < node.healthEpoch) left.healthEpoch = node.healthEpoch;
            if (right.healthEpoch < node.healthEpoch) right.healthEpoch = node.healthEpoch;
            node.healthEpoch = 0;
        }
        if (node.ethFees != 0) {
            uint256 ethAmount = Math.mulDiv(node.ethFees, left.commitment, node.commitment);
            _addFees(left, ethAmount);
            _addFees(right, node.ethFees - ethAmount);
            node.ethFees = 0;
        }
    """)
    clauses(ledger, '_checkpointAccounting', 'checkpointing = true;',
            'checkpointCapitalFees(universeId(), uint48(Math.min(effectiveTime(), priceValidUntil)))',
            '_creditEarnings(feeStreams.checkpoint() + resolutionFeeStreams.checkpoint());',
            'checkpointing = false;')
    clauses('SecurityPoolServices', 'checkpointCapitalFees', 'require(msg.sender == address(capital)',
            'settlement.checkpointUniverse(universeId, nowTime)', '_creditUniverse(universeId, fees, demand);')
    clauses('SecurityPoolServices', '_creditUniverse', '_creditTimedFees(capital, fees)',
            'capital.synchronizeDemand(demand);')
    clauses('SecurityPoolServices', '_creditTimedFees', 'capital.creditDeferredTimedFees(amount);')
    clauses(ledger, 'creditDeferredTimedFees', 'pendingServiceCash += cash;', '_creditEarnings(cash);')
    clauses(ledger, '_creditEarnings', 'pendingBurnCash += commitmentIndex.creditProportionalFees(conservativePrice, ethAmount);')
    clauses(index, 'replace', "require(!leaf.retired && leaf.commitment != 0, 'Position is not live');",
            'require(commitment <= leaf.commitment', 'leaf.rep = rep;', 'leaf.commitment = commitment;',
            'leaf.price = maxHealthyPrice;', '_reinsert(position);')
    clauses(index, 'observeHealthy', 'uint64 epoch = ++healthObservationEpoch;',
            'observedPrice = price;', '_observeHealthy(roots[0], price, epoch);')
    print('Bound deposit settlement, index read, checked cash debit and replacement')


def main(root, work, solc):
    rescue = load('rescue_binding', root / 'inv64/CanonicalRescue/bind.py')
    history = load('history_binding', root / 'inv64/SupplyHistory/check_sources.py')
    sources, compiled = rescue.compile_sources(solc)
    rescue.check_dispatch(sources, compiled)
    history.check_readers(sources, compiled)
    check(sources, compiled)
    rescue.inv64.BASELINE = rescue.BASELINE
    with (work / 'Inv64Source.lean').open('w') as generated, redirect_stdout(generated):
        rescue.inv64.bind(sources, compiled)


if __name__ == '__main__':
    main(Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3])
