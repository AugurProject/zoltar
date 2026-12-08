import Inv20Source

namespace Inv20

open Classical


theorem eligible_iff (close fork exposure inventory : Nat) (q : Quote) :
    eligible close fork exposure inventory q ↔
      (fork = 0 ∨ close < fork) ∧
      0 < q.time ∧ q.time ≤ close ∧ close ≤ q.time + day ∧
      exposure ≤ q.cashLimit ∧ inventory ≤ q.repLimit := by
  simp only [eligible, funded, allowExpired, Bool.false_eq_true, false_implies, true_and]
  omega

theorem cooldown (parent fork : Nat) (h : earliest parent ≤ fork) :
    deadline parent < fork := by
  unfold earliest at h
  have positive : 0 < response := by decide
  omega

theorem native_fork_preserves_eligibility (parent fork exposure inventory : Nat) (q : Quote)
    (reachable : earliest parent ≤ fork) :
    eligible (deadline parent) fork exposure inventory q ↔
      eligible (deadline parent) 0 exposure inventory q := by
  have afterClose := cooldown parent fork reachable
  simp [eligible, afterClose]

theorem completion_at_or_after_close (close now fork : Nat) (started : Bool)
    (q : Quote) (r : Completion) (late : close ≤ now) :
    update close now fork started false q r = q := by
  have shut : ¬ now < close := by omega
  simp [update, reportingOpen, shut]

theorem same_time_keeps_tuple (close now fork : Nat) (started ready : Bool)
    (q : Quote) (r : Completion) (same : r.quote.time = q.time) :
    update close now fork started ready q r = q := by
  simp [update, same]

theorem acceptance_precedes_close (close now fork : Nat) (started : Bool)
    (q : Quote) (r : Completion) (changed : update close now fork started false q r ≠ q)
    (settled : r.quote.time ≤ r.settledAt) (completed : r.settledAt ≤ now) :
    observationTime r.reportedAt r.challenge ≤ r.settledAt ∧
      r.settledAt ≤ now ∧ now < close := by
  refine ⟨settled, completed, ?_⟩
  exact Nat.lt_of_not_ge (fun late =>
    changed (completion_at_or_after_close close now fork started q r late))

noncomputable def replay (close : Nat) (q : Quote) (events : List (Nat × Nat × Completion)) : Quote :=
  events.foldl (fun current (now, fork, r) => update close now fork true false current r) q

theorem selected (close : Nat) (events : List (Nat × Nat × Completion)) (q : Quote) :
    (replay close q events).time =
      events.foldl (fun t (now, fork, r) =>
        if reportingOpen close now fork true false ∧ r.accepted now then max t r.quote.time else t) q.time := by
  induction events generalizing q with
  | nil => rfl
  | cons event rest ih =>
    rcases event with ⟨now, fork, r⟩
    simp only [replay, List.foldl_cons]
    rw [← replay, ih]
    by_cases h : reportingOpen close now fork true false ∧ r.accepted now
    · by_cases newer : q.time < r.quote.time
      · simp [update, h, newer, Nat.max_eq_right (Nat.le_of_lt newer)]
      · simp [update, h, newer, Nat.max_eq_left (Nat.le_of_not_gt newer)]
    · simp [update, h]

theorem frozen_until_finalize (close : Nat) (events : List (Nat × Nat × Completion)) (q : Quote)
    (late : ∀ event ∈ events, close ≤ event.1) :
    replay close q events = q := by
  induction events generalizing q with
  | nil => rfl
  | cons event rest ih =>
    rcases event with ⟨now, fork, r⟩
    have first := late (now, fork, r) (by simp)
    simp only [replay, List.foldl_cons]
    rw [completion_at_or_after_close close now fork true q r first, ← replay]
    exact ih q (fun event member => late event (List.mem_cons_of_mem _ member))

theorem delayed_engine_request (parent fork exposure inventory lots : Nat)
    (q : Quote) (events : List (Nat × Nat × Completion))
    (reachable : earliest parent ≤ fork)
    (late : ∀ event ∈ events, deadline parent ≤ event.1) :
    engineRequest (deadline parent) fork exposure inventory lots (replay (deadline parent) q events) =
      engineRequest (deadline parent) 0 exposure inventory lots q := by
  rw [frozen_until_finalize _ _ _ late]
  unfold engineRequest
  rw [propext (native_fork_preserves_eligibility parent fork exposure inventory q reachable)]

