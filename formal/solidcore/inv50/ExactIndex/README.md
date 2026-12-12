# INV-50 no discount at a whole settlement index

At baseline `953db8a03f`, consider two successful purchases of the same raw cash
under the same fee configuration. Between a common starting valuation and the
charge quote, let each path partition the same cumulative holding debit `D`
into any finite list of checkpoint debits. If the starting book has weight
`U` and net scaled cash `N = k * U` for a natural number `k`, each path
ends with weight `U - D` and net scaled cash `k * (U - D)`. The rational
index has the same unreduced relation at every prefix, and the quotient
equals `k` wherever weight remains. With matched question valuation inputs,
both purchases charge the same fee. Equality gives no discount in either
direction.

[ExactIndex.lean](ExactIndex.lean) proves the partition result from
[Checkpoints.debit_net](../Checkpoints/Checkpoints.lean) and uses
[Current.idleCapacityIndependence_fromSettlementReads](../Current/PurchaseAccounting.lean)
for the charge. The generalized comparison also allows different starting
cash/carry representations with the same starting weight and exact index, and
different question snapshots with the same final materialized units, supply,
and scaled principal. Full exhaustion is included. The unreduced net is then
zero and the successful quote's empty-book branch returns the purchase cash.

## How the source supplies the operands

- **Holding debits.** For raw book cash `B`, carry `R` and scale `S = 10^9`,
  the checked net is `B * S - R`. The conversion floors `debit * N / U`.
  At a whole index it earns exactly `debit * k` scaled cash. Adding the
  previous carry, transferring the whole raw quotient from active cash to
  escrow, and retaining the remainder subtract exactly that amount from net.
  The proof carries the bound `R ≤ B * S` through each debit and derives
  each step's weight bound from `D ≤ U`. Solidity enforces the bound at
  each successful subtraction. Zero debit with canonical carry below `S`
  is a no-op, so a skipped charge can be represented by a zero entry.
  Collecting escrow only decrements the separate escrow balance.
  [Conversion](../../../../solidity/contracts/statoblast/SecurityPoolSettlementMath.sol#L11),
  [book updates](../../../../solidity/contracts/statoblast/SecurityPoolSettlementPricing.sol#L117),
  [fee collection and checkpoint](../../../../solidity/contracts/statoblast/SecurityPoolSettlementBook.sol#L287).
- **Aggregate debit matching.** The active book advances its fee clock and
  subtracts the difference of the aggregate fee integral within funded
  intervals. With fixed streams the integral sums each rate times the clock
  clipped at its normalized end. Inserting a checkpoint at any intermediate
  clock in a funded interval telescopes even across a stream end. Paused
  intervals contribute zero. `DebitPartition.total` proves the finite
  version for monotone observations of cumulative charged weight. When
  comparing within one unchanged funded epoch, the same start and endpoint
  suffice. For matched pauses, telescope each funded span and add the results.
  An inserted commitment growth checkpoint runs before the commitment is
  changed. Match the clock mapping, price cutoff and fee-enable transitions
  when using this source argument to obtain a common cumulative debit.
  `funded_atIndex` also discharges instability from rounding in the cash
  funding test at positive weights. For a fixed target `numerator/denominator`,
  the two ceilings give the same funded status throughout, equivalent to
  `numerator ≤ k * denominator`. The price validity and enable state still
  matter independently.
  [Integral and accrual](../../../../solidity/contracts/statoblast/SecurityPoolSettlementBook.sol#L414),
  [commitment checkpoint](../../../../solidity/contracts/statoblast/SecurityPoolCapitalLedger.sol#L217),
  [price cutoff](../../../../solidity/contracts/statoblast/SecurityPoolServices.sol#L123),
  [funding test](../../../../solidity/contracts/statoblast/SecurityPoolSettlementPricing.sol#L38).
- **Entry and preservation by mint.** A new origin book starts with zero
  net and weight. A successful empty-book mint credits `cash * S` weight.
  Positive existing question supply cannot succeed at zero book weight:
  the scaled-value calculation returns zero, and the minimum outcome
  exchange rate is positive. `empty_mint_seeds_index` therefore gives
  `k = 1` from zero net. For an existing positive-weight book with
  `N = k * U`, a successful mint buys at most the floor in
  `SettlementMath.mintUnits`. First supply credits that floor. Existing
  supply floors the number of shares and ceilings their weight, which
  `credited_le_added` shows still fits inside the purchased weight.
  `quote_mint_atIndex` handles both branches. If the credited weight is `c`, the pre-mint backing ceiling is exactly
  `c * k`. The rest of the scaled deposit, including any fractional-share
  dust, goes through the carry/escrow conversion. `nonempty_mint_atIndex`
  proves that weight rises by `c` and net by `c * k`. Thus a sequence
  starting with a fresh mint and containing only successful mints and
  holding debits preserves the unit index wherever the book is nonempty.
  A matched mint at matched materialized state also updates question units,
  supply and scaled principal by the same credited weight, share count and
  principal increment. Matching subsequent stream replacements requires
  matching their inputs as well.
  [Book creation and mint](../../../../solidity/contracts/statoblast/SecurityPoolSettlementBook.sol#L60),
  [mint writes and dust](../../../../solidity/contracts/statoblast/SecurityPoolSettlementBook.sol#L176),
  [mint quote branches](../../../../solidity/contracts/statoblast/SecurityPoolSettlementPricing.sol#L64),
  [mint arithmetic](../../../../solidity/contracts/statoblast/SecurityPoolSettlementMath.sol#L15).
- **Question reads.** Holding checkpoints write book clock, weight,
  cash, carry and escrow. They neither replace the fee stream nor write
  the question snapshot. The scaled view materializes its stored units by
  subtracting the stored rate times the funded-seconds difference from the
  stored start to the earlier of the quote fee clock and stream end. Zero
  rate or an endpoint at or before the start leaves the units unchanged.
  Supply and scaled principal pass through the view unchanged. The
  stored snapshot and common funded-seconds observations at the two
  relevant times therefore suffice for `equal_charges_from_observations`.
  With the same mode timeline and final fee clock, extra pure checkpoints
  leave both observations unchanged. A common clipped funded duration
  suffices even if the absolute observations differ. The writer stores the
  new snapshot after mint; the raw question view's conversion is separate
  from the scaled inputs consumed by the purchase quote.
  [Scaled question](../../../../solidity/contracts/statoblast/SecurityPoolSettlementBook.sol#L110),
  [materialization and funded time](../../../../solidity/contracts/statoblast/SecurityPoolSettlementBook.sol#L466),
  [snapshot writer](../../../../solidity/contracts/statoblast/SecurityPoolSettlementState.sol#L100),
  [principal quote](../../../../solidity/contracts/statoblast/SecurityPoolSettlementPricing.sol#L81).
- **Charge.** Services prepares the ledger and checkpoints capital before
  quoting. The helper cash-caps the raw principal, applies the configured
  period ceiling, and takes the maximum with the minimum fee. Services
  pulls that fee and forwards it into the canonical ledger funding callback.
  Budget, capacity, collateral and share guards govern success. The
  current transaction's mint and stream refresh happen after this charge
  has been fixed. Common origin registration only maps the ledger to its
  book/question identity. Child preparation can activate settlement, so
  compare from matched preparation effects or establish the operands after
  those effects separately.
  [Preparation](../../../../solidity/contracts/statoblast/SecurityPool.sol#L340),
  [registration](../../../../solidity/contracts/statoblast/SecurityPoolSettlement.sol#L94),
  [fee formula](../../../../solidity/contracts/statoblast/SecurityPoolPurchase.sol#L37),
  [purchase and funding](../../../../solidity/contracts/statoblast/SecurityPoolServices.sol#L49),
  [ledger mint and refresh](../../../../solidity/contracts/statoblast/QuestionLedger.sol#L181).

## Scope and replay

This is a success-domain proof of the pinned arithmetic projections.
The source checks bind declarations and relevant calls to the baseline.
The argument assumes successful checked operations, canonical calls and
matched non-checkpoint effects at the chosen comparison boundary. In
particular, equal aggregate debit alone does not establish equal question
debit or supply or principal. Different clock observations, stream writes,
redemptions, finality reservations, top-ups and fork allocation require
their own correspondence. The proof does not establish an integral index
for every reachable book, an execution refinement for Solidity storage or
the persistent trees, or equality at fractional scaled indices.

Run `bash formal/solidcore/inv50/ExactIndex/replay.sh` with Lean 4.36.0 and
native solc 0.8.35 on PATH, or set `LEAN` and `SOLC` to their executables.
The replay reuses the Checkpoints AST binder (including its original Git
pin) and verifies the compiler's input closure against `953db8a03f`.
It extends the resolved-call checks for mint and funding, compiles the
Checkpoints proof and the independent Current/fee-carry slices it
imports, then compiles ExactIndex with warnings as errors and checks
transitive theorem axioms. Outputs are temporary.
