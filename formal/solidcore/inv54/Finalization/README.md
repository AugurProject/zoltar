# INV-54 finalization readback

[Inv54Finalization.lean](Inv54Finalization.lean) extends
[ClosingRead](../ClosingRead/Inv54ClosingRead.lean) at baseline `f244fadbfe`.
The opened engine finalization model checks the caller and deadline, runs the
INV-18 fresh preview on the pre-write storage, assigns `clearing`, sets
`finalized`, and performs the checked `withdrawnCollateral` increment when
raised collateral is nonzero. The event between the flag write and the
increment has no storage effect. The clearing assignment is modeled by its
member cells in declaration order.

`successful_readback` derives the stored clearing, including the fill, from
the successful transition. It proves that the post-write finalized preview
returns that clearing for any arguments. It also proves that the three bid
words and the root-based prefix traversal agree across the transition, using
disjointness from the written scalar cells.

`quote_refund_then_position` uses that transition to discharge the modeled
close-success premise in ClosingRead. The engine deadline guard and fresh
preview give the deadline and floor checks, including on the zero-cap path.
The resulting lifecycle recorded fill equals both the stored fill and the
canonical closing count. For a successfully refunded bid, the preserved
owner, size and prefix give the finalized position projection of that
bidder with zero lots.

## Remaining premises

- The opening and pre-write engine snapshots must represent their respective
  auction books and observed reads. Admission history, extension, successful
  setup bounds and refund, and the same bid key, owner and size must match
  the concrete calls. The controller and engine must agree on opening terms
  and deadline. The controller supplies the actual eligibility and quote
  floor, and its authorized opened branch must call the engine with the
  selected cap and floor.
- The concrete mapping cells used for the bid and prefix reads must avoid
  the scalar write cells after modular slot addition. The proof uses the
  same mapping base before and after the write.
- The modeled transition must match a successful committed execution.
  Transfer and callback behavior, controller finalization and custody
  operations, authorization and external call routing, rollback, ABI,
  compiler and EVM execution, and gas are execution links. The later
  finalized controller position must reach the same engine and observe the
  post-write snapshot. The position theorem projects bidder and lots from
  `previewBid`. Its complete checked arithmetic and successful return are
  execution premises.

## Focused replay

Use cached Lean 4.36.0 and native solc 0.8.35+commit.47b9dedd. The checker
reuses the INV-18/54 source and layout bindings and checks the additional
withdrawn collateral and bidder offsets. It rebuilds the proof import
closure through ClosingRead and audits the two finalization theorem roots.
The prerequisite INV-54 source comparison uses the local Git object
`86a319552b5cb8ad5c6d961e69246ee8a75ea9da`.

```sh
LEAN=/path/to/lean SOLC=/path/to/solc python3 -B formal/solidcore/inv54/Finalization/check.py
```
