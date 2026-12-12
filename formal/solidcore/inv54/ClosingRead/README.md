# INV-54 closing read

[ClosingRead](Inv54ClosingRead.lean), reviewed against `53878f6180`, extends
the published INV-54 composition with the INV-18 fresh clearing preview.
The extension imports [Composition](../Composition/Inv54Composition.lean)
and [PublicView](../../inv18/PublicView/PublicView.lean).

- `funded_read` specializes `PublicView.fundedRun_eq` to the closing
  root and zero offset. Admission history supplies positive bid minima
  and a reachable decoded tree. The uint128 root cache bounds checked
  additions, and the height bound gives 138 loop tests including the
  zero-cursor exit.
- `represented_close_read` uses `PublicView.represented_preview` to
  obtain the full clearing result. Its fill agrees with the funded read
  at nonzero cap. At zero cap the selected read is zero and the preview
  returns the default clearing.
- `quote_refund_then_position` feeds the preview's fill into the
  lifecycle finalization. A successful modeled close supplies floor
  alignment. The closing funded traversal discharges the nonzero-cap
  assumption in INV-54 Composition. The theorem preserves the quote and
  exclusion clauses and proves that a successful refund pays the full
  commitment, preserves the book, and leaves the bid settled. The close
  records the preview's fill, and the position returns the same bidder
  with zero lots.

The fresh closing snapshot supplies the book, opening cap, inventory,
lot value, grid and deadline. The selected cap is the stored target
or zero. The selected floor is the quoted uint256 word or zero. These
choices derive the numeric correspondence with the lifecycle and the
preview cap bound. The setup lot-value and target quotient guards imply
the preview's uint256 cash-product bound.

## Remaining premises

- The opening bid-prefix snapshot must represent the book at the quote
  and refund. The fresh closing snapshot must represent the later book at
  the engine preview, with the same mapping-base function and bid key.
  The concrete finalization must preserve the root, links, lot caches,
  minima and sizes that the position prefix reads. These premises link
  the modeled closing prefix on the fresh snapshot to the subsequent
  finalized position read.
- The fresh snapshot must have a clear engine finalized flag, a nonzero
  deadline and grid, and the lot-value and target bounds from successful
  setup. Its decoded terms must be the same terms used by the controller
  and by the earlier quote and refund. The authority, target owner and
  opening unsettled flag come from the lifecycle projection.
- The closing eligibility and quoted floor come from the controller.
  The concrete calls must realize the modeled admission history, refund,
  and close. The engine write must record the preview's clearing, and
  the position read must observe it and the same bid. Storage and
  transaction refinement, authorization, transfers, rollback, ABI,
  compiler and EVM execution, and gas remain runtime links.

## Reproduce from source

From the repository root, use Python 3, Lean 4.36.0 and native
solc 0.8.35+commit.47b9dedd. Use a Git checkout containing this extension.
The INV-54 source comparison reads commit `86a319552b5cb8ad5c6d961e69246ee8a75ea9da`
from the local Git object database. In a shallow checkout, fetch that commit
if the preflight fails:

```sh
git cat-file -e '86a319552b5cb8ad5c6d961e69246ee8a75ea9da^{commit}' ||
  git fetch origin 86a319552b5cb8ad5c6d961e69246ee8a75ea9da
```

```sh
LEAN=/path/to/lean SOLC=/path/to/solc python3 formal/solidcore/inv54/ClosingRead/check.py
```

The checker reuses the published source and layout bindings and rebuilds
the Lean import closure in a fresh temporary directory. It audits the new
theorems for Lean's standard axioms only. No prebuilt proof objects,
downstream INV-18 refund or eligibility modules, or historical suite are
required.
