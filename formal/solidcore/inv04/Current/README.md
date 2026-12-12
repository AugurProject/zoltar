# INV-04 current settlement writers

```sh
LEAN=/path/to/lean SOLC_035=/path/to/solc \
  bash formal/solidcore/inv04/Current/replay.sh
```

The checker needs Lean 4.36.0, native solc 0.8.35, Python 3 and the two
pinned Git revisions. It compiles the book, its settlement authority and the
historical harness with the main compiler profile. It checks the complete
import closure against Git, inventories writes to the projected fields using
resolved AST declarations, and checks the operands of both required-cash
reads and the call edges for the principal writer paths. The ordinary read
uses the same book's units, target and carry. The fork read uses the source
book's units, its selected child target and zero carry. The checker compares
the compiler's storage layout for the book and its delegated writer,
including nested types. The deployment wiring is source-pinned separately.
Replay selects the Lean toolchain from the invocation directory before
entering a scratch directory outside the checkout.

For a focused check with the four arithmetic imports already compiled,
set `LEAN_PATH` to their cache and run
`lean -DwarningAsError=true formal/solidcore/inv04/Current/Current.lean`.
The source binder can also run on its own with the repository, native
solc and an existing scratch directory as arguments. Neither check
executes the historical harness.

## Induction and reads

The projection tracks active cash, units, target numerator and denominator,
and carry. Let `M = 2^128 - 1` and `S = 10^9`. The simultaneous
invariant bounds the raw cash and units by `M`, keeps the denominator
positive and carry below `S`, and proves the stronger bound
`ceil(units * numerator / denominator) + carry ≤ M*S`.
The stronger bound is important because the production repair sets cash to
the **ordinary** least requirement, including carry.

| Production path | Projected step |
| --- | --- |
| `createBook` | Fresh ID with zero cash, units and carry and target 1:1 |
| `mint`, after its fee checkpoint | Funded backing gives `u*n ≤ net*d`. Flooring purchased weight and rounding credited weight from minted shares give credit at most purchased weight. The rounded-up pre-mint value of credited weight bounds its added target allocation. That value plus mint dust equals the scaled deposit. The proof uses the pre-escrow cash cap, then lowers cash and takes the carry modulo `S`. Empty issuance uses the reset-compatible target and the purchased-unit cap. |
| `createChildBook` | Copy units and start with zero carry. The funded nonempty snapshot allocates exactly parent cash times `S`. Empty or runoff inheritance preserves the old allocation and drops the carry. The same fork read caps the newly supplied cash. |
| `topUp` via `SecurityPoolSettlement._repair` | Add exactly the current ordinary requirement minus current cash. The target, units and carry stay fixed. |
| `_chargeFees` via fee accrual or resolution scheduling | Checked unit and cash debits and carry modulo `S`. The proportional loss lemma covers the bound even in runoff. Empty-target preservation uses the premise below. |
| `_releaseUnits` via redemption and reserves for individual or bulk finality, including sealing | Full release pays all cash and resets the target and carry. Partial release reduces units and cash. Either carry branch falls under the same loss bound. The carried increase is at most the scaled value removed. |
| Remaining operations | Frozen redemptions, escrow collection, clock and fee mode changes, and writes to roots or question records preserve this projection. Writers such as `checkpointFees`, `replaceFeeStream`, `setFeeAccrualEnabled`, `scheduleFinality` and sealing may first take the fee step above. |

For a partial loss, set `K = M*S - oldCarry`. Both the old rational target
allocation and the old net scaled cash are at most `K`. For a burn of
`a ≤ u`, the residual allocation is at most `(u-a)*K/u` and the carry
increase is at most `a*K/u`. Adding the bounds and the old carry gives
`M*S`. The Lean proof uses cross products.

`ordinary_and_fork` proves both read conclusions for any `Reachable`
trace. These include the catalogue allocation bound, the sub-`2^159`
scaled intermediate and the least-cash equivalence in cross-multiplied form.
`historical_fit` gives the exact fit expression of
`Inv04.leastRequiredCash` for instantiation at either read. The focused
checker rechecks the historical `minimumCash_le` arithmetic slice and the
INV-66 mint-credit and dust lemmas. It binds the historical executable helper
and harness by checking that their bodies and OpenZeppelin Math are unchanged.
The historical generated execution theorem remains the execution evidence.
`helper_controls` rechecks its carry and overflow inputs at the arithmetic
boundary.

