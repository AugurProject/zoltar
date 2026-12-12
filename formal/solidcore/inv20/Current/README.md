# INV-20 on main: closing observation

This runner proves the current INV-20 text against main
`4e35331bccf864d51559617cd82986ab517b20bc`. The parent directory keeps the historical
proof of the earlier text, from before #1905. Back then a native child fork could not occur
before close.

## Clause

[Catalogue](../../../../docs/reference/invariants.html#inv-20) at `4e35331bcc`,
verbatim:

> Closing eligibility uses the close instant. A native fork of the child, before or after that
> instant, does not cancel the sale: bidding and preparation price reports continue to the fixed
> close, and winning lots join the child's own fork, whose choice window starts at branch
> activation. A final-day observation can qualify even if its short ordinary price window has
> expired by the time finalization runs.

| Sentence or part | Evidence | Coverage |
| --- | --- | --- |
| Closing eligibility uses the close instant | `eligible_iff`. `eligible` takes the close and the quote, not the finalization time. `fork_does_not_cancel` and `delayed_native_close` show that a delayed finalization sends the engine the same request. The binder ties `finalize` to `_fundedQuote(feed, deadline, ALLOW_EXPIRED_QUOTE) && deadline - lastSettlementTimestamp() <= 1 days`, with `deadline = closesAt()` (clone word 3). | Proved |
| A native child fork, before or after the close, does not cancel the sale | `fork_does_not_cancel`: no fork time is an input to the request. The binder rejects any fork-time read in `finalize`, `_fundedQuote`, `_clear`, `_fundedLots`, `_lotFloor` and `submitBid`. | Proved for the projection; the absence of fork reads is a binder check |
| Bidding continues to the fixed close | Binder: `submitBid`'s only time guard is `block.timestamp < closesAt()`, and it reads no fork time. The close is `_recapitalizationDeadline(parent)`, bound into the clone at creation (`_createBranchRepairAuctionIfNeeded`). | Source check, no Lean theorem |
| Preparation price reports continue to the fixed close | `preparation_reports_until_close`: for a started, unready branch, reporting is open exactly while `now < close`, for every child fork time. `selected` and `frozen_until_finalize`: the canonical tuple is the newest accepted observation before close and stays fixed after it. Binder: `isPriceReportingOpen` and its use in the feed's `_requestPrice` and `_validateSettledReport`. | Proved |
| Winning lots join the child's own fork, whose choice window starts at activation | `choice_window_from_activation`: the choice deadline is `max(forkTime, activation) + FORK_CHOICE_TIME`, at least the full window after activation. It equals that when the child forked before activation. Binder: `_finalize` settles the auction and installs the winning cohort in the child's capital ledger before writing the activation anchor and setting `ready`. `_freeze` and `choose` require a ready clock. | Partial: timing is proved; that the installed cohort enters the fork's frozen capital is a source argument (the cohort sits in the child ledger that `_freeze` freezes) |
| A final-day observation qualifies after its ordinary window expires | `expiry_does_not_change_eligibility` and `boundaries`. The observation at `close - 1 day` qualifies and one second earlier fails. One at exactly close qualifies and one after close fails. Limits are inclusive. Binder: `ALLOW_EXPIRED_QUOTE = false` is the `requireFresh` argument. | Proved |

## Source correspondence (main)

Paths are under `solidity/contracts/statoblast/`.

- `SecurityPoolForkCoordinator._createBranchRepairAuctionIfNeeded` (348–356) creates the
  clone with `_recapitalizationDeadline(branch.parent)` as clone word 3. That deadline is
  `_choiceDeadline(parent) + FORK_RECAPITALIZATION_TIME` (149–151). The parent's choice
  deadline is `max(forkTime, wallAnchor) + FORK_CHOICE_TIME` once the parent clock is
  ready (130–136).
- `SecurityPoolRepairAuction.finalize` (224–258) requires `block.timestamp >= deadline`. It
  computes eligibility at `deadline` as above and requests `_clear(eligible ? targetLots : 0,
  floor)`. `_fundedQuote` (386–394) with `requireFresh = false` ignores `priceValidUntil`.
- `isPriceReportingOpen` (156–161): a started, unready branch is open while
  `block.timestamp < _recapitalizationDeadline(parent)`. The child's fork time is consulted
  only after activation. `SharedPoolPriceFeed._requestPrice` (257) and
  `_validateSettledReport` (423) enforce it, and `_completeReport` replaces the tuple only for
  a strictly newer accepted observation.
- `SecurityPool.oracleExposure` (219–223) is `max(commitment, repair commitment, demand)`.
  `repairAuctionExposure` fixes the repair commitment at `chosenCommitment + targetLots *
  lotAttoEth` until activation. `delayed_native_close` takes the explicit premises: imported
  commitment at most the chosen commitment, and zero demand before activation.
- `_finalize` (363–378) settles the auction (`_settleBranchRepairAuction`, which installs
  the cohort), writes the activation wall anchor and only then sets `ready`. `_freeze`
  (228–232) requires a native fork and a ready clock, and `choose` (241–245) requires
  `block.timestamp < _choiceDeadline(source)`.

`Completion.passes` abstracts every other report guard and the success of the canonical
write. Arithmetic is over natural numbers on successful Solidity paths.

## Changed statements

Compared with the historical `Inv20.lean`:

- `eligible`, `engineRequest`, `update` and `reportingOpen` drop the fork-time argument of
  the auction predicate. Main's `finalize` has no fork test (#1905 removed
  `fork == 0 || close < fork`). `reportingOpen`'s fork argument now matters only after
  activation.
- `cooldown`, `native_fork_preserves_eligibility` and `acceptance_precedes_close` are
  removed. The cooldown no longer exists, and the old premise `earliest parent ≤ fork`
  is false on main. `fork_does_not_cancel` replaces the eligibility statement for every
  fork time.
- `delayed_engine_request` becomes `fork_does_not_cancel`, without the reachability premise.
- `delayed_native_close` and `closing_exposure` are unchanged apart from the dropped
  argument.
- `preparation_reports_until_close` and `choice_window_from_activation` are new.
- `boundaries` drops the old fork-at-close case, which has no counterpart on main.

## Replay

```sh
python3 -B formal/solidcore/inv20/Current/check.py /path/to/solc-0.8.39 /path/to/lean
SOLC_039=/path/to/solc-0.8.39 python3 -B formal/solidcore/inv20/Current/test_check.py
```

The mutation test rejects six changes:

- the close instant;
- a fresh-quote requirement at close;
- a fork-time read in `finalize`;
- the close word;
- the reporting cutoff;
- the choice-window anchor.
