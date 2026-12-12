import Std

namespace Inv29

inductive Outcome where
  | pending | accepted | rejected
  deriving DecidableEq

inductive Reason where
  | accepted | closed | saturated | uneconomic | repBudget | old | stale | zeroLiquidation
  deriving DecidableEq

structure Config where
  challenge : Nat
  slack : Nat

structure State where
  reportedAt : Nat
  settledAt : Nat
  outcome : Outcome
  canonicalAt : Nat
  batchRuns : Nat

structure Context where
  now : Nat
  reportingOpen : Bool
  counterSaturated : Bool
  economic : Bool
  repBudget : Bool
  liquidationPositive : Bool
  canonicalPricePositive : Bool
  hasBatch : Bool
  aboveFeeCeiling : Bool
  processing : Bool

def observation (cfg : Config) (s : State) : Nat := s.reportedAt + cfg.challenge

def window (cfg : Config) : Nat := cfg.challenge + cfg.slack

def fresh (cfg : Config) (timestamp now : Nat) : Bool :=
  decide (timestamp ≠ 0 ∧ now < timestamp + window cfg)

def canonicalExpiry (cfg : Config) (s : State) : Nat :=
  if s.canonicalAt = 0 then 0 else s.canonicalAt + window cfg

def validate (cfg : Config) (s : State) (ctx : Context) : Reason :=
  if !ctx.reportingOpen then .closed
  else if ctx.counterSaturated then .saturated
  else if !ctx.economic then .uneconomic
  else if !ctx.repBudget then .repBudget
  else if observation cfg s < s.canonicalAt then .old
  else if !fresh cfg (observation cfg s) ctx.now then .stale
  else if !ctx.liquidationPositive then .zeroLiquidation
  else .accepted

def fallbackReason : Reason → Bool
  | .uneconomic | .repBudget | .old => true
  | _ => false

def batchAuthority (cfg : Config) (s : State) (ctx : Context) (reason : Reason) : Bool :=
  decide (reason = .accepted) ||
    (ctx.hasBatch && ctx.canonicalPricePositive &&
      fresh cfg s.canonicalAt ctx.now && fallbackReason reason)

-- Committed projection. Deferral and a rolled-back local call leave the state intact.
-- The outcome write precedes both the checkpoint and any operation attempt.
def complete (cfg : Config) (s : State) (ctx : Context) : State :=
  if s.outcome ≠ .pending ∨ ctx.processing = true ∨ s.settledAt = 0 then s
  else
    let reason := validate cfg s ctx
    let authority := batchAuthority cfg s ctx reason
    if authority && ctx.aboveFeeCeiling then s
    else
      { s with
        outcome := if reason = .accepted then .accepted else .rejected
        canonicalAt :=
          if reason = .accepted ∧ s.canonicalAt < observation cfg s
          then observation cfg s else s.canonicalAt
        batchRuns := if authority && ctx.hasBatch then s.batchRuns + 1 else s.batchRuns }

-- Callback and recovery share complete. Unknown/unauthenticated entries are
-- represented by unchanged. This state starts immediately after a real request.
inductive Action where
  | dispute (now : Nat)
  | settle (now : Nat)
  | callback (ctx : Context)
  | recovery (ctx : Context)
  | otherReport (canonicalAt : Nat)
  | unchanged

def step (cfg : Config) (s : State) : Action → State
  | .dispute now =>
      if s.settledAt = 0 then {s with reportedAt := now} else s
  | .settle now =>
      if s.settledAt = 0 ∧ s.reportedAt ≠ 0 ∧ observation cfg s ≤ now
      then {s with settledAt := now} else s
  | .callback ctx | .recovery ctx => complete cfg s ctx
  | .otherReport timestamp => {s with canonicalAt := timestamp}
  | .unchanged => s

def run (cfg : Config) (s : State) : List Action → State
  | [] => s
  | action :: rest => run cfg (step cfg s action) rest

def requested (reportedAt canonicalAt : Nat) : State :=
  ⟨reportedAt, 0, .pending, canonicalAt, 0⟩

