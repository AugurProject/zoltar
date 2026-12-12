import Inv20CurrentSource

/-! INV-20 on main `4e35331bcc`. The repair auction's close is the parent's recapitalization
deadline, bound into the clone at creation. `finalize` evaluates eligibility at that close with
an expired quote allowed, and reads no fork time. Preparation reports for a started, unready
branch stop exactly at the close, whatever the child's native fork time. -/

namespace Inv20Current

/-- The canonical feed observation: time, raw price, funded limits and ordinary expiry. -/
structure Quote where
  time : Nat
  price : Nat
  cashLimit : Nat
  repLimit : Nat
  expiry : Nat

/-- A completed report: its candidate tuple, and whether every other validation guard of
    `_validateSettledReport` and the canonical write in `_completeReport` succeed. -/
structure Completion where
  quote : Quote
  passes : Bool

/-- `SecurityPoolForkCoordinator.isPriceReportingOpen`. -/
def reportingOpen (close now childFork : Nat) (started ready : Bool) : Prop :=
  if started = true ∧ ready = false then now < close else ready = true ∧ childFork = 0

instance (close now childFork : Nat) (started ready : Bool) :
    Decidable (reportingOpen close now childFork started ready) := by
  unfold reportingOpen; infer_instance

/-- `_completeReport`: only a strictly newer accepted observation replaces the tuple. -/
def update (close now childFork : Nat) (started ready : Bool) (q : Quote) (r : Completion) : Quote :=
  if reportingOpen close now childFork started ready ∧ r.passes = true ∧ q.time < r.quote.time
  then r.quote else q

/-- `_fundedQuote(feed, atTime, requireFresh)`. -/
def funded (atTime exposure inventory : Nat) (requireFresh : Bool) (q : Quote) : Prop :=
  0 < q.time ∧ q.time ≤ atTime ∧ (requireFresh = true → atTime < q.expiry) ∧
    exposure ≤ q.cashLimit ∧ inventory ≤ q.repLimit

/-- `finalize`'s closing eligibility at the close instant. No fork time is an input. -/
def eligible (close exposure inventory : Nat) (q : Quote) : Prop :=
  funded close exposure inventory allowExpired q ∧ close - q.time ≤ day

instance (close exposure inventory : Nat) (q : Quote) :
    Decidable (eligible close exposure inventory q) := by
  unfold eligible funded allowExpired; infer_instance

/-- The engine request `_clear(eligible ? targetLots : 0, floor)`, with the price that sets the floor. -/
def engineRequest (close exposure inventory lots : Nat) (q : Quote) : Nat × Nat :=
  if eligible close exposure inventory q then (lots, q.price) else (0, 0)

/-- `SecurityPool.oracleExposure` with the branch repair commitment of `repairAuctionExposure`. -/
def oracleExposure (commitment chosen lots lot demand : Nat) : Nat :=
  max (max commitment (chosen + lots * lot)) demand

/-- `getForkChoiceDeadline` for a ready clock. -/
def choiceDeadline (forkTime activation : Nat) : Nat := max forkTime activation + choiceTime

theorem eligible_iff (close exposure inventory : Nat) (q : Quote) :
    eligible close exposure inventory q ↔
      0 < q.time ∧ q.time ≤ close ∧ close ≤ q.time + day ∧
      exposure ≤ q.cashLimit ∧ inventory ≤ q.repLimit := by
  simp only [eligible, funded, allowExpired, Bool.false_eq_true, false_implies, true_and]
  omega

/-- Preparation reports of a started, unready branch run until the close and stop there,
    for every native fork time of the child. -/
theorem preparation_reports_until_close (close now childFork : Nat) :
    reportingOpen close now childFork true false ↔ now < close := by
  simp [reportingOpen]

theorem completion_at_or_after_close (close now childFork : Nat) (q : Quote) (r : Completion)
    (late : close ≤ now) : update close now childFork true false q r = q := by
  have shut : ¬ now < close := by omega
  simp [update, reportingOpen, shut]

/-- Completions during preparation: `(now, childFork, completion)` in transaction order. -/
def replay (close : Nat) (q : Quote) (events : List (Nat × Nat × Completion)) : Quote :=
  events.foldl (fun current (now, childFork, r) => update close now childFork true false current r) q

theorem selected (close : Nat) (events : List (Nat × Nat × Completion)) (q : Quote) :
    (replay close q events).time =
      events.foldl (fun t (now, _, r) =>
        if now < close ∧ r.passes = true then max t r.quote.time else t) q.time := by
  induction events generalizing q with
  | nil => rfl
  | cons event rest ih =>
    rcases event with ⟨now, childFork, r⟩
    simp only [replay, List.foldl_cons]
    rw [← replay, ih]
    by_cases h : now < close ∧ r.passes = true
    · by_cases newer : q.time < r.quote.time
      · simp [update, reportingOpen, h, newer, Nat.max_eq_right (Nat.le_of_lt newer)]
      · simp [update, reportingOpen, h, newer, Nat.max_eq_left (Nat.le_of_not_gt newer)]
    · have closed : ¬ (now < close ∧ r.passes = true ∧ q.time < r.quote.time) := fun ⟨a, b, _⟩ => h ⟨a, b⟩
      simp only [update, reportingOpen]
      simp [closed, h]

