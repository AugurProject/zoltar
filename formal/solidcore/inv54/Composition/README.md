# INV-54 refund and position from represented snapshots

[`quote_refund_then_position`](Inv54Composition.lean) connects the
storage-backed bid prefix to the public lifecycle. The opening snapshot is
the open engine state at the quote and pre-finalization refund, after the
tracked bid has been admitted. The closing snapshot is the finalized
engine state serving the position read. Both traversals use the same
engine mapping-base function and uint96 bid ID, zero-extended when used
as a Solidity mapping key. The same entry fixes the ID, minimum price and
lot size throughout.

The admission histories derive reachability, positive price and lot size,
and retention of the exact entry in the later book. At each snapshot
`BidPrefix.represented_prefix` and the decoded tree traversal compute
the same rank. This supplies both prefix arguments to the lifecycle
lemmas with no caller-supplied prefix or rank equality. The opening
result supplies both the public quote and the refund. The quote is
positive exactly when the bid has zero fill in the counterfactual close
of that book at the opening cap and floor zero. The computed prefixes also establish that exclusion persists at every smaller
or equal cap and every natural floor in the later book. After successful refund
and finalization, the refund pays the full commitment and preserves the
raw book. The bid remains settled and the position read returns the same
bidder with zero filled lots.

## Remaining premises

- Each supplied memory snapshot must represent its actual book at the
  indicated read. The representation covers the packed root, child
  links, raw lot caches (including the empty sentinel), and per-bid price
  and lot-size words. The closing snapshot must represent the book
  used for finalization and retained for the position read. Establishing
  these facts from initialization, admissions, refund and finalization
  writes still requires storage refinement and frame preservation.
- The lifecycle projection still supplies the opened terms, target owner,
  unsettled flag at the opening read, successful refund and close, and
  recorded clearing state as used by the public position read. Linking
  those fields and the successful calls to the same concrete controller
  and engine, including transfer success and rollback, remains a
  premise. The proof uses the supplied mapping-base function.
- For a nonzero selected close cap, the actual `_fundedLots` return
  must agree with the decoded `funded` traversal at that cap, opening
  inventory, selected floor, finalization book and zero offset. At cap
  zero, the modeled preview records zero without a funded read. The
  quote's floor-zero close is counterfactual and uses the decoded book.
  The successful-close premise still covers the remaining preview
  computation and recording of the clearing fields.

## Verify

Run the [source-only INV-54 checker](../README.md#check-from-source) to build the composition and audit its theorem axioms.
