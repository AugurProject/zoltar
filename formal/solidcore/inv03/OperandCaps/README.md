# INV-03 operand caps

At `6cbd126b8c`, [Caps.lean](Caps.lean) proves
`q < 2^128 ∧ total < 2^128` for a materialized question with
`QuestionHistory q` and a quoted book with `BookHistory total live`.
The two histories are independent. The live book used to bound a question
at its mint can differ from the book whose total is used at the quote.

## Induction over the writers

The book projection lists one nonnegative materialized weight per live
question at a checkpoint. Zero slots represent absence and can be
retained when a question leaves the active accounting.
`BookHistory.accounting` proves that the stored total equals the sum of
these weights and is strictly below `2^128`.

- `createBook` starts with zero units and an empty question root.
  `createChildBook` copies the sealed source's total, question root,
  finality and frozen roots, processed prefix, and fee clock and history.
  The child switches to disabled mode at the copied clock. At that cut
  the live materialized weights and their sum are preserved.
- `mint` checkpoints fees before `_quoteMint` reads the unfrozen,
  unscheduled question. Its current materialized weight `q₀` occupies
  one live slot, so `q₀ ≤ total₀` by the sum invariant. The
  `_mintUnits` guard gives `added < 2^128 - total₀`. With zero supply
  the credit is `added` and the quote checks zero old weight. With
  positive supply `s`, successful execution requires `0 < q₀` because
  the first `Math.mulDiv` divides by `state.units`. Lean’s
  `credit_le_added` also holds at zero under total natural division.
  The minted shares are
  `m = floor(added * s / q₀)` and the credit is
  `c = ceil(m * q₀ / s)`. Since `m * q₀ ≤ added * s`, `c ≤ added`.
  Both writers add exactly `c`, preserving the sum and giving
  `q₀ + c ≤ total₀ + c < 2^128`. Dust carry moves cash and leaves these
  weights fixed.
- `_chargeFees` debits the total. For holding fees, `_accrueFees` uses
  the fee-rate integral difference over the book checkpoint. From a
  stored question snapshot, `_materializeFees` subtracts the cumulative
  debit `rate × (fundedSeconds(min(clock, end)) − fundedSeconds(start))`
  when `min(clock, end) > start`, and zero otherwise. The book debit
  must equal the sum of the changes in those cumulative debits between
  the two checkpoint clocks. The
  published [holding-index proof](../../inv04/HoldingIndex/README.md)
  derives that equality at its modeled checkpoint boundary.
  `scheduleFinality` stops the stream and subtracts the same funded
  resolution charge from its live question and the book.
- `_releaseUnits` debits the total for a live redemption, which subtracts
  the same amount from its question, or for a reservation, which removes
  the corresponding weights from the live sum. `_finalizeQuestion`
  reserves one weight. `_freezeMatured` reserves the newly processed
  weights, using the deadline prefix less the processed prefix, and
  `sealForFork` runs this step before sealing. Frozen redemptions reduce
  their claim and the frozen book. The frozen-book counter is outside
  the quote's total operand. `Debit.balance` proves preservation of the
  active sum for any list of matched debits, including full debits when
  weights leave the live sum.
- `topUp`, fee escrow transfers and collection, and fee mode changes
  preserve the units fields. `setFeeClock` requires fees disabled and
  skips an unfunded interval. Operations that first checkpoint fees
  account for that debit before applying their own changes.

The separate `QuestionHistory` follows a stored weight from the zero
sentinel or a successful mint. `SecurityPoolSettlementWriter.writeQuestion`
appends a snapshot at a fresh ID and updates the question root through
the host's delegated `_storeQuestion` call. Its call sites are `mint`,
`redeem`, `replaceFeeStream`, `scheduleFinality`, and
`_finalizeQuestion`. The latter four store a materialized weight, with
an additional checked reduction for burn or resolution fees when
applicable. Individual finalization records a frozen ID and bulk
finalization changes frozen history. The claim retains its own cap
through both forms of freezing. A child root copy selects the same
snapshot until a subsequent write. Each successful `_materializeFees`
read either returns the stored weight or subtracts a nonnegative debit.
Fee mode and clock updates can change that debit, which is always taken
from a capped stored weight. `QuestionHistory.capped` uses only this
provenance and the live sum at the historical mint.

