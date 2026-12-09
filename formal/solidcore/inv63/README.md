# INV-63 at main 4e35331bcc

Ported from the proof after #1880 at `932b90a9c3`. #1923 merged the bid engine into the
clone `SecurityPoolRepairAuction`, moved the per-bid claim flag from the ledger into the
auction's bid record, renamed materialization to claiming, and replaced the engine's fee
removal with a per-lot fee accumulator in the cohort. The Lean statements are unchanged:
the claim flag, fee credit and counter transitions they project keep the same meaning.

`Current.committed_export` takes the reachable entry history, the ledger return
with its actual payload, and the coordinator's successful choice suffix. It
derives a zero pending count and a matching claim receipt for every bid the
owner submitted. In the committed world the owner holds a nonzero position ID,
the entire returned choice equals the read at that ID, and the same call has
credited the owner's released REP and fees. A takeover between claim and
export can change that read. The separate `choice_rollback` theorem covers
an empty REP payload or a failed suffix.


`Current.revised_export` composes the prior bid-history induction with an
owner-account and commitment-index projection. Every submitted bid for the
exporting owner has a first claim, including a zero-fill bid. Activation of a
positive clearing allocates a separate index position for the adapter, leaves
its capital owner slot alone, and stores the returned ID, filled lots and
per-lot rates. `history_rates` derives agreement of both stored rates with the
activated clearing for every reachable allocated cohort. `positive_fill` uses
that agreement for the claim receipt and the actual receiver balances. A first positive claim debits that stored position and lot
balance and credits the recorded bidder’s settled position, creating one if
needed. The active cohort leaf must cover both positive transfers in the same proportion as its balances. For each asset, the remaining balance plus the transferred amount equals the opening balance. The replay rejects a claim on a leaf with 13 REP when 14 are due, even with five lots remaining. A first zero-fill claim only changes
claim bookkeeping. The batch wrapper checkpoints once before iterating.
`batch_repeat_unchanged` proves that duplicate claims of an already claimed
canonical record return the same position ID and preserve the entire
post-checkpoint world, including the bid count and cohort. `batch_repeat_trace`
starts with zero fees on a winning position, checkpoints six units, and checks
that both repeats leave those units on the position without another position
or cohort debit.

The coordinator checkpoints fees during the first freeze
and then calls the parent ledger, which settles the owner before reading the pointer.
`export_step_balances` proves the free REP and fee equations at the ledger subcall return. Both credits use the owner’s original pointer and the effective
post-freeze leaf. A cleared input pointer contributes zero to either balance.
`freeze_export_account` relates the effective fee increase at the owner’s
pre-settlement index ID to the fee balance on the same owner account after
export. Settlement clears the leaf fee balance and credits released REP once.
`retirement_to_export_trace` queues and serves full retirement in the
projection after a winning claim and fee accrual. The ledger subcall releases 14 REP and
six fee units, clears the pointer and leaf fees, marks the release claimed, and
leaves a subsequent ledger settlement inert at that tentative cut. The
coordinator rejects the empty payload and restores the entire entry world,
including the pointer, claim flag and owner credits. Only a positive
payload followed by a committed suffix can append a choice to the history.
A reverted choice contributes a frame with its entry state. For a live payload with
positive REP and a committed suffix, `committed_choice_balances` carries both
credits through coordinator return. The suffix premise includes branch
accounting and the child import. Settlement also clears the pointer
for zero-commitment positions. Export returns an all-zero
`ChoicePosition` for a cleared pointer. For a live pointer, it reads the REP,
commitment, cohort classification, remaining commitment and retirement order
from the index slot that the owner holds after settlement. The health target
is returned separately. The proof derives the pointer’s ownership from
allocation, settlement and the intervening writes. The takeover balance lemma
covers both a fresh split and a transfer into an existing receiver slot.
`bid_takeover` uses the ID returned by the claim for both the cure and the
transfer. Its branches follow the successful index return: a complete cure
ends before receiver settlement and a positive repair continues to transfer.
`takeover_suffixes` exercises both results with the same returned ID. `activation_to_export_trace`
starts from an empty index, installs five lots at ID 1, and allocates ID 2 to
the first winner for two lots. It checks the three lots left behind and checks
zero effective fees before freeze, the checkpoint credits, and the winner’s
post-settlement choice, pointer and fee balances.

