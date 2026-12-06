# INV-54 quote cut

[INV-54](../../../../docs/reference/invariants.html#inv-54) at
`f667349ae68c2b343c21f945979c6a265c50a6d6` states:

> For an existing unsettled bid in an open auction, immediate early-refund
> eligibility is equivalent to receiving zero lots if bidding stopped now and
> the engine closed at its original maximum raise with floor zero. Once this
> most favorable close cannot include the bid, extensions of bidding, a higher
> floor, or a smaller raise limit cannot restore it.

[Inv54QuoteCut.lean](Inv54QuoteCut.lean) proves both clauses at the projected
engine quote. The history starts at the committed controller opening. Its
engine start arguments give the original cap, inventory, lot value, deadline
and grid, and the packed snapshots carry those terms through the read and
later operations. The positive lot size, nonzero grid and target bound follow
from the successful start checks. Freshness follows from the snapshots.

The public quote takes a uint256 key. The proof follows the nonzero owner at
that exact key backward until it reaches the successful submission that
returned it. This supplies both the earlier receipt and the internal uint96
ID with the same full value. The settled byte is read at the same key. The
inherited committed-history theorem derives a positive bid minimum and a
bounded refund product from admission. It computes the checked prefix and
quote from the represented book, and equates a positive quote with zero lots
in the packed preview at the engine's stored target and floor zero.

The suffix starts at the very same occurrence, memory, tree and refund log.
Admissions may move the bid's prefix and rotate the tree. Open refunds may
change the settlement byte while retaining the raw bid. Exclusion holds for
all natural floors and caps up to the original target. The last conjunct
also computes zero fill from a successful packed engine preview at every such
uint256 cap and grid-aligned uint256 floor. It uses no finalization receipt,
controller closing quote or post-finalization write.

## Remaining source correspondence

- The receipt interpretation must authenticate the deployed controller and
  engine, the controller's start call and the exact opening and submission
  arguments, balance observations, full return IDs, refund sends and
  enclosing commits. The quote invocation must read the engine at the
  indicated boundary with its original uint256 calldata. Lean computes the
  projected result of the quote body. ABI dispatch, sufficient gas and the
  correspondence between that projection and the EVM return remain external.
- The journal must account for every relevant committed writer, in order,
  from opening through the later cut. Intervening operations omitted from
  it must frame the projected state. Each opening, admission and refund
  needs the packed snapshot and local transition correspondence in
  [PublicHistory](../../inv18/PublicHistory/README.md), including the
  controller guards and the tree insertion, cache and row frames.
  Failed or rolled-back calls contribute no committed changes.
- The mapping base must be the Solidity padded-key mapping computation for
  the selected engine. The observed full key's owner must be zero at
  opening and be preserved across other-key submissions and refunds.
  These are pointwise storage facts, in addition to the represented
  tree and local frames. No global hash injectivity premise is used.

The quote classifies eligibility by a positive amount. Paying the refund
also requires an authorized caller, a valid recipient and completion of the
withdrawal and transfer.

## Focused replay

```sh
LEAN=/tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
SOLC=/tmp/zoltar-solc-0.8.35 \
python3 -IB formal/solidcore/inv54/QuoteCut/replay.py
```

The driver reads Git objects at `f667349ae68c2b343c21f945979c6a265c50a6d6`
and the inherited CommittedHistory baseline `df6eec285c595010382aa7bed1ec0fae2342bc06`.
In a shallow checkout, fetch missing objects with the following command.

```sh
git fetch --depth=1 origin f667349ae68c2b343c21f945979c6a265c50a6d6 df6eec285c595010382aa7bed1ec0fae2342bc06
```

Before loading any repository checker or generator, the driver verifies its
source and input manifests against that revision. It runs the inherited
CommittedHistory binding from that revision's Git object, because later
revisions of that driver change only its own replay closure. It binds the literal catalogue, canonical controller and engine,
start guards, full-width key and packed source layout. It rebuilds the pinned
Lean dependency closure and the quote-cut module with warnings as errors,
then checks the reported axioms against the inherited allowlist.
