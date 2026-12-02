# INV-18 ordinal lookup

[`represented_lotAt`](LotAt.lean) checks the source-level execution model
of [`_lotAt`](../../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L406)
at checkout `c11e5e56f5`. For a reachable INV-51 tree represented by
the packed storage snapshot, supply a uint256 ordinal from 1 through
the root's cached raw lot count, inclusive. The lookup returns the
zero-extended bid ID for the unique entry satisfying

```text
rank(bid) < ordinal ≤ rank(bid) + bid.lots
```

Here `rank` is the same INV-54 sum of lots of preceding bids. The
inorder list is strictly sorted by (minimum REP per lot, bid ID), so
equal-price bids occupy intervals in submission ID order. The proof
equates the list's total demand with the tree weight and the traversal
with a linear selection over that list.

At each visit, the left-child cache is the number of lots in the left
interval. An ordinal equal to that cache descends left. An ordinal
above the cache and at most the cache plus own lots returns the current
bid, including at the upper endpoint. A larger ordinal descends right
after subtracting both intervals. A zero-weight interval contains no
positive ordinal. The right residual is positive and at most the right
subtree's weight. The left branch preserves the positive ordinal and
bounds it by the left subtree's weight.

Each child descent reduces the represented height. Fuel equal to the
root height suffices, including the return visit, and the INV-51 AVL
bound gives at most 137 visits. Every reached cursor is nonzero.
The uint128 bound on total raw lots bounds the ordinal and both
evaluations of the checked left-plus-own addition at every visit.
The right-branch comparison gives strict room for the checked
subtraction. The checked arithmetic helpers agree with unsigned
256-bit word operations on successful inputs.

## Boundaries

The fixed snapshot and mapping-base function are supplied. The reused
INV-54 representation ties the actual packed root and child links,
bid reads, and raw lot caches to the INV-51 tree. A missing child has
key zero and a zero raw lot cache. The proof bounds visits by the
represented tree height and the lookup itself never reads a height
field. Success is proved for positive in-range ordinals, which
excludes empty books. The model describes read-only source execution.
Caller guards, funding and settlement, establishment of the snapshot
from concrete transactions, bytecode, and gas are outside the claim.

See the [source-only INV-18 replay](../README.md#replay) to verify this proof.
