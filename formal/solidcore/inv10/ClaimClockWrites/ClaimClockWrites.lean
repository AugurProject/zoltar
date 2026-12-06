import ReceiverHistory
import ClockGuards

namespace Inv10.ClaimClockWrites
open CommittedClaim ClaimSettlement Comparison ReceiverHistory TreeClock TreeClock.CohortClock

/-- Raw position-to-node binding and the independent liquidationPenalties
mapping of one index. Allocation is the sole writer of the binding. -/
structure Book where
  last : Nat
  node : Nat → Nat
  penalties : Nat → Penalty

inductive Writes : Book → Prop where
  | init : Writes ⟨0, fun _ => 0, fun _ => ⟨0, 0⟩⟩
  | allocate {s} (node : Nat) : Writes s →
      Writes {s with last := s.last + 1, node := writeKey s.node (s.last + 1) node}
  | takeover {s} (id start prior reward : Nat) : Writes s → s.node id ≠ 0 →
      Writes {s with penalties := writeKey s.penalties id ⟨start, prior + reward⟩}
  | deletePenalty {s} (id : Nat) : Writes s →
      Writes {s with penalties := writeKey s.penalties id ⟨0, 0⟩}

theorem unused_position {s : Book} (w : Writes s) :
    ∀ id, s.last < id → s.node id = 0 ∧ s.penalties id = ⟨0, 0⟩ := by
  induction w with
  | init => intro _ _; exact ⟨rfl, rfl⟩
  | allocate node prev ih =>
    intro i hi
    dsimp at hi ⊢
    rw [writeKey, ite_eq_right (by omega)]
    exact ih i (by omega)
  | takeover id start prior reward prev live ih =>
    intro i hi
    dsimp at hi ⊢
    have old := ih i hi
    have different : i ≠ id := by intro eq; subst i; exact live old.1
    exact ⟨old.1, by simp [writeKey, different, old.2]⟩
  | deletePenalty id prev ih =>
    intro i hi
    have old := ih i hi
    exact ⟨old.1, by dsimp; simp [writeKey, old.2]⟩

/-- The nonzero cohort binding and the allocation/penalty writer history
discharge both fresh-ID premises of the committed standalone owner read. -/
theorem standalone {s : State} {bid caller last : Nat} {nodes : Nat → Nat}
    (writes : Writes ⟨s.context.lastId, nodes, s.penalties⟩)
    (installed : nodes s.context.cohortId ≠ 0)
    (winner : Winning (context s) bid) (first : s.claimed bid = false)
    (empty : settle (bidderSlot s bid) = none)
    (history : CohortHistory (context s).cohort.threshold
      (eraseRestart (context s).report) (touch (context s).cohort).clock last) :
    let ctx := context s
    let cohort := touch ctx.cohort
    let obs := adverse ctx.report cohort.clock cohort.threshold
    let (id, post) := claimOne s bid caller
    let actual := readOwner post (ctx.auction.bids bid).bidder
    id = ctx.lastId + 1 ∧ id ≠ ctx.cohortId ∧ actual.observation = obs ∧
    actual.displayStart = started ctx.report cohort.clock obs ∧
    actual.elapsed = elapsed ctx.report cohort.clock obs ctx.now ∧ actual.paid = 0 := by
  have within : s.context.cohortId ≤ s.context.lastId := by
    by_cases h : s.context.lastId < s.context.cohortId
    · exact False.elim (installed ((unused_position writes) _ h).1)
    · omega
  exact standalone_receiver winner first empty within ((unused_position writes) _ (Nat.lt_succ_self _)).2 history

/-- The allocated owner's public clock at any later timestamp with framed
storage. Select the same bid and the same index as the merged claim. -/
theorem standalone_elapsed {s : State} {bid caller : Nat} {nodes : Nat → Nat}
    (writes : Writes ⟨s.context.lastId, nodes, s.penalties⟩)
    (win : Winning (context s) bid) (first : s.claimed bid = false)
    (empty : settle (bidderSlot s bid) = none) (now : Nat)
    (later : (claimOne s bid caller).2.context.now ≤ now) :
    let ctx := context s
    let out := (runClaim ctx bid caller).receiver
    (ClaimComparison.readAt (claimOne s bid caller).2 (ctx.auction.bids bid).bidder now later).elapsed =
      elapsed ctx.report out.clock (adverse ctx.report out.clock out.threshold) now := by
  let ctx := context s
  let moved := runClaim ctx bid caller
  have frame := standalone_frame ctx bid caller empty
  have post := first_claim_writes (caller := caller) win first
  have fresh : moved.id = ctx.lastId + 1 := frame.1
  have to : (claimOne s bid caller).1 = moved.id := post.1
  have unchanged : (claimOne s bid caller).2.penalties = s.penalties := by
    change settle (ctx.owners (ctx.auction.bids bid).bidder) = none at empty
    simp [claimOne, first, Nat.ne_of_gt win.positive, ctx] at empty ⊢
    rw [empty]
  have zero := ((unused_position writes) (s.context.lastId + 1) (Nat.lt_succ_self _)).2
  have penalty : (claimOne s bid caller).2.penalties (claimOne s bid caller).1 =
      ⟨moved.receiver.clock.penaltyTime, moved.receiver.clock.paid⟩ := by
    rw [unchanged, to, fresh, show moved.receiver.clock = splitClock (touch ctx.cohort).clock from frame.2.2.2]
    exact zero
  have capital : 0 < moved.receiver.capital.commitment := by
    rw [show moved.receiver.capital = lots (filled ctx.auction (ctx.auction.bids bid)) ctx.auction.perLot from frame.2.1]
    exact Nat.mul_pos win.positive win.commitment
  have read := poststate_read win first (fresh ▸ Nat.succ_ne_zero _) capital penalty
  dsimp only at read ⊢
  rw [ClaimComparison.readAt_elapsed, read]
  dsimp only [readClock]
  unfold elapsed
  split <;> simp_all

