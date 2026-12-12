# INV-54 production bid prefix

[The Lean proof](Inv54BidPrefix.lean) connects the pinned auction engine's
[`_bidPrefix` and `_before`](../../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L393)
to the represented INV-51 tree. For a bid in the inorder entries of a
reachable represented auction, `represented_prefix` returns the sum of
the raw lots of every bid ordered before it. Order is lexicographic on
minimum REP per lot and bid ID, so bids with the same minimum rank by
submission ID. The result is the same `Inv54.rank` used by the catalogue.
The rank proof uses sortedness and unique IDs and holds even at zero
price or zero lot size.

The traversal starts with the packed root and a zero accumulator.
It uses the packed child links and left-child cache, and reads the
current and target bid prices from the bid mapping when comparing them.
`run_matches` proves agreement with `Inv54.bidPrefix` for a successful
modeled search. Each right step checks the sum of the left cache and
own lots, then checks the sum of that subtotal and the accumulator.
The return checks its addition separately. The invariant bounds
the accumulator plus the active subtree's total by the initial total
of at most `2^128 - 1`. Every checked addition therefore fits in
uint256. `add256_exact` relates the successful result to a 256-bit word.

Every descent consumes one unit of fuel and reduces the available
tree height. INV-51 derives height at most 137 from AVL balance and the
uint96 bid-count cap. A budget of 137 thus covers at most 136 executions
of the loop body plus the successful equality test. This is a traversal
bound in node tests. An empty child is represented by key zero with
zero cached lots, including the left child read at a reached leaf.
The production traversal tests only cursor equality. For an empty
root and target zero, `empty_zero` proves the final sentinel read returns
zero given its zero left link.

## Boundaries

The storage relation is a premise over a fixed snapshot. It requires the
actual root, links, per-bid reads and caches to represent the erased
INV-51 tree, including zero cache reads for empty children. The theorem
covers reached bids, whose IDs fit uint96 and are passed to Solidity as
zero-extended uint256 keys. Missing bids have no success or termination
guarantee here. The proof uses the supplied Solidity mapping-base
function and a source-level execution model.

Remaining obligations include deriving the snapshot relation from
production initialization and updates, handling frame preservation and
transaction rollback, and connecting this read to caller guards,
`_fundedLots`, refunds and finalization. The bound is independent of
EVM gas and bytecode execution.

## Verify

Run the [source-only INV-54 checker](../README.md#check-from-source) to compile the packed layout and check the prefix proof and its axiom roots.