## Historical claim at 3cb143ecc5

The earlier catalogue placed the winning lots in the bidder’s position at
export. The retained `Inv63.lean` proves the pending-count guard and
claim-time receipt over submission history. The historical catalogue mismatch
was tracked separately in [issue #1871](https://github.com/AugurProject/zoltar/issues/1871)
and the catalogue wording was revised in [#1880](https://github.com/AugurProject/zoltar/pull/1880).

## Replay

Run from the repository with Python 3.10+, Lean 4.36.0 and native solc
0.8.39+commit.ce47f2c8. The existing binaries can be reused by setting
`LEAN` and `SOLC_039` to their paths.

```sh
bash formal/solidcore/inv63/replay.sh
```

The driver pins the exact INV-63 required-property clause by SHA-256 and checks
the Solidity import closure rooted at `SecurityPool.sol` and
`SecurityPoolForkCoordinator.sol` against main's Git tree `4e35331bcc`. It
type-checks those inputs with solc under the main 0.8.39 compiler profile and checks ordered AST statements, selected
modifiers and the declaration-resolved counter and claim-bit references. It
generates the Lean counter and amount rules in scratch space, checks the prior
and current proofs, checks the exact axiom set of each audited theorem, and verifies that dropping
either credit from the export account write fails the corresponding exact
retirement assertion. It removes its scratch files.
The package uses Lean's built-in libraries and requires no replay of other
invariants.

## Solidity correspondence

The projection and its proof concern one canonical capital ledger at a time.
Different ledgers have separate owner storage and bid-ID namespaces. The
following correspondence is a source audit. The executable binding checks its
principal statements and pins the rest of the audited source by Git blob ID.
Lean proves the induction over the projected transitions.

| Transition | Source binding |
| --- | --- |
| Initialize and route | `SecurityPool._createCapital` creates and initializes the fresh universe-bound ledger and stores it in `capitalLedger[universeId]`. `prepareForkChild` permits a single child ledger, in import mode. The coordinator's guarded `_start` binds at most one adapter to that child. The auction is a clone whose one-time `initialize`, called by the coordinator, resolves the same universe's capital ledger. The fresh counter defaults to zero and each new bid record starts with `claimed: false`. |
| Submit | `SecurityPoolRepairAuction.submitBid` increments its bounded ID sequence, records the immediate caller in the newly allocated bid, pulls collateral, and passes the caller to `registerRepairAuctionBidder`. The ledger admits only the coordinator's selected auction for its bound universe and adds one using checked uint64 arithmetic. Overflow or any later revert unwinds the earlier auction writes. |
| Activate | The coordinator finalizes the selected adapter, forwards any positive fill and the two per-lot rates to cohort installation, and only then finishes capital import and marks the child ready. A successful capital claim requires import to have finished. Before finalization the auction reports a position only for a settled (excluded) bid, with zero fill, but a canonical ledger cannot claim it during import. Once finalized, the auction's price-time order, recorded bidder, and clearing remain fixed. |
| First claim | Both the batch entry point `claimRepairAuctionBids` and the bid takeover entry point use the same `claimBid` delegate in ledger storage. Feed-sponsored calls retain that path. The delegate calls the canonical auction's capital-only `claimBid`, which returns the bid's position with its prior claim flag and sets the flag once. The delegate returns on a prior claim, and otherwise subtracts one from that bidder's counter using checked arithmetic. The zero-fill branch returns before moving any lots. |
| Install a winner | The delegate settles the bidder's existing account and requires the bidder to be unexported. It multiplies the fill by the cohort's REP and commitment rates and moves those amounts out of the cohort via `moveRepairAuctionShare`. The index creates a fresh position owned by the bidder when the bidder has no live position. Otherwise it credits the existing live position selected by that bidder's account. The position setters preserve ownership: authorization and import create for the account owner, takeover split uses the receiver owner, settlement can clear the pointer, and claiming uses the recorded bidder. The delegate stores the resulting position ID in that bidder's account before returning. |
| Repeat, refund, failure, and other calls | The batch wrapper checkpoints once before the loop. Each repeated claim returns the account position before either tracked write and preserves the post-checkpoint state. Refunding sets the auction's distinct `settled` bit and leaves the bid record available for capital claims. Only the auction's `claimBid` writes the claim flag, and ordinary capital and fork operations have no write to the owner count. Failed claim suffixes, failed batch items and failed takeover suffixes roll back the preceding writes when their enclosing operation reverts. |
| Ownership mutations | Authorization and import allocate owner-bound slots. A takeover settles its receiver, debits the source slot, splits or merges into the receiver slot, then replaces its REP with the settled free REP plus reward on top of existing backing. Cure and retirement can change balances without relinking pointers. The binding inventories declaration-resolved writes to the owner pointer. |
| Freeze checkpoint | The ledger checkpoints timed fees through the canonical services callback and credits the fee-stream clone's checkpoint, which releases both its purchase and resolution schedules, before setting the frozen flag. Both fee sources enter the same index credit path. The model takes the resulting effective fee deltas by index ID as input. |
| Settlement reads | The index claim touches the current leaf, marks released REP claimed and clears fees. The ledger credits those amounts to the owner and clears the pointer when the index returns zero commitment. |
| Export | The coordinator freezes the ready source, exports through the canonical parent ledger for `msg.sender`, then records the choice. The delegate checks the same owner's stored counter before settling and reading that owner's position. EVM call semantics preserve the ledger storage across the delegate call and propagate a delegate failure through the wrapper. |

For the projection's ordering, the adapter's collateral pull is before bid
registration, and its own reentrancy guard also covers finalization. A child
with that adapter cannot become ready in a callback during submission, since
readiness requires finalizing the adapter. Capital claiming checkpoints
before its tracked writes. From the first-claim writes through installation,
its external work uses the canonical index and the auction's claim bookkeeping,
which has no token transfer or arbitrary recipient callback. The cohort's fee
credit is the per-lot accumulator in ledger storage. A batch or
takeover is projected in successful execution order, with EVM rollback applied
at the enclosing call boundary. Unrelated ledger operations project to frames.

`export_submitted_history` is the end-to-end theorem over successful submission
history. `reachable_valid` gives the owner-indexed equality at every reachable
prefix, and `pending_blocks_export` states the exclusion directly. The
installation receipt records the credit at claim time. Later authorized capital
operations can change the position's balance, so the receipt makes no claim
about permanent ownership of unchanged balances. The proof uses the actual
clearing as an input and does not establish clearing-price optimality,
claim liveness, or full EVM execution.

The current model is a source-level projection for successful operations.
It uses effective index leaves after lazy tree bookkeeping and takes the
canonical clearing, checkpoint fee deltas, successful cure removal and
takeover plan as inputs. Full retirement service projects a successful ready
branch, with readiness and tree maintenance supplied by the source correspondence. The checkpoint projection proves the handoff from
effective leaf fees to settlement, with stream vesting and tree fee
allocation supplied by the source correspondence. It abstracts
price, liquidity and arithmetic success conditions, tree maintenance and
unrelated custody totals. Pointer, ownership, balance and output selection
are computed by the modeled writes. The binder checks source correspondence
with pinned bytes and selected AST statements. It does not lower the full EVM
or prove that every permitted projected mutation is reachable on-chain.

## Lean 4.36 axiom delta

Under Lean 4.36 two reports gain `Classical.choice`; `replay.sh` pins exactly these deltas for those theorems.

| Theorem | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv63.Current.freeze_export_account` | `propext, Quot.sound` | `propext, Classical.choice, Quot.sound` |
| `Inv63.Current.settle_account` | `propext, Quot.sound` | `propext, Classical.choice, Quot.sound` |

The axiom enters through Lean core: `freeze_export_account` and `settle_account` → `Nat.instLawfulEqOrd` → `Nat.instTransOrd` →
`Std.TransOrd.compareOfLessAndEq_of_antisymm_of_trans_of_total_of_not_le` (`Init.Data.Order.Ord`). The migration's tactic edits are axiom-free (`if_pos`/`if_neg`/`if_true`/`if_false` and their `ite_*` replacements depend on no axioms); definitions and statements are unchanged. The chain was reproduced by compiling a provenance probe that walks the constants used by each declaration's type and value to the axiom.
