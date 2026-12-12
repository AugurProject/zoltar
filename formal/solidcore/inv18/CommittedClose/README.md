# INV-18 committed closing accounting

`Inv18.CommittedClose.accounting` composes the published INV-18 public trace,
INV-20 controller reads, and INV-54 engine finalization from
`dcc4397825`. Its book is the committed state immediately **before the first
successful opened finalization**. Its oracle and capital operands refer to the
fixed bidding deadline. An early refund that commits between those two points
is part of the book history.

The observed engine calldata contains the two ABI words for cap and floor.
The same committed call records the block timestamp. The calldata read
relates both words to the controller's live read, and the block timestamp
read is keyed by the same occurrence. The proof derives the engine encoding
from those reads, executes finalization using the observed call, and proves
that both calldata words equal the INV-20 deadline operands. The finalized
getter returns the clearing from that run.
Its filled lots form the greatest feasible prefix after removing the IDs of
committed early refunds. Feasibility uses eligible demand, the deadline cap,
and the cost of the whole prefix at the larger of the deadline floor and
the eligible marginal minimum.

For a positive fill, all five engine fields follow from
`PublicView.expected`. The rate is the larger of the closing floor and the
minimum at the last filled ordinal in the represented raw tree, which is the
tree the engine searches. Raised collateral is filled lots times lot value,
sold REP is filled lots times that rate, and the limit flag records equality
with the closing cap. A zero fill stores the default clearing. These are
engine amounts. The controller can subsequently clip its returned
`raisedAttoEth` to the shortfall and burn the excess.

## Solidity correspondence

| Source | Proof boundary |
| --- | --- |
| Controller `open` and engine `startRepairAuction` | `OpenedTerms` joins the post-open target, lot size, unrounded inventory, grid and deadline to one engine whose controller is the adapter. The positive lot size and uint128 target-times-lot bound come from start. |
| Controller `submitBid`, `refundBid` and engine bid writes | `Trace.history` yields the packed book and `Trace.refund_log_complete` yields ordered, occurrence-keyed payout evidence. The filter uses the full logged bid IDs. |
| Controller `finalize`, `_fundedQuote` and `_lotFloor` | The live read gives zero words for an ineligible quote, or the controller target and rounded floor for an eligible quote. `ClosingRead.close_operands` relates both observed words to the deadline read. |
| Engine `finalize`, `previewFinalization`, `_fundedLots` and `_lotAt` | `Finalization.successful_readback` extracts the fresh preview from the successful run and identifies its stored clearing. `Eligible.represented_final` proves eligible maximality and `PublicView.represented_preview` identifies the whole struct. |

## Assumptions

- The public trace starts at the identified engine's successful open and
  contains every committed submission and early refund in order through the
  pre-finalization snapshot. The inherited trace premises cover the packed
  tree, row and scalar projections, checked writes, frames, successful pulls
  and refund sends, and the absence of relevant mapping collisions.
- The adapter, engine, Zoltar instance, child, parent schedule, feed and
  capital reads refer to that auction. The capital traces, native fork
  witness and canonical report attempts inherit the INV-20 execution
  correspondence. The native witness uses the same fork read at the
  finalization occurrence. The controller projection assumes the eligible
  arithmetic branch succeeds with its configured positive divisors and
  uncertainty below the scale. The computed live floor fits uint256, so
  conversion to the engine word is exact. The cap comes from the stored target.
- The engine invocation uses the trace endpoint as its pre-write memory.
  `CommittedFinalizations` is external evidence keyed by the auction binding
  (including its engine address), occurrence, observed cap/floor and block
  timestamp, pre-state, post-state and engine clearing. The
  `calldataRead` premise supplies the controller-to-engine call projection
  at that occurrence. The `timestampRead` premise identifies the timestamp
  with `blockTime occurrence`. The external commitment evidence covers the
  authorized controller transaction and its transfers. The run equality
  supplies the engine computation and writes. `runObserved` checks the
  raw cap against the stored engine target selected by eligibility and the
  raw floor against the eligibility gate, then calls the committed
  `Finalization.run` with the observed floor and timestamp. `MappingApart` requires
  bid and node slots 0 through 2 to avoid scalar cells 7 and 9 through 14.
  The proof works at the level of these transaction projections.

The cap and floor observations are constrained by the controller read.
The successful preview supplies its guards and the reachable AVL bound
supplies the engine's traversal budget.

## Focused replay

Use Python 3.9+, Lean 4.36.0 and native solc 0.8.35+commit.47b9dedd.

```sh
LEAN=/path/to/lean SOLC=/path/to/solc python3 -IB formal/solidcore/inv18/CommittedClose/replay.py
```

Replay checks the published source bindings, rebuilds only the relevant
import closure in temporary storage and checks every printed axiom report
against Lean's standard allowlist. It uses the published INV-20
`ClosingRead/Proof.lean` pinned by digest. The positive example initializes
the engine with inventory 100 and grid 21, giving a rounded maximum bid of 84. A funded
opening report gives an admission floor of 42. In the [shared two-bid fixture](../../shared/fixtures/TwoBidAuction.lean),
two public submissions deposit 100 each. The later, cheaper bid displaces ID 1, whose refund
commits at deadline + 1. The close occurs one second after the modeled
native fork, uses operands `(1, 63)`, and stores `(63, 1, 100, 63, true)`.
The example applies `accounting` to the trace and checks that filtering
removes ID 1 and leaves ID 2. The empty-book control executes two calls
with different calldata that produce identical clearing and storage.
The `(0, 0)` call fails the controller operand equality.