theorem accepted_validation_is_fresh (h : validate cfg s ctx = .accepted) :
    fresh cfg (observation cfg s) ctx.now = true := by
  unfold validate at h
  split at h <;> try contradiction
  split at h <;> try contradiction
  split at h <;> try contradiction
  split at h <;> try contradiction
  split at h <;> try contradiction
  split at h <;> simp_all

theorem recovery_clock (pending : s.outcome = .pending)
    (accepted : (step cfg s (.recovery ctx)).outcome = .accepted) :
    fresh cfg (observation cfg s) ctx.now = true ∧
      ((step cfg s (.recovery ctx)).canonicalAt = s.canonicalAt ∨
        ((step cfg s (.recovery ctx)).canonicalAt = observation cfg s ∧
          canonicalExpiry cfg (step cfg s (.recovery ctx)) =
            s.reportedAt + cfg.challenge + window cfg)) := by
  by_cases blocked : s.outcome ≠ .pending ∨ ctx.processing = true ∨ s.settledAt = 0
  · rw [step, complete, ite_eq_left blocked, pending] at accepted
    contradiction
  by_cases deferred : (batchAuthority cfg s ctx (validate cfg s ctx) && ctx.aboveFeeCeiling) = true
  · rw [step, complete, ite_eq_right blocked, ite_eq_left deferred, pending] at accepted
    contradiction
  simp only [step, complete, ite_eq_right blocked, ite_eq_right deferred] at accepted ⊢
  split at accepted
  · rename_i valid
    have h := accepted_validation_is_fresh valid
    refine ⟨h, ?_⟩
    split
    · have nonzero : observation cfg s ≠ 0 := (of_decide_eq_true h).1
      exact Or.inr ⟨rfl, ite_eq_right nonzero⟩
    · exact Or.inl rfl
  · contradiction

theorem recovery_at_or_after_expiry (pending : s.outcome = .pending)
    (expired : s.reportedAt + cfg.challenge + (cfg.challenge + cfg.slack) ≤ ctx.now) :
    (step cfg s (.recovery ctx)).outcome ≠ .accepted := by
  intro accepted
  have within := (of_decide_eq_true (recovery_clock pending accepted).1).2
  exact (Nat.not_lt_of_ge expired) within

theorem delay_cannot_restore_freshness (later : first ≤ second)
    (expired : fresh cfg (observation cfg s) first = false) :
    fresh cfg (observation cfg s) second = false := by
  simp only [fresh, decide_eq_false_iff_not] at expired ⊢
  intro valid
  exact expired ⟨valid.1, Nat.lt_of_le_of_lt later valid.2⟩

private theorem completion_frame (cfg : Config) (s : State) (ctx : Context) :
    (complete cfg s ctx).reportedAt = s.reportedAt ∧
    (complete cfg s ctx).settledAt = s.settledAt := by
  simp only [complete]
  split
  · exact ⟨rfl, rfl⟩
  · split <;> exact ⟨rfl, rfl⟩

theorem settled_clock_frozen (settled : s.settledAt ≠ 0) :
    (run cfg s actions).reportedAt = s.reportedAt ∧
    (run cfg s actions).settledAt = s.settledAt := by
  induction actions generalizing s with
  | nil => exact ⟨rfl, rfl⟩
  | cons action rest ih =>
    have frame : (step cfg s action).reportedAt = s.reportedAt ∧
        (step cfg s action).settledAt = s.settledAt := by
      cases action <;> simp [step, settled, completion_frame]
    have tail := ih (s := step cfg s action) (by rwa [frame.2])
    exact ⟨tail.1.trans frame.1, tail.2.trans frame.2⟩

theorem expired_after_settlement_cannot_be_accepted
    (settled : s.settledAt ≠ 0) (later : first ≤ ctx.now)
    (expired : fresh cfg (observation cfg s) first = false)
    (pending : (run cfg s actions).outcome = .pending) :
    (step cfg (run cfg s actions) (.recovery ctx)).outcome ≠ .accepted := by
  intro accepted
  have clock := (settled_clock_frozen (cfg := cfg) (actions := actions) settled).1
  have valid := (recovery_clock pending accepted).1
  simp only [observation, clock] at valid
  change fresh cfg (observation cfg s) ctx.now = true at valid
  rw [delay_cannot_restore_freshness later expired] at valid
  contradiction

