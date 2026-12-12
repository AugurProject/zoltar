# INV-09 common settled source cut

[SettledExports.lean](SettledExports.lean) supplies the common source cut
required by INV-09 OrderHistory. A source observation consists of the
actual ledger owner slot, the retirement order at that position, and
the positive difference between live commitment and retained commitment.
The observation exists only for a nonzero slot with a queued batch and
a positive difference. The proof transports it from the cut to each
queued export, binds it to the settled ID and the order in the returned
payload, and builds the corresponding OrderHistory import.

| Committed source path | Effect on the observation |
| --- | --- |
| Ordinary export, earnings claim, or the free-principal withdrawal arm | Settlement keeps a live binding. A zero-commitment slot can clear because it has no positive queue observation. The index claim touches fee and health tags and may mark retired REP claimed. |
| Independent materialization, repeated or first zero-fill claim | The duplicate guard returns the existing ID. A first zero-fill claim marks the bid and decrements its bidder's pending counter, then returns the existing ID. |
| Independent materialization, first winning claim into an empty settled slot | The active cohort loses its share. The bidder gets a fresh active position, so the owner can acquire a slot without acquiring a queue observation. |
| Independent materialization, first winning claim into an existing settled slot | The receiver retains its ID and order. The active cohort has no queue observation. For a queued receiver the same commitment increment goes into both the total and the retained target, leaving the difference unchanged. The reinsertion clear can only remove an already fulfilled request. |
| Registration, projected frames and rollback | Registration changes the pending projection. Projected frames preserve slots and the account operands, and a reverted outer call keeps both projections. |

Winning materialization can change REP, commitment, retained commitment,
health and fee state. Dead-slot settlement and active creation can
change raw owner slots. The observation omits the raw batch ID,
current-batch selector, normalized batch label and export target.
The actual normalized batch and positive REP enter at each export
through the existing ChoiceCall proof.

The winning transition uses the same canonical bid read and first-claim
write as PendingHistory, the same bidder and filled lots as its winning
delivery, the cohort ID read by that delivery, and the same physical move
as ExportInventory. The pending_and_common theorem supplies the pending
witness for the export guard and the common ID and key equalities for
that call. The import_step theorem extends one child's open history with
the actual returned key and reduction. The committed choice list rules
out an earlier import with the same key even when the new key is below
the watermark. After sealing, OrderHistory.SealedHistory.ahead interprets
a successful read against the then-current points. The sealed_prefix
theorem also proves that the next sequential allocation after a clear
is fresh and its read with fuel 65 returns the prefix through the old
watermark, given the checked key space and total-bucket word bound.

## Remaining execution correspondence

- At a cut after source freeze, decode the same source universe's ledger
  slots and index leaves. Supply nonzero slot injectivity and the
  ReservationHistory representation. For each positive queued
  observation, link the cut order and reservation words to its index
  position and live commitment difference. Freeze totals and the
  pending bid catalogue do not establish this initial pointwise link.
- For the concrete suffix, resolve the host, index, delegates, selected
  repair auction and engine to the same addresses throughout. The open
  guard excludes the takeover wrapper and ordinary pledge-changing
  paths after the native fork. For each committed independent batch
  iteration, supply its scoped pending-history reads, account and slot
  readbacks, checked arithmetic and the matching winning Delivery and
  ExportInventory move. Account for settlement before the receiver ID
  is sampled, fresh ID exclusion from all existing slots, successful
  active cohort and live receiver checks, and projection of unaffected
  leaves through tree updates. Treat failed outer calls as rollback of
  all iterations. Establish frame evidence for the other reachable
  calls, storage aliases, delegates and callbacks. The source checker
  binds the selected production paths and layouts. The Lean suffix
  consumes these local readback facts.
- At export, bind the pending guard and final settlement read to the
  same owner, and align the clearing pieces and delivery IDs with the
  ExportInventory suffix as required by PendingHistory.ExportRead.
  Join that export to the committed coordinator call and exact payload
  at the canonical child. The child history still requires choice
  freshness, clean initial index storage, the blank order at an
  allocated ID, the successful sync and its written buckets, and the
  seal and later operational write projections. Match the prefix read
  to that child's index, position and post-seal storage. This result
  covers positive queued reductions. A zero-order fallback without a
  positive represented source reduction needs a separate origin proof.

## Replay

From the repository root, using native solc 0.8.35, Lean 4.36.0 and the
pinned SolidCore dependency build used by INV-12:

    python3 -IB formal/solidcore/inv09/SettledExports/replay.py \
      --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
      --solc /tmp/zoltar-solc-0.8.35 \
      --solidcore /tmp/i50-final-apply

The driver exports Git baseline fb35e95b58 into scratch, runs the
existing pinned production checks and rebuilds the proof imports there.
The new source checks bind independent and open-gated materialization
callers, the same typed share-move entry, the settlement and merge write
operands, and the shared host/delegate owner slot layout. The driver
compares exact transitive axiom reports for the bridge and its fixtures.
[Fixtures.lean](Fixtures.lean) exports across two cuts around a
winning merge and duplicate claim, imports higher then lower, and checks
the next key and prefix after sealing. It rejects a reused key, a changed
owner binding, and a changed positive reduction.

## Main port status

Not yet replayed on main `4e35331bcc`. The runner rebuilds the INV-12
FreezeInventory, ExportInventory and PendingHistory dependencies, which still pin
earlier revisions and are not yet ported. Its version strings already expect solc
0.8.39; until those dependencies are ported it remains historical evidence.