## Fee exhaustion across successful writers

The source baseline is `83bf7101a4`. Both `SecurityPool` and the
book pricing constructor enforce `0 < minimumOutcomeRate ≤ 10^18`, and
the deployer passes the configured value through. This is the rate in
`feeBudget`'s rounded-up reserve. The annual fee is separately allowed
to be zero and at most 10,000 basis points. The holding-stream argument
admits the entire `uint96` input domain, including zero.
For positive outcome supply the quoted reserve is at least one raw cash
unit. This is a budget floor, so it need not be funded at every later
state. For zero supply the reserve is zero, but live weight is then zero
as well. The mint path adds positive supply on a successful issue, and
a last redemption burns the whole question weight.

Use the following simultaneous invariant at the book's native fee clock
`t`. Question weight here means weight after lazy fee materialization.

1. Active book weight is the sum of the weights of the live question
   snapshots. Individual and bulk frozen claims are excluded. Zero
   supply implies zero weight.
2. A live question with rate `r`, deadline `e`, and weight `q` has
   calendar commitment `r * max(e - t, 0)`. It is zero when `q = 0`
   and strictly below `q` otherwise.
3. At each positive fee bucket the rate root holds the sum of stored
   rates with that end, and the correction holds the sum of their
   rate-times-end products. Keep expired rates in these sums until the
   corresponding snapshot is replaced. A scheduled or frozen snapshot
   has zero rate.
4. The fee-mode history is a continuous funded-seconds function through
   the current clock. Each successful interval has slope zero or one,
   using the mode at its start. The current mode can be funded only when
   `feesEnabled` is true.
5. The book’s processed finality prefix sums the weights already processed
   by bulk freezing, modulo `2^256`. Deadlines use security pool time.
   The deadline index retains bulk-processed entries, excludes individually
   frozen entries, and stores each pending scheduled entry’s materialized weight.

Induct from the empty roots and disabled mode in `createBook`:

| Source transition | Preservation argument |
| --- | --- |
| `_replaceFeeStream` | First checkpoint at the old rate. For a surviving positive rate the normalized deadline is after the clock and at most `t + budget/r`. End rounding only shrinks the commitment. With positive weight, supply and reserve are positive, so this budget is strictly below weight, including when the raw value is below the reserve and the budget returns zero. A zero-weight slice has zero budget. The bucket change is the new rate minus the old rate for one key, or a removal and an insertion at two keys. |
| `_accrueFees` | The timestamp guard and checked addition of the same offset give `t' ≥ t`. The start mode controls the whole interval. In funded mode each slice loses `r * (min(t', e) - min(t, e))`, exactly the decrease in its commitment. In disabled mode it loses zero and commitment can only shrink. Lazy materialization gives the same telescoping debit because each stored stream starts at a checkpoint and subtracts the difference of the continuous funded-seconds function clipped to its end. Rate roots do not change. |
| `setFeeAccrualEnabled`, `_syncFeeMode`, `setFeeClock` | The enable setter first accrues under the previous mode. A mode write records the cumulative seconds at the current clock, including when it overwrites the same key. The clock setter requires disabled fees and a nondecreasing native clock, so the prior mode is unfunded and the skipped interval contributes zero. The checked offset subtraction sets the fee clock to the requested native timestamp. A later unsuccessful clock advance adds no reachable state. |
| `mint` | The accrued, materialized live question gains exactly the credit added to the book and its share supply grows. The stored rate and deadline stay fixed, with `feeStart` moved to the current native clock for a nonzero rate. |
| `redeem` | A live question loses exactly the units released from the book. With `k` remaining shares out of `s`, the post-burn weight times `s` is at least the old weight times `k`. The new commitment times `s` is at most the old commitment times `k` by rate rounding down. For `k > 0` this preserves strictness at positive weight. A full burn leaves zero rate and weight. A frozen redemption debits only its frozen book, and the stored claim remains frozen by its explicit ID or deadline history. |
| `scheduleFinality`, individual and bulk freezing | Scheduling removes the rate before any resolution debit and subtracts that debit from both the question and active book. The question writer updates the deadline key by the exact weight delta, with key zero ignored. Individual freezing removes its live weight and deletes its deadline contribution. Bulk freezing subtracts the previously processed weight sum from the inclusive prefix through `securityPoolTimestamp - 1`. The frontier only advances and pending changes cannot alter a processed positive entry: it is already frozen, and new deadlines must be at or after the current security pool timestamp. The modular difference is therefore the exact newly frozen live weight, below `2^128`. A zero delta needs no frozen checkpoint. Zero-unit mature claims that are omitted from the frozen history add neither active weight nor a rate. |
| `createChildBook` | The sealed parent's question, fee-rate, fee-mode, finality and frozen roots, processed prefix, active weight and native clock are copied. The inherited modes give the same funded seconds through the copy point. The child writes disabled mode at that point. The new minimum finality cutoff skips the already sealed interval. Changing the child's cash or target leaves inherited unit commitments intact, including in runoff. |
| Repair, collection, sealing and other frame writes | Cash repair changes only backing and may switch the fee mode at the same clock. Collection changes only escrow. Sealing first checkpoints and bulk-freezes, then marks the source sealed. Subsequent frozen redemptions leave its active projection intact. |