/-- The selected receiver may have lazy tags at the last healthy report.
Read both the real and bidder-alone post-claim accounts at a common time.
The two histories supply the latest receiver stamp and the unused penalty
record at the counterfactual allocation. -/
theorem matched_after_accept {s : State} {bid caller last : Nat} {birth t : Cursor}
    {leaf : Leaf} {nodes : Nat → Nat} {q : Quote} {current next : Nat}
    (writes : Writes ⟨s.context.lastId, nodes, s.penalties⟩)
    (history : History birth t) (valid : Valid birth)
    (place : FirstObservation.Placement) (batch : t.batch = FirstObservation.batchId current next place)
    (activeCurrent : place = .current → current ≠ 0) (orderedRoot : PriceOrdered t.root)
    (time : t.writeTime ≤ q.time) (healthy : q.price ≤ t.key.price)
    (unique : UniqueRows (observeCursor t q).root) (selected : Selected s bid (observeCursor t q))
    (live : settle (bidderSlot s bid) = some leaf)
    (win : Winning (context s) bid) (first : s.claimed bid = false)
    (cohort : CohortHistory (context s).cohort.threshold
      (eraseRestart (context s).report) (touch (context s).cohort).clock last)
    (seen : last ≤ (context s).now)
    (priced : leaf.threshold = maxPrice leaf.capital (context s).multiplier)
    (distressed : (runClaim (context s) bid caller).receiver.threshold < (context s).report.price) :
    let ctx := context s
    let bidder := (ctx.auction.bids bid).bidder
    let merged := (claimOne s bid caller).2
    let alone := (claimOne (ClaimComparison.bidderAlone s bid) bid caller).2
    (readOwner merged bidder).auctionStart = ctx.now ∧ (readOwner merged bidder).paid = 0 ∧
    ∀ now principal (after : ctx.now ≤ now),
      let actual := ClaimComparison.readAt merged bidder now (by rw [ClaimComparison.claimOne_now]; exact after)
      let other := ClaimComparison.readAt alone bidder now (by rw [ClaimComparison.claimOne_now]; exact after)
      actual.elapsed = now - ctx.now ∧ vested principal 0 actual.elapsed ≤ vested principal 0 other.elapsed := by
  let nextCursor := observeCursor t q
  have through : History birth nextCursor := history.write (.accept q current next place batch activeCurrent orderedRoot time)
  have latest := latest_after_healthy healthy (ReceiverHistory.replay history valid).2
  obtain ⟨row, _⟩ := selected_receiver through valid unique selected live
  have threshold : leaf.threshold = t.key.price := congrArg (fun r : Row => r.1.price) row
  have report : (context s).report = nextCursor.report := selected.report
  have health : (context s).report.price ≤ leaf.threshold := by rw [report, threshold]; exact healthy
  have epoch : (context s).report.epoch ≠ 0 := by rw [report]; exact Nat.succ_ne_zero _
  obtain ⟨_, observed, opened, _, penalty, _, compare⟩ := winning_fresh_timing
    through valid unique selected live win first cohort seen latest priced health distressed
  refine ⟨opened, penalty, ?_⟩
  intro now principal after
  dsimp only
  let counter := ClaimComparison.bidderAlone s bid
  have compared := compare now principal
  have solo := standalone_elapsed (s := counter) (caller := caller) (nodes := nodes) writes
    (ClaimComparison.alone_winner win) first (ClaimComparison.alone_empty s bid) now
    (by rw [ClaimComparison.claimOne_now]; exact after)
  have actual := ClaimComparison.readAt_elapsed (claimOne s bid caller).2
    ((context s).auction.bids bid).bidder now (by rw [ClaimComparison.claimOne_now]; exact after)
  rw [observed, opened, ite_eq_right epoch] at actual
  refine ⟨actual, ?_⟩
  rw [actual, ← compared.1]
  exact Nat.le_trans compared.2 (Nat.le_of_eq (congrArg (vested principal 0) solo.symm))

/-- Evaluate the source guard at the receiver rekey. Replacing the receiver
moves its tree row first, then optionally stamps its mutation epoch. -/
def afterReplace (s : Cursor) (commitment now expiry liquidation : Nat) : Cursor :=
  if replaceClears commitment s.key.price liquidation now expiry then
    {s with clock := {s.clock with mutation := s.report.epoch}}
  else s