theorem boundaries (close : Nat) (d : day < close) :
    let edge : Quote := ⟨close - day, 1, 2, 3, close⟩
    eligible close 0 2 3 edge ∧
    ¬ eligible close 0 2 3 {edge with time := close - day - 1} ∧
    eligible close 0 2 3 {edge with time := close} ∧
    ¬ eligible close 0 2 3 {edge with time := close + 1} ∧
    ¬ eligible close close 2 3 edge ∧
    ¬ eligible close 0 3 3 edge ∧
    ¬ eligible close 0 2 4 edge := by
  dsimp only
  simp only [eligible_iff]
  have positive : 0 < day := by decide
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
  · exact ⟨Or.inl True.intro, by omega, by omega, by omega, by decide, by decide⟩
  · rintro ⟨_, _, _, recent, _, _⟩
    omega
  · exact ⟨Or.inl True.intro, by omega, by omega, by omega, by decide, by decide⟩
  · rintro ⟨_, _, atClose, _, _, _⟩
    omega
  · rintro ⟨noFork | afterClose, _⟩ <;> omega
  · rintro ⟨_, _, _, _, cash, _⟩
    omega
  · rintro ⟨_, _, _, _, _, rep⟩
    omega

theorem expiry_does_not_change_eligibility (close fork exposure inventory expiry : Nat) (q : Quote) :
    eligible close fork exposure inventory {q with expiry := expiry} ↔
      eligible close fork exposure inventory q := by
  simp only [eligible_iff]

theorem closing_exposure (commitment chosen lots lot demand : Nat)
    (imported : commitment ≤ chosen) (noDemand : demand = 0) :
    oracleExposure commitment chosen lots lot demand = chosen + lots * lot := by
  have covered : commitment ≤ chosen + lots * lot := by omega
  simp [oracleExposure, noDemand, Nat.max_eq_right covered]

theorem delayed_native_close (parent fork inventory lots lot chosen atClose atFinalization : Nat)
    (q : Quote) (events : List (Nat × Nat × Completion))
    (reachable : earliest parent ≤ fork)
    (late : ∀ event ∈ events, deadline parent ≤ event.1)
    (importedAtClose : atClose ≤ chosen) (importedAtFinalization : atFinalization ≤ chosen) :
    engineRequest (deadline parent) fork (oracleExposure atFinalization chosen lots lot 0)
      inventory lots (replay (deadline parent) q events) =
    engineRequest (deadline parent) 0 (oracleExposure atClose chosen lots lot 0)
      inventory lots q := by
  rw [closing_exposure _ _ _ _ _ importedAtClose rfl,
    closing_exposure _ _ _ _ _ importedAtFinalization rfl]
  exact delayed_engine_request parent fork _ inventory lots q events reachable late


theorem selected_before_close (close : Nat) (events : List (Nat × Nat × Completion)) (q : Quote)
    (initial : q.time < close)
    (settled : ∀ event ∈ events, event.2.2.quote.time ≤ event.2.2.settledAt ∧ event.2.2.settledAt ≤ event.1) :
    (replay close q events).time < close := by
  induction events generalizing q with
  | nil => exact initial
  | cons event rest ih =>
    rcases event with ⟨now, fork, r⟩
    simp only [replay, List.foldl_cons]
    rw [← replay]
    apply ih
    · by_cases unchanged : update close now fork true false q r = q
      · simpa only [unchanged] using initial
      · obtain ⟨observed, processed⟩ := settled (now, fork, r) (by simp)
        have before := (acceptance_precedes_close close now fork true q r unchanged observed processed).2.2
        have timeBefore : r.quote.time < close := Nat.lt_of_le_of_lt (Nat.le_trans observed processed) before
        unfold update
        split <;> assumption
    · exact fun event member => settled event (List.mem_cons_of_mem _ member)


-- Lean 4.36 prints axiom names relative to the open `Classical` namespace (`choice`); print full names.
set_option pp.fullNames true
#print axioms eligible_iff
#print axioms cooldown
#print axioms acceptance_precedes_close
#print axioms same_time_keeps_tuple
#print axioms selected
#print axioms delayed_engine_request
#print axioms boundaries
#print axioms expiry_does_not_change_eligibility
#print axioms closing_exposure
#print axioms selected_before_close
#print axioms delayed_native_close

end Inv20
