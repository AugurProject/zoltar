# INV-50 idle capacity and the purchase fee

For fixed cash, fee configuration and settlement valuation, **any change in idle healthy underwriting capacity leaves the fee of a successful purchase unchanged**. This includes a temporary increase large enough to admit a previously unaffordable purchase. Such a purchase has a charge on the successful path and no committed charge on the rejected path.

The public quote calls the immutable purchase helper. Its fee inputs are the settlement principal, purchase cash, annual basis points, purchase period and minimum. The helper uses eligible commitment and demand in a separate capacity query. Services prepares the ledger and checkpoints capital before fixing the quote. It then checks the budget, pulls the quoted fee, checks capacity and forwards that fee to the question ledger. The ledger returns the same amount to the capital funding callback, and the pool reports it in the purchase event. The source audit resolves the purchase quote's transitive view calls, including the canonical settlement book's implementation of the virtual question getter, and checks every use of the Services fee result. [Helper](../../../../solidity/contracts/statoblast/SecurityPoolPurchase.sol) · [Services](../../../../solidity/contracts/statoblast/SecurityPoolServices.sol) · [Source checks](bind.py)

## Capacity changes over time

A commitment update can checkpoint the book before it changes the commitment. The checkpoint may collect escrow and update capital earnings and demand. Its funded holding debit can also change the book's cash, carry and units. The following results derive when the two actual post-checkpoint charges agree. Both take successful canonical calls with matched cash and immutable fee configuration. [Lean theorems](IdleCapacity.lean)

- **Any book index and any existing question.** Start from the same prepared settlement valuation with normalized carry. Allow arbitrary intermediate eligible commitments, different fee budgets and different eligible commitment and demand at the later capacity check. If the two histories have the same ordered list of positive settlement debits, the complete projected book states agree. In particular any number of extra zero-debit checkpoints may occur anywhere. A charge of zero converts the incoming sub-unit carry into zero raw cash and returns the same carry. With the same question snapshot, rate and clipped funded duration at the quote, both successful calls charge exactly the same fee. This also covers a capacity change at the same clock as an otherwise identical purchase checkpoint: one of those calls consumes the positive debit, and the second has zero further debit.
- **No outstanding question shares, including unequal positive debits.** Suppose each history starts with its scaled net book cash at most its book weight times `10⁹`, and the remainder is backed. Any finite list of successful checkpoint debits preserves that inequality. A debit leaves the ceiling of the surviving proportional net cash, and that ceiling fits the same integer cap on surviving weight. For a live nonempty book, the remainder lost at the mint-unit floor is strictly below the net cash, which is at most the book weight times the scale. The lost remainder is therefore strictly less than the raw quote denominator. That ceiling recovers exactly the purchase cash. An empty book quotes cash directly. Each successful call therefore charges the configured fee on cash, even if the two histories have different positive debit amounts, counts, totals or starting valuations. A successful zero-supply question mint also checks that the materialized question has zero units. Nonempty book minting requires positive net cash. The index cap here permits noninteger ratios up to one **raw** cash unit per book weight, which is much broader than the one-scaled-unit initial index.

Histories here project stable book and question identity with holding debits between preparation and quote. Changes to price validity, enable mode, child preparation, mints, redemptions or stream replacement must supply their actual settlement effects. For existing question supply and unequal positive checkpoint partitions, the earlier whole-index theorem and rounding tests give additional coverage. The unconstrained claim for those histories would require proving the charge comparison from every reachable changed settlement valuation. Direct fee independence from idle capacity and both trace results above hold without that further implication. [Whole-index partition proof](../ExactIndex/README.md) · [Checkpoint rounding tests](../Checkpoints/README.md)

## Replay

Run from the repository root with native Lean 4.36.0 and solc 0.8.35, selecting the executables via `LEAN` and `SOLC_035` if needed.

```sh
bash formal/solidcore/inv50/IdleCapacity/replay.sh
```

The driver recompiles the merged Solidity source at `007d38df2d`, reruns the checkpoint binder, builds its Lean dependencies, and compares all five new kernel axiom reports. The proof uses the source projection of successful canonical calls, including faithful token transfers and settlement reads. It covers the no-discount subclause. The provider-rate comparison has separate assumptions and results. [Holding-rate proof](../HoldingRate/README.md)

## Lean 4.36 axiom delta

Under Lean 4.36 two reports gain `Classical.choice`; the pin in `axioms.txt` records exactly this delta.

| Theorem | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv50.IdleCapacity.equal_books` | `propext, Quot.sound` | `propext, Classical.choice, Quot.sound` |
| `Inv50.IdleCapacity.equal_charges` | `propext, Quot.sound` | `propext, Classical.choice, Quot.sound` |

The axiom enters through Lean core, not this proof: `equal_books` → private `normalize` (which orders `Nat` values) →
`Nat.instLawfulEqOrd` → `Nat.instTransOrd` → `Std.TransOrd.compareOfLessAndEq_of_antisymm_of_trans_of_total_of_not_le`
(`Init.Data.Order.Ord`). `equal_charges` reaches it through `equal_books`. The migration's tactic edits are axiom-free (`if_pos`/`if_neg`/`if_true`/`if_false` and their `ite_*` replacements depend on no axioms); definitions and statements are unchanged. The chain was reproduced by compiling a provenance probe that walks the constants used by each declaration's type and value to the axiom.