For example, at security pool time 100 with a fee offset of 20, the
native fee clock reads 120. A scheduled weight at deadline 110 stays
pending. With a finality cutoff below 100, bulk freezing queries through
99 at pool time 100, through 109 at time 110, and first includes that
weight at time 111. Changing the fee offset leaves this sequence intact.

To identify the indexed debit, a bucket with end `e` contributes
`rate * e` to the weighted prefix once `e ≤ t`, and otherwise contributes
`rate * t` through the remaining rate. The bucket test is exact because each
normalized end is on the granularity grid. Thus `_feeIntegral(t)` is
the sum of `rate * min(t, e)` over snapshots, with scheduled and frozen
rates zero. In a clock transition these snapshots are fixed, so the
difference is the sum of the materialized debits. Bucket changes remove
at most the old contribution, and successful writes enforce the
`uint208` total-rate cap. Products and weighted sums fit below `2^241`
since ends are below `2^33`. After the horizon the rate outside the prefix
is zero. These bounds recover ordinary natural values from the modular
fee root and ensure the integral's checked arithmetic succeeds on its
reachable domain.

For a positive-weight book, a positive holding debit comes from a live
slice with a strict residual. Summing yields a strict book debit.
A positive resolution debit has a positive-weight live slice, hence
positive supply, and its budget is strictly below that slice's weight.
A zero debit cannot empty a positive-weight book. On an already empty
book, the pre-existing empty-target bound supplies `FeeExhaustionSafe`.
Consequently a reachable fee writer needs no new premise limiting its
target ratio. A funded fork snapshots gross cash divided by live weight,
so the local snapshot rule supplies no universal upper bound of `S`
on this ratio. In the local writer overapproximation, a full debit
against positive weight at a higher target would clear cash and carry
while retaining the high target. The source induction excludes that
transition.

`FeeSlice.Valid` and its preservation lemmas mechanize the stream
arithmetic. `holding_writer` and `resolution_writer` derive the
existing projected fee steps without an independent exhaustion premise.
The binder pins the contracts and checks the relevant writer and index
call edges against the source baseline.

## Outstanding production correspondence

The source induction uses the extensional semantics of the delegated
question and maturity maps, the mode floor map and frozen-history
lookup, including immutable roots, modular prefix sums and host-only
writes. The writer review above identifies their required effects,
but Lean does not verify those implementations, their execution, or
the full trace-to-projection relation. In particular, instantiating the
Lean holding writer requires live slice validity, their total weight
included in the active book, and the exact equality of the indexed
debit to the slice sum. The resolution writer requires materialized
live question inclusion, the zero-supply condition and the exact
source budget bound. A successful fee call supplies
`rem ≤ cash * S` through checked `_netCash`.

The [holding-index proof](../HoldingIndex/README.md) derives the indexed
debit from the live slices over modeled histories of index writes and
funded clock advances. It uses this equality for both required-cash
queries after a checkpoint.

The other correspondence assumptions remain: new IDs start with
fresh storage, the canonical authority is the only writer, and the
ordinary repair deficit is computed and applied to the same book
state through the custody lock and collateral transfer boundary.
The historical execution theorem remains the evidence for the
unchanged required-cash helper.