[Book writers and getter](../../../../solidity/contracts/statoblast/SecurityPoolSettlementBook.sol) ·
[Pricing and mint guard](../../../../solidity/contracts/statoblast/SecurityPoolSettlementPricing.sol) ·
[Delegated snapshot writer](../../../../solidity/contracts/statoblast/SecurityPoolSettlementState.sol)

## Exact conclusion

`scaledAvailableFeeBudget` passes the materialized `state.units` and
`state.outcomeSupplyAttoShares` from `scaledQuestion`. It discards the
frozen ID and uses the requested book's cash, carry and total.
[Quote.lean](Quote.lean) applies the published
[`Inv03.Current.quote`](../Current/Current.lean) at those separate
operands. Write `net = cash * 10^9 - carry`,
`F = ceil(supply * rate / 10^18)`, and
`V(w) = floor(w * net / (total * 10^9))`. The literal arithmetic
conclusion is

```text
∃ b, feeBudget state q supply rate net total = some b
  ∧ (F ≤ V(q) →
      b ≤ q ∧ F ≤ V(q - b)
      ∧ (b < q → V(q - (b + 1)) < F)
      ∧ ∀ removed, removed ≤ q → (F ≤ V(q - removed) ↔ removed ≤ b))
  ∧ (V(q) < F → b = 0)
```

All weights and removals are full-precision natural numbers. The
conclusion is at the fixed quoted price and includes a zero backing floor.

## Remaining premises

- Production correspondence requires projecting successful Solidity
  histories into the two Lean histories. At each mint, the selected
  question must be the live slot of the same accrued book on which
  `_mintUnits` checked the guard. This requires the question map,
  delegate writer layout and authorization, fresh IDs and default
  storage, preserved fork roots, frozen lookup, and checked arithmetic
  and rollback semantics. The Lean proof mechanizes the list accounting
  and writer arithmetic under this projection.
- Active debit correspondence requires exact fee-rate bucket contents
  and funded-seconds history, and exact finality membership. In particular,
  the modular deadline difference must equal the sum of weights newly
  removed from the live list. That uses zero fee rates for scheduled
  questions, deletion on individual freezing, stability of processed
  deadline entries, and the copied frontier. It also requires that
  unchanged writers frame the accounting, and that materialized
  question reads succeed. The published holding-index result has its
  own map and clock correspondence premises. This package supplies a
  source argument for the writer cases and leaves whole-call
  reachability and these storage/index correspondences open.
- The certificate takes `supply < 2^256` from the word type and
  `rate ≤ 10^18` from the constructor. Successful `netCash` checks
  `cash < 2^128` and exact subtraction. The positive-price conclusion
  still requires `carry < cash * 10^9` and `0 < total`. Execution is
  the published checked arithmetic helper execution in SolidCore.
  Its frontend correspondence and the link from the production getter
  to that helper remain at the [published boundary](../Current/README.md).

## Replay

Use the published [INV-03 setup](../Current/README.md#reproduce) for
Lean 4.28.0, the shared patched SolidCore and Mathlib build on
`LEAN_PATH`, and the two generated model inputs. Run from the repository root.

```sh
python3 -B formal/solidcore/inv03/Current/check_sources.py --solc "$solc"
python3 -B formal/solidcore/inv03/OperandCaps/replay.py "$models" --lean "$lean"
```

The replay checks both published model SHA-256 digests and recompiles
the transitive local proof imports from tracked blobs at `6cbd126b8c`
in scratch space. It checks exact axiom sets for mint credit, book
accounting, the paired caps, and the quote. The cap theorems use
`propext`, `Classical.choice`, and `Quot.sound`. The quote also inherits
`Lean.ofReduceBool` and `Lean.trustCompiler` from the published arithmetic
certificate.
