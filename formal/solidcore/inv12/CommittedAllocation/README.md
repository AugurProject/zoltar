# INV-12 at first committed recovery

`firstRecovery` takes a `CommittedRun` from the first freeze of a
source through its first recovery. Each positive materialization advances the pending-bid and inventory
projections together. Each choice uses the same returned owner position in
ExportInventory and in the native-key ChoiceWrites machine. Zero-fill claims
update pending state, and a frame covers calls that preserve the tracked
inventory and choice words. Foreign choices execute the same checked
coordinator machine and leave the target ledger projection unchanged.

The proof builds the inventory execution, coordinator write history, and
JournalKeys occurrence list from those constructors. It derives
`Journal.Valid` from the physical freeze, the local guards, timestamp order,
and finite request coverage. The requests include actual prepares and choices,
including repeated outcomes. The native-key certificate compares keys across
sources and allows same-source key reuse.

`recoveryOperands` identifies the cash, commitment and assigned-cash words
available immediately after recovery's inline freeze check. The recovery
row comes from the same timed journal, replayed from coordinator deployment.
`FirstFunding.firstness` derives the unfunded flag from the absence of earlier
committed target recoveries. The observed terminal attempt supplies the entry
and outer commit evidence. The proof checks the first freeze timestamp and
the increment of 256 in the packed fork word. The terminal assigned word
agrees with the checked ChoiceWrites updates on that stream. It equals the sum of cumulative branch floors, with one summand per
distinct key with positive chosen commitment. The theorem relates those
commitments to the actual counters at the covered source keys. A branch whose
cash floor is zero still counts.

With frozen cash `C`, frozen commitment `K`, residual commitment `R`, and
positive branch commitments `k_i`, the proof derives the first neutral basket
`N = C − assignedCash`, conservation `K = exported + R`, and for `K > 0`,

```text
K * N = C * R + sum_i ((C * k_i) % K)
```

Coverage of the frozen pieces implies `exported = K`. Whenever
`exported = K` and the derived branch count is `b > 0`, the first neutral
basket is at most `b − 1` raw units.

## Physical execution premises

- **First cut and prefix.** Decode the canonical coordinator, Zoltar, pool,
  ledger, index, settlement and reporters for the source. Observe the first
  successful freeze arms, including the checkpoint, totals return, sealed
  cash, saved commitment, readiness and source fork time. Observe a complete
  indexed tree and owner-slot projection at the cut, including batch
  sentinels, local checked refreshes, and the engine's installed outstanding
  cohort. The pre-cut coordinator history starts at deployment and covers
  all tracked writers. The pending seed covers the canonical engine and
  ledger from initialization. Pre-cut materializations are already reflected
  in ordinary positions. A standalone freeze or a freeze inside the first
  choice, preparation, or terminal recovery can supply this cut. For an
  inline freeze, the cut and remaining effects share the enclosing
  transaction's commit.
- **Committed calls.** Decode the actual chronological call or batch-iteration
  boundaries, with the same source, owners, IDs, filled lots, checked words,
  and delegate storage throughout. Bind the winning delivery to the same
  outstanding piece and the canonical engine path. Match each export guard
  to its packed pending word and engine-owner/fill reads. Observe the settled
  owner slot, exact five-field return, accompanying target and prepared child,
  and successful import on that child. The source window and checked
  arithmetic correspond to the runtime deadline and uint widths. The
  full-product floor semantics of `mulDiv` are a library premise. Establish
  physical mapping separation, canonical native deployment and reuse, and
  the indicated frame across external effects. Frames include duplicate bid
  claims and reverted attempts whose ancestor rollback discarded their writes.
- **Terminal call.** The recovery argument is the actual public call's source
  and block time, question, sender and share amount. Decode entry and lock
  checks, the source deadline, the inline freeze or frozen shortcut, and
  the first funding arm. The modeled successful terminal call requires
  outer commit through the conditional withdrawal, question and recovery
  right checks, complete-set consumption, recovery accounting, payout and
  modifier exit. Those effects frame the projected fork and choice words.
  The attempt history covers every tracked writer from deployment through
  the terminal call. Its observations align with the pre-cut events and the
  timed post-cut entries, including frames for reverted attempts. A recovery
  whose outer transaction reverts leaves firstness intact. An earlier
  committed target recovery makes the terminal firstness premise impossible.

## Shared fixture prefix

Both fixtures use the same timed genesis prefix. An undisputed report
submitted at time 100 settles and is accepted at time 580. At acceptance the
genesis index and settlement book are empty. The accepted report's amounts
are 100 and 99, giving a conservative price of 10¹⁸ and cash and REP
exposure limits of 9,900. At time 581 the fixture places four attoREP behind
an active commitment of two at the 20,000 BPS multiplier. At time 582 the
price is still fresh. A funded purchase of two raw collateral units with
zero fees fits the available capacity and raises demand from zero to two,
within eligible commitment. The new-question quote mints two shares. The
empty-book branch of `_mintUnits` credits 2 × 10⁹ scaled units, leaving
two raw units of cash in the book. The live book seals at the genesis fork
at time 583 with that cash and those units, using zero fee carry and no
matured claims. The funded-book target gives `requiredForkCash` of two.

