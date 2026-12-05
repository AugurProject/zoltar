import Source

namespace Inv59.Collection

open Source

theorem timed_routes (capitalLedger : Nat → Nat) (universeId : Nat) (s t : Cash)
    (log : List Credit) (h : timed capitalLedger universeId s = some (t, log)) :
    Routed s t (capitalLedger universeId) s.escrow ∧
    log = receipt (capitalLedger universeId) .timed s.escrow := by
  unfold timed at h
  cases hc : collect true s with
  | none => simp [hc] at h
  | some result =>
    obtain ⟨collected, amount⟩ := result
    simp [hc, creditTimed] at h
    obtain ⟨drained, rfl, pending, assigned, mirrored, _⟩ := collect_success _ _ _ _ hc
    obtain ⟨te, tp, ta, tm, tl⟩ := credit_success _ _ _ _ _ _ h
    exact ⟨⟨te.trans drained, tp.trans pending, assigned ▸ ta, mirrored ▸ tm⟩, tl⟩

theorem finality_routes (capitalLedger : Nat → Nat) (universeId resolution : Nat)
    (s t : Cash) (log : List Credit)
    (h : finality capitalLedger universeId resolution s = some (t, log)) :
    resolution ≤ s.escrow ∧ Routed s t (capitalLedger universeId) s.escrow ∧
    log = receipt (capitalLedger universeId) .timed (s.escrow - resolution) ++
          receipt (capitalLedger universeId) .resolution resolution := by
  unfold finality at h
  cases hc : collect true s with
  | none => simp [hc] at h
  | some result =>
    obtain ⟨collected, amount⟩ := result
    simp [hc] at h
    obtain ⟨bound, h⟩ := h
    generalize hk : capitalLedger universeId = owner at *
    cases ht : credit owner .timed (amount - resolution) collected with
    | none => simp [creditTimed, ht] at h
    | some timedResult =>
      obtain ⟨afterTimed, timedLog⟩ := timedResult
      cases hr : credit owner .resolution resolution afterTimed with
      | none => simp [creditTimed, ht, hr] at h
      | some resolutionResult =>
        obtain ⟨afterResolution, resolutionLog⟩ := resolutionResult
        simp [creditTimed, ht, hr] at h
        obtain ⟨rfl, rfl⟩ := h
        obtain ⟨drained, rfl, pending, assigned, mirrored, _⟩ := collect_success _ _ _ _ hc
        obtain ⟨te, tp, ta, tm, tl⟩ := credit_success _ _ _ _ _ _ ht
        obtain ⟨re, rp, ra, rm, rl⟩ := credit_success _ _ _ _ _ _ hr
        have sum : s.escrow - resolution + resolution = s.escrow := by omega
        refine ⟨by omega, ⟨re.trans (te.trans drained), rp.trans (tp.trans pending), ?_, ?_⟩, ?_⟩
        · rw [ra, ta, assigned, addAt_addAt, sum]
        · rw [rm, tm, mirrored, addAt_addAt, sum]
        · rw [tl, rl]

theorem each_timed_caller (route : TimedCaller) (capitalLedger : Nat → Nat)
    (universeId : Nat) (s t : Cash) (log : List Credit)
    (h : runTimedCaller route capitalLedger universeId s = some (t, log)) :
    Routed s t (capitalLedger universeId) s.escrow ∧
    log = receipt (capitalLedger universeId) .timed s.escrow := by
  cases route <;> exact timed_routes _ _ _ _ _ h

-- The book adds the exact returned resolution charge to the pre-charge
-- escrow. The subtraction at Services recovers that pre-charge amount.
theorem scheduleFinality_split (capitalLedger : Nat → Nat) (universeId resolution : Nat)
    (s t : Cash) (log : List Credit)
    (h : scheduleFinality capitalLedger universeId resolution
      {s with escrow := s.escrow + resolution} = some (t, log)) :
    Routed s t (capitalLedger universeId) (s.escrow + resolution) ∧
    log = receipt (capitalLedger universeId) .timed s.escrow ++
          receipt (capitalLedger universeId) .resolution resolution := by
  obtain ⟨_, routed, split⟩ := finality_routes _ _ _ _ _ _ h
  exact ⟨⟨routed.drained, routed.custody, routed.assigned, routed.mirrored⟩, by simpa using split⟩

theorem seal_collects_zero (s t : Cash) (h : sealUniverse s = some t) :
    s.escrow = 0 ∧ t = s := by
  by_cases hz : s.escrow = 0
  · simp [sealUniverse, collect, hz] at h
    exact ⟨hz, h.symm⟩
  · simp [sealUniverse, collect, hz] at h

theorem owner_and_neighbors (s t : Cash) (owner amount : Nat) (h : Routed s t owner amount) :
    t.assigned owner = s.assigned owner + amount ∧
    t.mirrored owner = s.mirrored owner + amount ∧
    ∀ neighbor, neighbor ≠ owner →
      t.assigned neighbor = s.assigned neighbor ∧ t.mirrored neighbor = s.mirrored neighbor := by
  refine ⟨by simp [h.assigned, addAt], by simp [h.mirrored, addAt], ?_⟩
  intro neighbor different
  simp [h.assigned, h.mirrored, addAt, different]

-- The optional stop and the ensuing checkpoint collect independent book
-- observations, but each credit accumulates in the same canonical slot.
theorem stop_then_checkpoint (capitalLedger : Nat → Nat) (universeId : Nat)
    (s stopped t : Cash) (nextEscrow : Nat) (stopLog checkpointLog : List Credit)
    (stop : setFeesEnabled capitalLedger universeId s = some (stopped, stopLog))
    (checkpoint : checkpointUniverse capitalLedger universeId {stopped with escrow := nextEscrow}
      = some (t, checkpointLog)) :
    Routed s t (capitalLedger universeId) (s.escrow + nextEscrow) ∧
    stopLog ++ checkpointLog =
      receipt (capitalLedger universeId) .timed s.escrow ++
      receipt (capitalLedger universeId) .timed nextEscrow := by
  obtain ⟨h₁, log₁⟩ := timed_routes _ _ _ _ _ stop
  obtain ⟨h₂, log₂⟩ := timed_routes _ _ _ _ _ checkpoint
  refine ⟨⟨h₂.drained, ?_, ?_, ?_⟩, by rw [log₁, log₂]⟩
  · simpa [h₁.custody, Nat.add_assoc] using h₂.custody
  · simpa [h₁.assigned, addAt_addAt] using h₂.assigned
  · simpa [h₁.mirrored, addAt_addAt] using h₂.mirrored

#print axioms collect_success
#print axioms timed_routes
#print axioms finality_routes
#print axioms each_timed_caller
#print axioms scheduleFinality_split
#print axioms seal_collects_zero
#print axioms owner_and_neighbors
#print axioms stop_then_checkpoint

end Inv59.Collection
