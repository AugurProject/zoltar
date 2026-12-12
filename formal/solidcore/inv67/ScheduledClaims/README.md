# INV-67 and the questions a complete-set call can reserve

On one existing operational, unsealed settlement book, a successful complete-set purchase or positive complete-set burn cannot reserve any question during a mint/burn-only sequence starting with zero actor holdings. A successful zero-amount complete-set burn can reserve its own question. This can change the exchange rate on other live positions. The catalogue permits zero-amount calls. [INV-67](../../../../docs/reference/invariants.html#inv-67)

## Public calls

- A purchase checkpoints capital. Its callback advances the settlement fee clock through `checkpointUniverse` and `checkpointFees`. Neither scans maturities. The book requires both a zero finality deadline and a zero frozen ID to mint. The question then refreshes its fee stream. With this zero deadline and no fork, refresh calls `replaceFeeStream`, which preserves the deadline. The purchase caller may specify the recipient. [Services](../../../../solidity/contracts/statoblast/SecurityPoolServices.sol) · [Mint gate](../../../../solidity/contracts/statoblast/SecurityPoolSettlementPricing.sol)
- A complete-set redemption checkpoints the selected ledger before burning. A scheduled refresh checkpoints that same ledger again. The dedicated reservation requires an unfrozen question with positive units and a nonzero deadline, and a book timestamp strictly above both its deadline and the book’s minimum cutoff. A first successful reservation stores its frozen ID. Every later checkpoint reads that ID. A successful burn consumes an equal amount of each outcome from the caller. For amount zero the delegate skips custody redemption and returns zero. The token enforces a nonzero burn account and any source-recovery separation check. [Ledger](../../../../solidity/contracts/statoblast/QuestionLedger.sol) · [Delegate](../../../../solidity/contracts/statoblast/QuestionLedgerDelegate.sol) · [Share token](../../../../solidity/contracts/statoblast/tokens/ShareToken.sol) · [Book](../../../../solidity/contracts/statoblast/SecurityPoolSettlementBook.sol)
- The bulk settlement reservation is called by fork sealing or `topUp`. Question-specific finalization is also available as a separate permissionless operation. Reporting and fork-child setup install finality schedules. All are distinct from the admitted mint and burn operations. A purchase can prepare a fork branch via `ensureReady`. This projection begins on the selected existing book, after its creation, with purchases in an already ready branch. A child created within an initial purchase must be projected from its creation boundary. [Settlement](../../../../solidity/contracts/statoblast/SecurityPoolSettlement.sol) · [Fork coordinator](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol)

## Reachable reservation inputs

Apply the history separately to each question. Deadline and cutoff are constant across the sequence. The application requires registered question identities, successful calls, no other operation including during callbacks, and no accrued fee units or projected quote-time fees. Opening fields come from the effective question state at the opening book clock. A call on a different question can change the common exchange rate while preserving this row’s units, supply, actor shares and question-specific payment counters. The model admits any successful burn bounded by held complete sets, and a purchase may credit at most the issued sets to the actor. Custody arithmetic and representability are inherited source obligations, independent of this ownership projection.

`scheduled_passive` shows that every question with a nonzero deadline keeps its opening units and supply, zero actor shares, and its opening deposit and withdrawal counters at every prefix. `selected_zero_burn` derives a zero burn amount for every actual reservation. `single_reservation` shows each initially unfrozen question can be reserved only once. `held_route` ensures all positive actor claims use the ordinary unscheduled active quote branch, including when a different question’s deadline has elapsed. The equivalence between a successful token burn and the three owner balance bounds is established in the existing public-call proof. [Lean reduction](Selection.lean) · [Public-run correspondence](../PublicRun/Correspondence.lean)

A proper cut moves the entire opening unit weight of one passive question to its dedicated frozen entry. The actor receives no cash in this step and has no claim on the frozen cash. If the book is funded, write `n = rawCash * scale - carry`, `w = activeUnits`, `u = selectedUnits` and `v = floor(u*n/w)`. The tranche receives `floor(v/scale)` raw cash. The fractional remainder joins carry and its whole raw part goes to escrow. Residual net backing is exactly `n-v`. The theorem `partial_keeps_funded` derives `(w-u)*targetNum ≤ (n-v)*targetDen` from opening funding, including inexact divisions. A whole-book cut clears carry and resets the target. An opening book can be in runoff before the first purchase, when the actor still holds zero shares. Every successful purchase requires funding. Ordinary operations and the funded release preserve it from then on. [Funded ordinary operations](../Inv67.lean) · [Funded reservation accounting](../Reservation/Proof.lean)

For positive-only calls this reduction removes maturity transitions and selects the ordinary active quote for all positive actor holdings. The existing portfolio theorem supplies the deposits-only bound on its accounting projection. For all calls including zero burns, an inexact partial cut with surviving actor claims can still move rounding residue and carry. Bounding their cumulative effect against opening principal and terminal whole-raw quotes remains open. Admitting only passive selected rows or proving preserved funding alone does not establish that inequality. [Portfolio bound](../Portfolio/README.md) · [Zero-burn reservation allowance](../Reservation/README.md) · [Rounding budget](../Rounding/README.md)

## Replay

From the repository root with Lean 4.36.0 and native solc 0.8.39, run

```sh
python3 -IB formal/solidcore/inv67/ScheduledClaims/check.py
```

Set `LEAN` and `SOLC_039` to select the binaries. The replay compares eleven accounting, token and dispatch sources to main `4e35331bccf864d51559617cd82986ab517b20bc` (the ledger delegate is inlined into `QuestionLedger` there), type-checks their import graph under the main 0.8.39 compiler profile and enumerates nine direct compiler-resolved maturity caller sets within those source files. All nine sets are unchanged on main. It checks all five Lean axiom reports. ABI-interface and delegate dispatch are identified by their source implementations as described above. The proof is a per-question projection and does not execute EVM bytecode.

## Lean 4.36 axiom delta

Under Lean 4.36 two reports gain `Classical.choice`; the pin in `axioms.txt` records exactly this delta.

| Theorem | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv67.ScheduledClaims.selected_zero_burn` | `propext, Quot.sound` | `propext, Classical.choice, Quot.sound` |
| `Inv67.ScheduledClaims.held_route` | `propext, Quot.sound` | `propext, Classical.choice, Quot.sound` |

The axiom enters through Lean core: each theorem → `Nat.instLawfulEqOrd` → `Nat.instTransOrd` →
`Std.TransOrd.compareOfLessAndEq_of_antisymm_of_trans_of_total_of_not_le` (`Init.Data.Order.Ord`). The migration's tactic edits are axiom-free (`if_pos`/`if_neg`/`if_true`/`if_false` and their `ite_*` replacements depend on no axioms); definitions and statements are unchanged. The chain was reproduced by compiling a provenance probe that walks the constants used by each declaration's type and value to the axiom.