theorem replace_history {start s : Cursor} (history : History start s)
    {path taken pruned other retained commitment price}
    (unique : UniqueRows s.root) (removed : remove 0 path s.root = some (taken, pruned))
    (selected : taken.1.id = s.key.id) (live : 0 < commitment) (now expiry liquidation : Nat) :
    let moved := rekey s (BirthWrites.reinsertBatch s.batch retained commitment) price taken pruned other
    let returned := afterReplace moved commitment now expiry liquidation
    History start returned ∧
    (expiry ≤ now → returned.clock = s.clock) ∧
    (now < expiry → liquidation ≤ price → returned.clock.mutation = s.report.epoch) := by
  let moved := rekey s (BirthWrites.reinsertBatch s.batch retained commitment) price taken pruned other
  have tracked : History start moved := history.write (.replace unique removed selected live)
  refine ⟨?_, ?_, ?_⟩
  · unfold afterReplace
    split
    · exact tracked.write .clear
    · exact tracked
  · intro stale
    simp [afterReplace, replaceClears, Nat.ne_of_gt live, Nat.not_lt.mpr stale, rekey]
  · intro fresh healthy
    simp [afterReplace, replaceClears, fresh, healthy, rekey]

/-- Even when a stale takeover rekey makes the displayed receiver healthy
at the old price, a subsequent claim that leaves it distressed under the
same report reads the original open episode, including its paid penalty.
The comparison evaluates the old episode at the claim's wall-clock time. -/
theorem stale_rekey_then_claim {start s : Cursor} {state : State} {bid caller : Nat} {leaf : Leaf}
    (history : History start s) (valid : Valid start)
    {path taken pruned other retained commitment price}
    (unique : UniqueRows s.root) (removed : remove 0 path s.root = some (taken, pruned))
    (selected : taken.1.id = s.key.id) (live : 0 < commitment) {now expiry liquidation : Nat}
    (stale : expiry ≤ now)
    (wasOpen : adverse s.report s.clock s.key.price ≠ 0)
    (kept : Cursor)
    (replacement : kept = afterReplace
      (rekey s (BirthWrites.reinsertBatch s.batch retained commitment) price taken pruned other)
      commitment now expiry liquidation)
    (later : now ≤ (context state).now)
    (atClaim : Selected state bid kept) (uniquePost : UniqueRows kept.root)
    (slot : settle (bidderSlot state bid) = some leaf)
    (winner : Winning (context state) bid) (first : state.claimed bid = false)
    (distressed : (runClaim (context state) bid caller).receiver.threshold < (context state).report.price) :
    let ctx := context state
    let obs := adverse s.report s.clock s.key.price
    let (id, post) := claimOne state bid caller
    let actual := readOwner post (ctx.auction.bids bid).bidder
    id = s.key.id ∧ actual.observation = obs ∧ actual.auctionStart = auctionStart s.report s.clock obs ∧
    actual.displayStart = started s.report s.clock obs ∧ actual.elapsed = elapsed s.report s.clock obs ctx.now ∧
    actual.paid = paid s.report s.clock obs ∧
    (now - actual.auctionStart ≤ actual.elapsed) := by
  subst kept
  let moved := rekey s (BirthWrites.reinsertBatch s.batch retained commitment) price taken pruned other
  have kept : afterReplace moved commitment now expiry liquidation = moved := by
    simp [afterReplace, replaceClears, Nat.ne_of_gt live, Nat.not_lt.mpr stale]
  rw [kept] at atClaim uniquePost
  have through := (replace_history (other := other) (retained := retained) (price := price) history unique removed selected live now expiry liquidation).1
  change History start (afterReplace moved commitment now expiry liquidation) at through
  rw [kept] at through
  obtain ⟨_, id, clock, read⟩ := winning_receiver (caller := caller) through valid uniquePost atClaim slot winner first
  have report : (context state).report = s.report := atClaim.report
  have after := distressed
  rw [report] at after
  have unhealthy : s.key.price < s.report.price := by
    by_cases h : s.report.price ≤ s.key.price
    · simp [adverse, h] at wasOpen
    · omega
  have older : effective s.clock ≠ s.report.epoch := by
    intro eq
    simp [adverse, eq] at wasOpen
  rw [merge_clock_on_source_domain winner.prices, report] at clock
  change (runClaim (context state) bid caller).receiver.clock =
    mergeClock s.report s.clock (runClaim (context state) bid caller).receiver.threshold
      (context state).now (context state).validUntil at clock
  simp [mergeClock, older, Nat.not_le.mpr after] at clock
  rw [report] at read
  dsimp only
  rw [read]
  simp [readClock, clock, adverse, Nat.not_le.mpr unhealthy, Nat.not_le.mpr after, effective, id,
    show max s.clock.observed s.clock.mutation ≠ s.report.epoch from older,
    auctionStart, started, elapsed, paid, moved, rekey, Nat.sub_le_sub_right later]

end Inv10.ClaimClockWrites
