# INV-54 public early-refund eligibility

This proof addresses the literal [INV-54 catalogue entry](../../../../docs/reference/invariants.html#inv-54)
at `6cbd126b8ccd468735593434ee3197c4737656c9`. An existing, unsettled bid
in an open auction has a positive `earlyRefundAttoEth(uint256)` result
exactly when it would receive zero lots at the original maximum raise and
floor zero. Once excluded, it receives zero lots after any further
admissions and at every cap up to the original and every nonnegative floor.
A successful early refund leaves the bid in the raw book.

## Source argument

The proof starts with the controller-created engine and the first successful
`open`. Default initialization gives an empty bid mapping, zero root,
and zero counter. The engine start writes the lot size, cap, inventory,
grid, deadline and maximum admissible bid. Its lot-size guard supplies
positivity. The controller's one-shot opening and the engine's controller
restriction keep those operands fixed. In particular the target and lot
size forwarded by `open` include any adjustments made in its loop.
Here “open” means initialized and unfinalized, including the cut after the
bidding deadline and before finalization.

| Writer | Effect on the eligibility proof |
| --- | --- |
| `submitBid` | On success, the price and lot count are positive, the per-bid escrow fits uint128, and the counter check makes the incremented uint96 ID lossless. The full uint256 ID returned to the caller is the same key used to store and find the row. The leaf uses `_amount128`. Each nonempty insertion return either refreshes the root or returns a rotated root refreshed by the rotation helper. Successful checked stores therefore give the inserted root's uint128 lot bound. |
| Open `refundBid` | Sets the selected settlement flag and updates the withdrawal counter. The owner, price, lots, tree links, subtree lot caches, opening terms and other rows remain available to rank and close. |
| `finalizeUnopened` | Requires an uninitialized engine. It cannot reach an opened book. Its controller route runs at or after the deadline, while opening requires time strictly before it. |
| Opened `finalize` | Re-evaluates the preview at the forwarded cap and floor, stores clearing, and marks the engine finalized. After that deadline the submission guard prevents further inserts. |
| `allocateAndRemoveFees` and finalized `refundBid` | The fee path requires a finalized position. Fee writes affect ownership accounting and the fee flag. Finalized refunds affect settlement and withdrawals. Both leave the raw tree, rank, owner and stored clearing available to position reads. |

The writer census is closed for the pinned engine and its controller.
The controller creates that engine with itself as the immutable writer
authority. Its open, submit, refund and finalize routes share the
non-reentrancy lock. The fee route can only succeed once the engine is
finalized and is neutral to these projections. Read-only calls are neutral.
An enclosing revert discards even successful nested engine writes. A caught
child revert discards that child's writes. The history covers committed open
cuts, including when a collateral or registration call fails after an
attempted mutation. No token balance model is needed for the rank argument.

[`Eligibility.lean`](Eligibility.lean) treats the mapping as a logical
function of the full key and projects successful insertion onto the existing
INV-51 checked insertion model. `returned_key` locates the actual admission
edge that assigned a visible key. `identity` proves its range, positive
minimum and size, and escrow bound. `History.facts` keeps the exact row for
every old key and proves rank monotonicity for every old bid. Insertion
permutes the old entries plus the new row. The rank grows by the newcomer’s
lots precisely when it sorts before the target. Ordering uses the immutable
pair (minimum REP per lot, bid ID), so equal-price bids arriving later
contribute zero to an earlier bid's rank.

The original maximum raise is the opened target in lots multiplied by the
fixed collateral value of a lot. At the quote cut, the engine uses capacity
`min(originalCap, inventory / bid.minimum)`. The traversal theorem
identifies the bid prefix with its raw rank and shows that the fresh
clearing count is at most that rank exactly when capacity is at most rank.
The positive bid size makes the clipped interval have zero length exactly
in that case. Equality at capacity gives a full-escrow quote. A rank
strictly below capacity gives a zero quote and a positive allocation.
Raising the floor replaces the divisor with `max(bid.minimum, floor)`;
reducing the cap lowers the other argument to `min`. Neither can raise the
threshold, while later admissions can only raise rank.

[`PublicReads.lean`](PublicReads.lean) reuses the committed-history
`quoteAt` and `fillAt` reads, the represented preview, and the successful
finalization readback. The pinned quote body reads the same full-key row and
the opening scalar operands. The sale route forwards the opening target
and the floor from `_lotFloor`. The cancellation route forwards zero for
both. The preview cap-zero shortcut returns zero and the fresh preview
enforces grid alignment before that shortcut. The arithmetic result
quantifies over every natural floor, including floors that a Solidity
preview would reject. The zero-floor comparison is a counterfactual
engine close on the quote book. It does not require the controller to
choose floor zero or the timestamp to already permit actual finalization.

## Correspondence and residual scope

The passage from Solidity to the logical model is a source argument. The
pinned AST census and body checks anchor the relevant reads, writes and
routes. Lean derives reachability, rank, the threshold and both clauses
from the projected writes. The admission relation deliberately allows
more steps than production by omitting the external funding, fork,
deadline, admission-exclusion and other guards. Refund steps likewise
project only the successful settlement effect. This overapproximation
leaves the proof independent of token transfers, feed arithmetic and
fork eligibility.

The committed claim concerns this controller/engine pair and ordinary
Solidity logical storage and call rollback. Block timestamps are fixed
within an invocation and nondecreasing across committed cuts. A successful close or payout
requires the actual enclosing invocation to commit. A provisional callback
observation from a call that later reverts is outside the committed
comparison. The packed readback additionally takes the corresponding
snapshot and row reads, and for finalization takes mapping separation and
the successful execution projection. The latter is a separate premise
when relating the modeled write to concrete storage with callbacks.
The logical rank and allocation ignore fee-only changes from those callbacks. The uint96 readback is used only
after identifying the original full key. The source argument does not
assume global injectivity of physical storage hashing. Bytecode, ABI
transport, concrete token behavior and gas are outside the logical model.
A positive quote establishes eligibility, while payment additionally
requires the owner, recipient and transfer checks.

## Focused replay

Use Python 3, Lean 4.36.0 and native solc 0.8.35+commit.47b9dedd.

```sh
LEAN=/path/to/lean SOLC=/path/to/solc python3 -IB formal/solidcore/inv54/Eligibility/replay.py
```

The replay binds the exact pinned claim and Solidity source closure,
checks the typed writer census and public read operands, then builds the
Lean import closure in scratch with warnings as errors. It checks the
exact axiom sets in [`axioms.txt`](axioms.txt). It runs no historical fixtures,
external transaction tests or repository suites.
