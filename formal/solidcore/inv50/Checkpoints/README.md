# INV-50 unmatched checkpoint

Baseline `4874d5987c`. This check addresses the no-discount comparison between
two successful purchases with the same cash and fee configuration, where the
higher idle-capacity path inserts a commitment checkpoint before the purchase
checkpoint. The proof covers pure subdivision when the quote preserves enough
of its rounded value. It also gives an exact coverage test for successful
quotes whose economic inputs differ.

## From commitment to purchase

- `_setCommitment` checkpoints before settling or changing the owner's
  commitment. The subsequent authorization reads the feed and validates
  exposure. Price acceptance is a separate path that writes
  `priceValidUntil`. Capital's fee-stream checkpoints, provider earnings
  allocation and demand synchronization affect capital accounting. Settlement
  escrow collection lowers the separate fee escrow and credits pending
  Services fees.
  [Capital ledger](../../../../solidity/contracts/statoblast/SecurityPoolCapitalLedger.sol)
  [Lifecycle delegate](../../../../solidity/contracts/statoblast/SecurityPoolCapitalLifecycleDelegate.sol)
  [Settlement](../../../../solidity/contracts/statoblast/SecurityPoolSettlement.sol)
- Capital supplies `min(effectiveTime(), priceValidUntil)` to
  `checkpointCapitalFees`. Effective time uses native block time capped at
  the fork time. Services obtains the current security pool clock from the
  root and converts the cutoff from native time. If enabled fees have gone
  stale, it first accrues to the converted cutoff clamped between the prior
  book clock and current clock, then disables accrual and advances through
  the rest of the interval. The book adds its fee-time offset to pool time.
  The offset writer requires disabled fees and is used in child activation.
  Mode changes store a cumulative funded-seconds observation at the fee clock.
  Root price acceptance and child activation can enable fees again.
  [Services](../../../../solidity/contracts/statoblast/SecurityPoolServices.sol)
  [Root](../../../../solidity/contracts/statoblast/SecurityPool.sol)
  [Settlement book](../../../../solidity/contracts/statoblast/SecurityPoolSettlementBook.sol)