Both fixtures prepare the same native child during the choice window and
commit a separate `startBranch` after choice close. Without any parent
choices into that branch, assigned parent cash is zero and all four
attoREP of backing become auction inventory. The shortfall of two meets
the minimum lot, and the covering-lot calculation yields one lot costing
two. Before activation the child's cash exposure is
`max(max(index commitment, auction commitment), demand) = max(max(0, 2), 0)`.
The REP exposure is inventory plus pledged REP, or four plus zero.

The child accepts its own undisputed report before opening the auction in
the same time slot. It uses the same final report amounts and price as the
genesis report, with the child's derived exposures. The quote is fresh at opening and expires 780 seconds later. The auction
closes one day after opening. At close the report’s settlement age is exactly
one day, and its exposure limits still cover the auction. The two-unit
lot requires four attoREP on a two-unit grid. The submitted bid funds one
lot, its id and bidder supply both pending history and the installed
cohort, and its positive fill supplies the liability at the cut. The
fixture finalizes at the recapitalization deadline. The schedule rules out
starting at finalization and still leaving time for a valid auction. The
child forks at its earliest time, one week after that deadline.

Lean checks the timed report acceptances, the projected genesis purchase
funding and demand inequalities, the book arithmetic, and the auction
operands and commit flags. Physical execution still supplies canonical
genesis setup, report requests, token balances and transfers, index
writes, question admission and mint callbacks, the lack of intervening
book changes, and native fork eligibility. Child preparation, migration,
auction creation, clearing, and installation likewise require physical
execution. The later child cash and commitment at the recovery cut are
observed premises. They require intervening child activity beyond the
auction, including any needed price renewals, healthy backing, and
additional settlement funding.

The fixture observes the cohort import return during committed
finalization. The canonical child index is a fresh clone. Its counters start
at zero, and opening imports leaves them there. No parent choices into
this branch and no other committed position creations precede installation.
The positive-fill install calls `importPosition` with batch zero.
`_create` preincrements `lastPositionId` and `lastNode`, so the install
returns position 1 at leaf 1. The delegate persists that return in the
cohort slot and emits it. Both histories use the same return for the cut,
the active root and the cohort debited by the winning delivery.

The post-activation prefix assumes committed ordinary creates for holders
4, 1, 3 and 2, in that order. They receive IDs 2, 3, 4 and 5, at
leaf nodes 2, 4, 7 and 10. Each creation joins the active cohort leaf,
so each insertion also consumes a branch node. Holders 4, 1 and 3 queue
full exits into batch 2 before it is promoted, with stale prices
preventing automatic service while the requests are entered. The second
and third queue insertions allocate branch nodes 6 and 9. Holder 4 has
the greatest price key, and holder 1 precedes holder 3 on their tied keys.
A later fresh, eligible service promotes batch 2 and retires holder 4,
leaving branch 9 over holders 1 and 3. Holder 2 then creates and queues
into the empty next batch 3 without immediate service. The prefix assumes
the necessary price renewals, released REP reserve, adequate spare
commitment for holder 4's service, and no other committed position or tree
allocations between these steps. The retired owner's slot still points to
the detached leaf at the cut.

Lean checks the counter arithmetic and its agreement with the cut's
forward and reverse node mappings, all owner slots, and the delivery and
settled export references in both histories. Replay checks the source
instructions that allocate, store and use those IDs. These checks take the
committed creates, queue changes, service, and underlying token and price
operations as physical execution premises. The bidder already owns
position 3, so delivery merges into that position and leaves the owner
slot unchanged. The two exports into the same child read commitments
4 and 8. The full history adds a third export of 4 from position 4.

Both histories include an earlier reverted recovery. The
negative fixture changes only that attempt's commit decision and proves that
firstness fails for both histories.
With frozen cash 5 and commitment 16, the partial fixture exports 12, leaves
4, assigns 3 and funds 2. The full fixture adds a choice at a second native
key, exports 16, assigns 4 and funds 1. Its rounding dust meets the bound.

## Focused replay

Use Linux Lean and Lake 4.28.0 and native solc 0.8.35
(`0.8.35+commit.47b9dedd`). Run from the Zoltar checkout with both Git
objects below available. Lake resolves dependencies from the pinned manifest.

```sh
work=$(mktemp -d)
core="$work/core"
git clone --no-checkout https://github.com/paradigmxyz/solidity-lean.git "$core"
git -C "$core" checkout --detach 6f899b80263ba63aa69b46aed4907c9e37e0b06e
git show da8c80a1d7704238c558340f3f7ba92219d374b1:formal/solidcore/solidcore.patch > "$work/solidcore.patch"
git -C "$core" apply "$work/solidcore.patch"
(cd "$core" && lake build SolidCore.Solidity.Checked SolidCore.Solidity.Interpreter)
python3 -IB formal/solidcore/inv12/CommittedAllocation/replay.py \
  --lean "$(command -v lean)" --solc "$(command -v solc)" --solidcore "$core"
```

The journal dependency checks the SHA-256 of all six resolved native-key
modules against the pinned `verify_key_modules` manifest in
`formal/solidcore/inv11/ChildSlots/replay.py` before using them.

Replay extracts the tracked inputs from Git object
`20b89dd32a7ea763ceaf71ad7c4e92277aaf2b48`. It compiles the pinned Solidity
with native solc, checks the branch, auction, report, purchase, settlement, recovery and choice source
bindings and storage layout, rebuilds the relevant Lean modules in scratch storage, and audits
the exact axiom sets of the new theorems and fixtures. Only the new package
is taken from the worktree.
