# INV-51 Auction tree height and claimed lots

This runner checks INV-51 on main `4e35331bccf864d51559617cd82986ab517b20bc`. Main merged
the bid engine into the clone `SecurityPoolRepairAuction` (#1923). The tree code
(`_before`, `_insert`, `_refresh`, both rotations, `_amount128`) is unchanged, so the
decoded-tree proof applies unchanged. The new clause about claimed winning lots after
finalization is proved in [Inv51Claims.lean](Inv51Claims.lean).

## Catalogue clause and coverage

[Catalogue](../../../docs/reference/invariants.html#inv-51) at `4e35331bcc`, verbatim:

> Every auction bid tree node has stored height 1 + max(leftHeight,rightHeight), children
> differing by at most one level, and subtree lots equal to left lots plus its own plus right
> lots. After finalization, its claimed winning lots equal the filled lots of the claimed bids
> in its subtree. Its traversal is ordered by minimum REP and then bid ID. The height of a valid
> tree of at most 2⁹⁶−1 bid IDs is at most 137, with a leaf at height one.

| Sentence | Theorem | Notes |
| --- | --- | --- |
| Stored height, balance and subtree lots | `catalogue` (`s.root.valid`), from `reachable_invariant` | The decoded tree of every reachable state. |
| Claimed winning lots after finalization | `claims_match` | Uses one premise discharged elsewhere; see the next section. |
| Traversal order | `catalogue` (`s.root.erase.ordered`) | Minimum REP, then bid ID. |
| Height at most 137, leaf at height one | `catalogue` (`s.root.height ≤ 137`), `maximum_height`, `exact_cutoff` | The ID cap is the uint96 `bidCount` bound. |

## Claimed winning lots

After finalization the tree is frozen: `submitBid` requires `block.timestamp < closesAt()`, and
`finalize` requires `block.timestamp >= closesAt()` and runs once. `claimBid` (lines 275-290)
marks a bid claimed once. When `previewBid`'s filled lots `f` are positive, it walks from the
root, adds `f` to `claimedWinningLots` at each node, stops at the bid, and otherwise descends by
`_before(bidId, id)`. `walk` and `claimStep` project those statements.

`Claims` is the history from finalization. It has three constructors:

- **start:** at finalization no counter has been written. A bid claimed before finalization
  has zero filled lots at finalization.
- **claim:** a first claim of a registered bid.
- **unchanged:** repeated claims, refunds, views and reverts, which write neither flags nor
  counters.

`walk_matches` proves that one first claim preserves the exact per-subtree sums. It uses the
ordered tree with distinct IDs, which the decoded-tree invariant supplies. The bid lies in the
left subtree exactly when it precedes the node, so the walk visits exactly the nodes whose
subtree contains the bid. `claims_match` proves that every node's counter equals the filled
lots of the claimed bids in its subtree, for every such history.

The **start** premise needs a cross-invariant argument. Before finalization, `bidPosition`
returns zero fill and only a settled bid can be claimed. A bid settles before finalization only
with a positive `earlyRefundAttoEth`. By INV-54 (`inv54/Current`, `public_catalogue`), such a
bid fills zero lots at every close with cap at most `targetLots` and any aligned floor, which
includes `finalize`'s operands. A cancelled or unopened auction fills nothing. The filled lots
are `previewBid`'s values on the frozen book and the stored `clearing`, which only `finalize`
writes. The writer census below checks that.

## Source correspondence

[check.py](check.py) compiles the main compiler profile with solc 0.8.39 and pins every file of
the auction's 79-file import closure, and the catalogue, to the main blobs. It then checks:

- the exact INV-51 property text;
- the statements of `_rotateLeft`, `_rotateRight`, `_insert`, `_before`, `_refresh`,
  `_amount128`, the leaf and root writes of `submitBid` and its deadline, `finalize`'s guard,
  `claimBid`, `bidPosition` and `previewBid`'s fill;
- a storage writer census: every write in the auction's function bodies, through state
  variables or any storage-pointer local, must be one of the audited writes. Only `claimBid`
  writes `claimedWinningLots`, and only `finalize` writes `clearing` and `finalized`. The
  contract has no inline assembly or `delegatecall`;
- the compiler storage layout: `bidCount` at slot 11, `bids` at slot 17, `nodes` at slot 19
  and `root` at slot 20. A node has its links and height in its first word and
  `subtreeLots`/`claimedWinningLots` in its second.

| Production source | Checked model |
| --- | --- |
| `submitBid` | `Auction.submit` increments `bidCount` under the uint96 cap, gives the new bid that ID, writes the leaf's height 1 and lots, and publishes `_insert`'s root. The projection abstracts the admission and collateral checks. |
| `_before`, `_insert`, `_refresh`, rotations | `Stored.insert`, `Stored.repair`, `Stored.refresh` and the stored rotations, as before; `encoded_insert` connects them to the AVL proof. |
| `finalize`, `refundBid`, `claimBid` | They write only `finalized`/`clearing`, `settled`, and `claimed`/`claimedWinningLots` respectively. These are outside the decoded tree. `claimBid`'s counters are the subject of `claims_match`. |

[test_check.py](test_check.py) applies mutations to the claim path, the tree code, the writer
census and the layout on in-memory copies, and checks that the binding rejects each one.

## Run

```sh
LEAN=/path/to/lean SOLC_039=/path/to/solc-0.8.39 python3 -B formal/solidcore/inv51/check.py
SOLC_039=/path/to/solc-0.8.39 python3 -B formal/solidcore/inv51/test_check.py
```

The checker builds the INV-51 modules in a temporary directory with warnings as errors. It
audits the listed theorems against `propext`, `Classical.choice` and `Quot.sound`. The
decoded-tree modules are byte-identical to the reviewed sources other runners pin through
`reviewed_sources.py`.

## Historical sub-runners

The [storage](Storage/README.md), [insertion](Insertion/README.md), [frame](Frame/README.md),
[committed](Committed/README.md) and [refresh](Refresh/README.md) proofs connect packed field
writes and committed calls to the decoded model on the earlier engine. They remain pinned to
their historical revisions and are historical evidence only. On main, the decoded-model
correspondence above rests on the statement checks and the writer census, not on those
packed-storage proofs.