- Purchase prepares the canonical question ledger, checkpoints capital,
  quotes, enforces the fee budget, and pulls the quoted amount. Successful
  admission requires a ready, unforked universe with a valid price and
  sufficient healthy capacity. With a fixed validity end and the same final
  native timestamp, successful admission implies that the purchase, and any
  earlier inserted checkpoint in that uninterrupted price epoch, is before
  the validity end. Preparation can activate a child or register a question.
  Match its effects when applying the subdivision result. Later demand and
  funding checkpoints occur after Services has fixed the charge.
  [Services purchase](../../../../solidity/contracts/statoblast/SecurityPoolServices.sol#L49)
  [Purchase quote and capacity](../../../../solidity/contracts/statoblast/SecurityPoolPurchase.sol)
  [Existing charge model](../Current/README.md)

## Pure subdivision

Match the starting book, question, clock mapping, final observation time and
settlement-affecting actions. An inserted checkpoint inside a funded span
does not replace any fee stream or write any question snapshot. The book's
aggregate integral is the sum of stream rates times native fee time clipped
at each normalized end. `_feeIntegral` reconstructs it from the rate root's
ended-rate and rate-times-end prefixes and the total rate. Subtracting the
integral at a common midpoint telescopes even when a stream expires inside
the span. The split and direct paths debit the same total weight.
An already-paused interval contributes zero to both paths. The same argument
splits a funded span before a matched stale-price pause if both paths pause
at the same fee clock and see the same funded history. Collection of fee
escrow does not advance this integral or reprice net cash.
[Aggregate accrual and rate writers](../../../../solidity/contracts/statoblast/SecurityPoolSettlementBook.sol#L414)

`scaledQuestion` loads a stored question from the persistent root and
subtracts rate times the funded-seconds difference over the interval from
stored start to the earlier of current fee time and stream end. At a common
endpoint with the same stream and funded-seconds history, this gives the
same materialized question units. The book mint adds the scaled principal
increment. Redemption replaces principal with
`ceil(previous * (supply - burned) / supply)`. The persistent writer stores
the full question and advances the root, and a child inherits the sealed
source question root. Fee materialization and scheduling preserve scaled
principal. The raw `question` view converts its memory copy only.
`quoteMintPrincipal` reads scaled principal and computes a prospective
increment. Thus the inserted checkpoint preserves supply and scaled principal
even when fee accrual changes book balances.
[Principal write and inheritance trace](../../inv17/OneResolutionFee/README.md)
[Redemption principal proof](../../inv17/OneResolutionFee/OneResolutionFee.lean#L126)

Let `S = 10^9`, `U` be starting book units, `V` intermediate units,
`W` final units and `N = rawCash * S - carry` starting net scaled cash.
For a debit of `a` with `0 ≤ a ≤ U`, the conversion floors `a * N / U`
when `U > 0`. It adds the incoming carry, escrows the quotient by `S`
and stores the remainder modulo `S`. Reusing INV-17's carry accounting,
`debit_net` proves that net decreases by exactly that floored amount.
`surviving_net` rewrites the remaining net as a ceiling. For
`0 < V ≤ U` and `W ≤ V`, `subdivision_of_debits` proves that the two
paths have the same final units and that their nets satisfy

```text
N_direct = ceil(N * W / U)
N_split  = ceil(ceil(N * V / U) * W / V)
N_direct ≤ N_split ≤ N_direct + 1
```

The upper bound is in **scaled cash**, so the maximum difference is one
billionth of a raw collateral unit. It comes from rounding the intermediate
surviving cash up by less than one scaled unit before multiplying by
`W / V ≤ 1`. A midpoint with zero surviving units has no further weight
to debit in this projection. When both final books are empty the successful
quote returns purchase cash on both paths regardless of carry.

A later observation, different effective funded duration or different
question state can change the valuation economically. Examples include a
different price cutoff or activation, a new stream or redemption, finality
reservation, and a fork allocation or clock offset change. The one-unit
bound requires the common weight debit and starting book. Match funded
seconds and the question snapshot separately to obtain equal question
units. A successful comparison with a different endpoint or preparation
needs its own operand trace.

## Quote and charge condition

For positive final book units `W` and net `N'`, set `B = cash * S * W`.
The mint floors `added = B / N'`. When the question has supply `s > 0`,
it floors `shares = added * s / q` at materialized question units `q`,
then computes `I = ceil(principalWeight * shares / s)`. The ceiling for
credited claim units does not feed this principal calculation for existing
supply. For first mint, `I = added`. The raw principal in either case is
`ceil(I * N' / (W * S))`. The fee applies the cash cap, then the
period ceiling and configured minimum.
[Settlement pricing](../../../../solidity/contracts/statoblast/SecurityPoolSettlementPricing.sol#L54)
[Settlement arithmetic](../../../../solidity/contracts/statoblast/SecurityPoolSettlementMath.sol)
[Current quote and fee projection](../Current/PurchaseAccounting.lean)

- Equal net and the matched reads above give equal charges by INV-50
  Current. A higher net with unchanged increment also covers the charge.
  If the split net is `N_direct + 1`, the added-unit floor is unchanged
  exactly when `floor(B / N_direct) ≤ B % N_direct`.
  Unchanged minted shares suffice for existing supply even when added
  units fall. The same applies if increment rounding absorbs the change.
- For a first mint into a nonempty book, Solidity's unit-precision guard
  gives a quote of either cash or cash minus one raw unit. For positive
  cash, it quotes full cash exactly when `B % N' < W * S`. In particular,
  both quotes are cash-capped whenever both final nets are at most
  `W * S`. The fee minimum and both-cash-capped cases apply independently
  of subdivision.
- For an above-minimum reference charge `F`, write
  `T = annualBps * purchasePeriod`, `D = 10,000 * 365 * 86,400`,
  and `L = floor((F - 1) * D / T)`. Here `T > 0` follows from an actual
  above-minimum charge. Using `covers_charge` and inverting the raw-value
  ceiling, the later successful nonempty quote covers `F` **exactly** when
  `L < cash` and `I * N' > L * W * S`. This test works with differing
  later inputs as well. If the final units match, the reference establishes
  the cash test and a positive margin. Writing `X` for direct
  `I * N_direct` and `Y` for split `I * N_split`, the exact condition
  is `max(X - Y, 0) ≤ X - (L * W * S + 1)`.
- The same threshold can be tested before rounding the new increment.
  Let `k = floor(L * W * S / N')`. A first mint needs `added > k`.
  An existing-supply quote with positive scaled principal `p` needs
  `(floor(k * s / p) + 1) * q ≤ added * s`. This inverts the increment
  ceiling and the share floor. With zero scaled principal and existing
  supply, the quote is zero and the charge is the minimum.

## Check and limits

Run `bash formal/solidcore/inv50/Checkpoints/check.sh` from the checkout.
Use Lean 4.36.0 and native solc 0.8.35 on PATH, or set `LEAN` and
`SOLC` to their executable paths. The source binder requires the baseline
Git commit. If a shallow checkout lacks it, run
`git fetch origin 4874d5987c912678318d0dc64bb522d931910752`. It checks baseline source bytes,
compiles the production Statoblast AST with solc 0.8.35, checks resolved
calls and the principal assignment inventory, and obtains the scale from
the compiler AST. It widens legacy 0.8.28 pragmas in memory for AST
resolution. In a temporary directory, Lean 4.36.0 compiles only the
relevant current INV-17 and INV-50 arithmetic declarations and
[the checkpoint proof](Checkpoints.lean), with warnings treated as errors
and a transitive axiom allowlist enforced for all eight theorem roots.

This is a success-domain arithmetic proof with source correspondence.
The source checks do not prove an execution refinement for persistent-tree
queries, authorization, price and funding mode histories, or checked
arithmetic and rollback. Success assumes the production guards, including
the cash and weight widths, positive backing for a nonempty mint, the
minimum exchange rate where applicable, liquidity and exact token transfers.
The residual theorem determines which successful quotes cover the
reference even if their intermediates change. The remaining no-discount
obligation is to show that every relevant reachable unmatched-checkpoint
comparison satisfies this residual or an automatic coverage case. The bound
on net cash alone does not establish that result. The provider vesting-rate
clause is outside this check.
