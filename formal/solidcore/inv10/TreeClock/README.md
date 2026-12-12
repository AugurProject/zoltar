# INV-10 receiving-leaf tree clock

Baseline main `4e35331bccf864d51559617cd82986ab517b20bc`, compiled under the main 0.8.39 profile through the shared `compile_closure` in [../replay.py](../replay.py). Main has no formal tree, so this replay's proof inputs are pinned by content in [../dependencies.sha256](../dependencies.sha256). On main the claim path is `claimRepairAuctionBids` → delegate `claimBid` → auction `claimBid`, which owns the claimed flag; claim fees come from the cohort's per-lot accumulator.

[Tree.lean](Tree.lean) represents a batch root as a binary tree with the Solidity
price/position-ID order and a health tag on every node. The effective observed
epoch is the maximum along the root-to-leaf path. The observation field and
the separately stored mutation epoch combine through `Inv10.effective`.

- `remove` follows a current leaf path, pushes its ancestors root first, splices
  in the sibling and repairs from the grandparent upwards. It returns the
  detached leaf's touched stamp, including when that leaf was the root.
- `insert` pushes its descent path, creates an untagged two-leaf branch at the
  insertion point (or installs a lone root) and repairs the ancestors. The two
  rotations push both the node and pivot before relinking. The balance cases
  include both double rotations.
- `survivor` proves that any different position's effective row is present
  after the cohort detach and conditional reinsertion exactly when it was
  present before. The proof allows arbitrary overlap between the old and new
  paths. The source's remaining commitment selects the reinsertion or exhaustion
  branch.
- `insert_written` checks the source order where reinsertion uses the touched
  raw stamp and then writes the chosen epoch. Erasing raw leaf stamps preserves
  the resulting shape and internal tags across possible input stamps. Inserting
  with stamp zero gives an effective read of zero for the new occurrence, which
  establishes zero ancestor contribution for the actual insertion too.

[Claim.lean](Claim.lean) identifies the receiving row by position ID, using the
pre-edit representation and uniqueness to prove that the follow-up touch reads
the same observed epoch. `committed_receiving_epoch` applies
`CommittedClaim.merge_frame` to that derived input and proves represented
tree readback with the chosen observed epoch and mutation epoch.
`touched_in_distinct_batch` frames a different receiver root, and
`committed_reinsertion` works with the destination root selected by the
caller, including a batch change. A latest-stamped receiver that becomes
distressed may receive a smaller observed epoch. A healthy fresh merge can
stamp the mutation epoch through the ledger clear.

[History.lean](History.lean) derives `CohortHistory` from the valid or expired
seal and the ordered operating report sequence. The cohort clock is initialized
at epoch zero and follows the healthy reporting rule at the installed threshold.
`canonical_standalone_observation` applies that derived history at the
standalone claim. `canonical_adverse_suffix` derives consecutive epochs and
preservation of the first adverse timestamp from report acceptance.
`relapse_after_committed_merge` uses the actual `CommittedClaim` fresh
healthy merge clock, then derives the compensation start and elapsed time over
a finite adverse suffix at the merged threshold. The proof also covers a suffix
returning to an earlier adverse price. Display restart is carried by accepted
reports and does not enter the compensation start.

## Representation and remaining premises

- The typed AST bindings pin the Solidity operations and their ordering.
  Correspondence from Solidity storage to Lean is manual. A represented root
  has consistent parent and child links, valid position-to-node links,
  fresh branch IDs, correct cached heights and first keys, sorted keys, and unique position
  IDs. The paths in the claim theorem identify the cohort and receiver in the
  roots in effect when the respective touches run. The same-batch theorem uses
  the receiver's detached batch for reinsertion. For a transfer between batches,
  the destination root supplied to the reinsertion theorem must be the one
  chosen by the Solidity batch and reservation conditions.
- Successful calls supply the existing `CommittedClaim` operational and price
  premises, active cohort and live receiver, and in-range arithmetic. Solidity
  determines the residual commitment, threshold and legal batch membership.
  The proof projects successful tree edits and clock writes. It leaves fee
  arithmetic, retirement reservations and EVM execution outside that projection.
- The standalone history connection takes correspondence of the observed report
  with the replayed report and of the touched cohort clock with the fixed-threshold
  cohort execution. This is the boundary for projecting the index's healthy
  suffix writes and the intervening membership operations onto that leaf.
  The merge-relapse result uses a fresh healthy merge and an adverse suffix at
  the resulting fixed threshold, with the inherited floor bounded by the first
  adverse report time. It covers a sequence of report acceptances with no
  intervening clock-changing mutation.
- No global reachability, AVL validity, storage refinement, or Solc bytecode
  equivalence theorem is required by these local observations or established
  by this replay.

## Focused replay

```sh
python3 -IB formal/solidcore/inv10/TreeClock/replay.py \
  --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
  --solc /tmp/zoltar-solc-0.8.39
```

Replay checks the baseline compiler inputs and proof dependencies, binds the
typed AST clauses for the tree and claim operations, checks the activation
sources, and rebuilds the proof modules in an isolated temporary directory.
The axiom audit requires every named local theorem report and allows only
`propext`, `Quot.sound` and `Classical.choice`. The kernel checks the focused
examples for overlapping paths, rotations, a lower final stamp, and an
expired seal followed by adverse, healthy and adverse reports, and a fresh
healthy merge followed by a same-price relapse. This replay
uses no modules from the shared SolidCore cache.
