# INV-54 engine history

This package uses the controller, engine, catalogue and committed proofs at
`4d1c70a49e`. `EngineHistory.catalogue` starts with
`OpeningWrites.Represented` and two source histories with the same quote
boundary. It constructs the QuoteCut segments, the packed insertion
representation, the reachable book and the refund log. An existing
unsettled bid at that boundary is the domain of the literal. The engine
is initialized and unfinalized, so an early refund can occur after the
bidding deadline. Its full
calldata word is proved to be the word returned by an earlier admission.
The quote produces the checked ABI word, and that amount is positive
exactly when the original-target, floor-zero preview gives the bid zero lots.

The second history may contain refunds and further admissions, including
rotations. The catalogue returns the later packed bid-prefix computation
and uses that same rank in the allocation formula. Exclusion holds for
every natural floor and every cap through the original target. On a successful packed preview at the later open
boundary, the floor must be aligned with the opening grid and the cap
must be within the opening target. This follows from the guard order,
including at cap zero. An unaligned floor reverts on that path. The
finalized preview has a different entry branch which returns stored clearing
without evaluating the grid guard.

The terminal clause composes the recovered bid origin and the continuation
of those same two histories with `CommittedHistory.committed_position`.
For a successful and committed finalization at the end of the continuation,
it reads back the committed clearing and shows that a positive amount in
the earlier ABI quote implies zero filled lots in the selected bid's
finalized position. The position uses the same full admission key and the
owner at the quote boundary. The clause covers both the eligible sale and
the ineligible zero-cap cancellation.

## Source operations and frames

| Operation | Committed effect at this boundary |
| --- | --- |
| Controller `open` and engine `startRepairAuction` | `OpeningWrites` derives the opening projection from the six scalar stores. The controller's `opened` guard prevents a second start. |
| Controller and engine `submitBid` | `AdmissionWrites` supplies the exact insertion, full return key, other-key owner frame and next packed insertion representation. A separate sentinel lemma derives its unchanged record across deposit, leaf creation, insertion, root publication and bidder-index tail. |
| Open `refundBid` | The controller forwards the full key, caller and recipient. The engine requires ownership, an unset settled byte and a nonzero recipient, then uses the positive result of the same full-key quote. The only engine stores set the settled byte and increment withdrawn collateral. A completed send requires the checked balance comparisons and the enclosing call's success. |
| Read-only calls | Preserve all engine words. |
| Reverted enclosing calls | Discard all attempted engine changes, including changes in successful child calls. A separately caught child revert frames only that child. |
| `finalizeUnopened` | Requires an uninitialized engine. The opened history begins with a nonzero deadline. |
| Opened `finalize` | Publishes clearing and sets the finalized flag. This is the terminal boundary for the open-prefix preview. The committed closing proof accounts for its stores and clearing readback. |
| Finalized `refundBid` and `allocateAndRemoveFees` | Use `previewBid`, which requires the finalized flag. They are outside the open prefix. No route clears the flag. |

`RefundStep.settle_frame` gives the entire word at every address other than
the two store addresses. The header mask preserves all bits except the
settled byte, including the owner and fees byte. The other-key owner
frame follows even without comparing the two header addresses. Scalar,
node and bid-lane separation give the stronger frames for the tree,
insertion representation and different bids' settlement bytes.
`RefundRoute.public_result` equates the send amount and ABI return with the
positive full-key quote used by the refund. `sendGuard` checks the same
two uint256 additions as `Collateral.send`. The post-send recipient balance
equals its pre-send balance plus the amount, and the post-send engine
balance plus the amount equals its pre-send balance. `RefundRoute.balance_deltas`
derives the exact recipient credit and engine debit from those comparisons.
The refund step recovers the narrow ID from admission, then constructs
the Payment and QuoteCut refund edge using an authenticated send observation
at that auction, occurrence, key and recipient.

The finite set of tracked keys can consist of the view key and the full
calldata keys of the refunds in the two histories. Separation is required
at those key addresses, together with the inherited narrow-record
separation. No global injectivity for Keccak on uint256 calldata is used.
The occurrence numbers index committed open mutations. Read-only calls
and enclosing reverts leave that index unchanged.

## Remaining execution correspondence

The source history is built from authenticated observations. Opening and
submission still take the published source projections, including
controller funding and fork guards, the successful admission guard
evaluation, ordered insertion writes and the bidder-index tail footprint.
Refund observations supply the checked open-branch evaluation, ordered
balance reads of the configured collateral token for the recipient and
engine, successful safe transfer, forwarded return and enclosing commit.
The commitment premise for finalization covers the full enclosing call,
including the raised-collateral send on a positive sale. The position is
the finalized bidder and filled-lots projection of `previewBid`.
Whole-contract interpreter execution of the routers, finalization and
external token calls remains an execution correspondence premise.
The quote uses the existing checked SolidCore wrapper. The fresh preview uses the existing checked-arithmetic
source projection and the compiler-bound layout and guards.

Relating these observations to a deployed transaction requires the
actual call tree, storage separation at the relevant physical addresses,
complete chronological coverage, and the matching quote runtime and
calldata. Deployed correspondence still requires external account and token behavior,
gas, and bytecode refinement. Post-finalization settlement and fee allocation
belong to the finalized lifecycle.

## Focused replay

Use the [QuoteRead compiler revision](../QuoteRead/README.md#focused-replay) and
the Git objects required by the inherited replays. The driver exports the
committed dependencies into scratch, so unrelated worktree changes are
excluded. It verifies source identity and compiler layout, the public
writer census and routing, exact refund body and ABI, the resolved send
and safe transfer calls, checked balance guard, terminal writes and
position reads, and preview guard order. It then compiles the focused Lean closure with warnings
as errors and checks each named axiom set in [axioms.txt](axioms.txt). The
source-history induction uses only the standard Lean axioms. The ABI
result and executable fixtures also use `Lean.ofReduceBool` and
`Lean.trustCompiler` from the native checks.

From the repository root, keep `SOLIDCORE` exported by the linked setup and put its specified toolchain on `PATH`.

```sh
python3 -IB formal/solidcore/inv54/EngineHistory/replay.py
```

The executable fixtures exercise a displaced one-lot bid, its exact
settled and withdrawal words, the zero quote after payment, a later
rotation, the distinct full-width key with the same low 96 bits, and the
zero-cap preview with aligned and unaligned floors. Balance fixtures check
both exact deltas, rejection of either mismatch and rejection of overflow
in either comparison. The caller fixture applies the catalogue to the
concrete displaced and rotated snapshots under projected history and
separation premises. It computes the later rank of two, uses it in the
zero-allocation formula, and applies the terminal clause to a one-lot
sale and a zero-cap cancellation.