theorem frozen_until_finalize (close : Nat) (events : List (Nat × Nat × Completion)) (q : Quote)
    (late : ∀ event ∈ events, close ≤ event.1) :
    replay close q events = q := by
  induction events generalizing q with
  | nil => rfl
  | cons event rest ih =>
    rcases event with ⟨now, childFork, r⟩
    have first := late (now, childFork, r) (by simp)
    simp only [replay, List.foldl_cons]
    rw [completion_at_or_after_close close now childFork q r first, ← replay]
    exact ih q (fun event member => late event (List.mem_cons_of_mem _ member))

/-- A native child fork at any time, before or after the close, and any delay of
    finalization leave the closing request unchanged: completions after the close change
    nothing, and the request takes no fork time. -/
theorem fork_does_not_cancel (close exposure inventory lots : Nat) (q : Quote)
    (events : List (Nat × Nat × Completion)) (late : ∀ event ∈ events, close ≤ event.1) :
    engineRequest close exposure inventory lots (replay close q events) =
      engineRequest close exposure inventory lots q := by
  rw [frozen_until_finalize close events q late]

theorem closing_exposure (commitment chosen lots lot demand : Nat)
    (imported : commitment ≤ chosen) (noDemand : demand = 0) :
    oracleExposure commitment chosen lots lot demand = chosen + lots * lot := by
  have covered : commitment ≤ chosen + lots * lot := by omega
  simp [oracleExposure, noDemand, Nat.max_eq_right covered]

/-- The first eligible close and a delayed close (after a native child fork) send the engine
    the same request, with the exposure read at either time fixed by the chosen commitment. -/
theorem delayed_native_close (close inventory lots lot chosen atClose atFinalization : Nat)
    (q : Quote) (events : List (Nat × Nat × Completion))
    (late : ∀ event ∈ events, close ≤ event.1)
    (importedAtClose : atClose ≤ chosen) (importedAtFinalization : atFinalization ≤ chosen) :
    engineRequest close (oracleExposure atFinalization chosen lots lot 0) inventory lots
      (replay close q events) =
    engineRequest close (oracleExposure atClose chosen lots lot 0) inventory lots q := by
  rw [closing_exposure _ _ _ _ _ importedAtClose rfl,
    closing_exposure _ _ _ _ _ importedAtFinalization rfl]
  exact fork_does_not_cancel close _ inventory lots q events late

theorem boundaries (close : Nat) (d : day < close) :
    let edge : Quote := ⟨close - day, 1, 2, 3, close⟩
    eligible close 2 3 edge ∧
    ¬ eligible close 2 3 {edge with time := close - day - 1} ∧
    eligible close 2 3 {edge with time := close} ∧
    ¬ eligible close 2 3 {edge with time := close + 1} ∧
    ¬ eligible close 3 3 edge ∧
    ¬ eligible close 2 4 edge := by
  dsimp only
  simp only [eligible_iff]
  have positive : 0 < day := by decide
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_⟩
  · exact ⟨by omega, by omega, by omega, by decide, by decide⟩
  · rintro ⟨_, _, recent, _, _⟩
    omega
  · exact ⟨by omega, by omega, by omega, by decide, by decide⟩
  · rintro ⟨_, atClose, _, _, _⟩
    omega
  · rintro ⟨_, _, _, cash, _⟩
    omega
  · rintro ⟨_, _, _, _, rep⟩
    omega

/-- The ordinary expiry never enters closing eligibility: a final-day observation qualifies
    even if its validity window ended before the close or before finalization. -/
theorem expiry_does_not_change_eligibility (close exposure inventory expiry : Nat) (q : Quote) :
    eligible close exposure inventory {q with expiry := expiry} ↔
      eligible close exposure inventory q := by
  simp only [eligible_iff]

/-- A child forked natively before its activation still gets the whole choice window from
    activation; a later fork gets it from the fork. -/
theorem choice_window_from_activation (forkTime activation : Nat) :
    activation + choiceTime ≤ choiceDeadline forkTime activation ∧
    (forkTime ≤ activation → choiceDeadline forkTime activation = activation + choiceTime) := by
  unfold choiceDeadline
  constructor
  · have := Nat.le_max_right forkTime activation
    omega
  · intro early
    rw [Nat.max_eq_right early]

end Inv20Current

#print axioms Inv20Current.eligible_iff
#print axioms Inv20Current.preparation_reports_until_close
#print axioms Inv20Current.completion_at_or_after_close
#print axioms Inv20Current.selected
#print axioms Inv20Current.frozen_until_finalize
#print axioms Inv20Current.fork_does_not_cancel
#print axioms Inv20Current.delayed_native_close
#print axioms Inv20Current.boundaries
#print axioms Inv20Current.expiry_does_not_change_eligibility
#print axioms Inv20Current.choice_window_from_activation