theorem active_processing_blocks_completion (active : ctx.processing = true) :
    step cfg s (.callback ctx) = s ∧ step cfg s (.recovery ctx) = s := by
  simp [step, complete, active]

theorem settled_pending (pending : s.outcome = .pending) (unsettled : s.settledAt = 0)
    (reported : s.reportedAt ≠ 0) (eligible : observation cfg s ≤ now) :
    (step cfg s (.settle now)).settledAt = now ∧
    (step cfg s (.settle now)).outcome = .pending ∧
    (step cfg s (.settle now)).batchRuns = s.batchRuns := by
  simp [step, pending, unsettled, reported, eligible]

theorem deferred_callback (authority : batchAuthority cfg s ctx (validate cfg s ctx) = true)
    (fee : ctx.aboveFeeCeiling = true) :
    step cfg s (.callback ctx) = s := by
  simp [step, complete, authority, fee]

theorem unsettled_recovery (unsettled : s.settledAt = 0) :
    step cfg s (.recovery ctx) = s := by
  simp [step, complete, unsettled]

theorem stale_recovery_retires
    (entry : ¬ (s.outcome ≠ .pending ∨ ctx.processing = true ∨ s.settledAt = 0))
    (stale : validate cfg s ctx = .stale) :
    (step cfg s (.recovery ctx)).outcome = .rejected ∧
    (step cfg s (.recovery ctx)).batchRuns = s.batchRuns ∧
    canonicalExpiry cfg (step cfg s (.recovery ctx)) = canonicalExpiry cfg s := by
  simp [step, complete, entry, stale, batchAuthority, fallbackReason, canonicalExpiry]

theorem terminal_is_absorbing (terminal : s.outcome ≠ .pending) :
    (run cfg s actions).outcome = s.outcome ∧
    (run cfg s actions).batchRuns = s.batchRuns := by
  induction actions generalizing s with
  | nil => exact ⟨rfl, rfl⟩
  | cons action rest ih =>
    have frame : (step cfg s action).outcome = s.outcome ∧
        (step cfg s action).batchRuns = s.batchRuns := by
      cases action <;> simp [step, complete, terminal] <;> split <;> simp
    have tail := ih (s := step cfg s action) (by rwa [frame.1])
    exact ⟨tail.1.trans frame.1, tail.2.trans frame.2⟩

private def Safe (s : State) : Prop :=
  s.batchRuns ≤ 1 ∧ (s.outcome = .pending → s.batchRuns = 0)

private theorem complete_safe (safe : Safe s) : Safe (complete cfg s ctx) := by
  simp only [complete]
  split
  · exact safe
  rename_i entry
  have pending : s.outcome = .pending := by
    exact Decidable.byContradiction (fun h => entry (Or.inl h))
  have zero := safe.2 pending
  split
  · exact safe
  simp only [Safe, zero, Nat.zero_add]
  split <;> split <;> decide

theorem single_local_batch (cfg : Config) (reportedAt canonicalAt : Nat) (actions : List Action) :
    (run cfg (requested reportedAt canonicalAt) actions).batchRuns ≤ 1 := by
  have preserves (s : State) (safe : Safe s) : Safe (run cfg s actions) := by
    induction actions generalizing s with
    | nil => exact safe
    | cons action rest ih =>
      apply ih
      cases action <;> simp only [step]
      · split <;> exact safe
      · split <;> exact safe
      · exact complete_safe safe
      · exact complete_safe safe
      · exact safe
      · exact safe
  exact (preserves _ (by simp [Safe, requested])).1

#print axioms Inv29.recovery_clock
#print axioms Inv29.recovery_at_or_after_expiry
#print axioms Inv29.delay_cannot_restore_freshness
#print axioms Inv29.settled_clock_frozen
#print axioms Inv29.expired_after_settlement_cannot_be_accepted
#print axioms Inv29.active_processing_blocks_completion
#print axioms Inv29.settled_pending
#print axioms Inv29.deferred_callback
#print axioms Inv29.unsettled_recovery
#print axioms Inv29.stale_recovery_retires
#print axioms Inv29.terminal_is_absorbing
#print axioms Inv29.single_local_batch

end Inv29
