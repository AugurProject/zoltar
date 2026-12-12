# INV-67 public ordinary complete-set histories

`History.toPortfolio` constructs a `Portfolio.Run` for one actor's successful
public purchases and complete-set redemptions across questions in one book.
`deposits_only` gives the bound at any prefix with zero opening complete-set
holdings:

```text
sum of payout operands + sum of current ordinary redemption quotes
    ≤ sum of book deposit operands
```

The opening book can contain incumbent cash and units. Each outstanding quote
requests the actor's current complete sets and uses the same endpoint and
accounting clock. The sum measures independent quotes at that endpoint.

## Opening a suffix with existing holdings

Issue #1874 concerns where the deposit and payout counters start. The checked
theorem `positive_redemption_without_suffix_deposits` takes the existing
two-purchase history from zero holdings and starts the suffix immediately
before its first redemption. At that boundary the actor owns a complete set
in the question being redeemed. The sole suffix call successfully burns one
set and pays one collateral unit, with zero deposits in the suffix.

For any ordinary funded, no-fee, unscheduled history measured from such a
boundary, `suffix_allowance` derives the bound from Portfolio:

```text
suffix payouts + sum of endpoint ordinary redemption quotes
    ≤ suffix deposits + opening portfolio allowance
```

The allowance is the opening Portfolio potential divided down by the scale.
It accounts for holdings already present when the counters start.

## What the proof derives

- `Balances.held` takes the minimum of the Invalid, Yes and No token balances.
  The source split adds the same share operand to each actor balance. The
  source merge subtracts the same operand from each with checked subtraction.
  The Lean lemmas derive the exact increase and decrease in complete sets, and
  derive burn ownership from the three successful subtractions. Unequal outcome
  balances are allowed.
- `deposits` sums the cash operands of successful pulls into settlement custody.
  `payouts` sums the cash operands of successful sends back to the actor. A
  zero-valued send is skipped and contributes zero. The separate purchase-fee
  pull is outside book deposits. Neither counter comes from an event or from a
  net balance computed over unrelated transfers.
- `Step.toPortfolio` reconstructs each arithmetic transition with those holdings
  and operands, and `History.toPortfolio` composes the transitions.
  `History.common_clock` propagates the clock across the history.
  `Snapshot.quoteSum_eq` reuses the ordinary source quote theorem and
  `deposits_only` applies the zero-opening-holdings Portfolio result to that
  run.

## Remaining source projection obligations

- Materialize committed positive calls and select one registered book, the
  correct question IDs and the matching ShareToken instances and universe
  keys. Match the same actor as purchase payer and share recipient, and as
  complete-set redeemer and collateral recipient. Read actual token balances
  at those keys. Show that the snapshots cover every question traded or held
  by the actor if the quote sum is to represent the entire position.
- Show that the book is operational, funded, unsealed, unfrozen and
  unscheduled, with zero purchase fees and no holding-fee charges or fee-stream
  debits. Match the accounting clock used in purchase, burn, checkpoints,
  refresh and quote calls. For public Through quotes, match the effective clock
  and show the fee projection leaves the accounting inputs unchanged. Match
  each quote request to the minimum balance at the endpoint.
- Supply the boundary `WellFormed` witnesses, including distinct IDs,
  economic supply and unit consistency, carry bounds and funding at the
  stored target. Match the empty-book mint target premise where applicable.
  `Step` takes local source projection equalities for the mint return,
  the release amount passed to `Collateral.send` and the stored writes.
  Validate representable operands, checked arithmetic and the funded release
  branch against the captured calls. The write equality also supplies the
  frame for unchanged questions and the absence of interfering changes,
  including writes during a receiver callback.
- `roundingEscrow` is a cumulative accounting field for whole raw units
  diverted by rounding. At public boundaries, recover this increment before
  collection or track it across collections. The settlement engine can sweep
  fee cash during a successful call, so its ending fee-cash slot alone does
  not supply this field. Retained fractional carry is read separately, and
  whole rounding cash contributes neither to actor deposits nor payouts.
- The binder checks pinned source clauses and the inherited typed arithmetic
  inputs. Extraction of these witnesses from concrete Solidity executions
  remains outside the Lean model. The replay exercises a projected funded
  two-question prefix with incumbent supply, two purchases and one redemption.

## Focused replay

Run from the repository root with Lean 4.36.0 and Solidity 0.8.39.

```sh
LEAN=/path/to/lean SOLC_039=/path/to/solc-0.8.39 bash formal/solidcore/inv67/PublicRun/check.sh
```
