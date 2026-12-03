import WithdrawalCallbacks

namespace Inv59Current.BurnCallbacks
open Inv59.Payout
open WithdrawalCallbacks (Assignments Effect credits credit_sum)
open ObservedBurn (Legs Observation checked)

-- Only the addressed ledger's pendingBurnCash slot is observed. Other
-- accounts' independent state changes project to unchanged on this slot.
structure Windows where
  settlement : Effect
  assignment : Effect
  payout : Effect

def send (p : Payment) (observe : Observation) (effect : Effect) (state : Assignments × List Payment) :
    Option (Assignments × List Payment) := do
  let after ← WithdrawalCallbacks.applyEffect state.1 effect
  checked observe p
  pure (after, state.2 ++ [p])

def flush (obs : Legs) (c : Custody) (ledger : Nat) (s : State) (w : Windows) :
    Option (Nat × List Payment) := do
  let pending := s.localBurn ledger
  if pending = 0 then return (0, [])
  let mut q : Assignments × List Payment := (put s.localBurn ledger 0, [])
  if s.localService ledger ≠ 0 then
    if s.capital ledger = 0 then failure
    if s.settlementFees ≠ 0 then
      q ← send (settlementPayment c s) obs.settlement w.settlement q
    q ← send (assignedPayment c ledger s) obs.assignment w.assignment q
  q ← send ⟨ledger, burnAddress, pending⟩ obs.payout w.payout q
  return (q.1 ledger, q.2)

def active (ledger : Nat) (s : State) (w : Windows) : Effect :=
  if s.localService ledger = 0 then w.payout else
    .sequence (.sequence (if s.settlementFees = 0 then .unchanged else w.settlement)
      w.assignment) w.payout

-- Classify the committed result. All required token checks and all committed
-- credits must succeed. Zero or unused custody legs have no callback effects.
theorem classify (obs : Legs) (c : Custody) (ledger : Nat) (s : State) (w : Windows)
    (history : AssignmentHistory (s.capital ledger) (s.localService ledger))
    (pending : s.localBurn ledger ≠ 0) :
    flush obs c ledger s w =
      if ObservedBurn.allAccepted obs c ledger s then
        (WithdrawalCallbacks.applyEffect (put s.localBurn ledger 0) (active ledger s w)).map
          (fun q => (q ledger, ledgerFundingTrace c ledger s ++ [⟨ledger, burnAddress, s.localBurn ledger⟩]))
      else none := by
  have eq := assignment_equal history
  by_cases mirror : s.localService ledger = 0 <;> by_cases fees : s.settlementFees = 0 <;>
    cases hs : checked obs.settlement (settlementPayment c s) <;>
    cases ha : checked obs.assignment (assignedPayment c ledger s) <;>
    cases hp : checked obs.payout ⟨ledger, burnAddress, s.localBurn ledger⟩ <;>
    simp_all [flush, send, active, ObservedBurn.allAccepted, WithdrawalCallbacks.applyEffect,
      ledgerFundingTrace, settlementTrace, assignedPayment, settlementPayment,
      Option.bind_assoc, Option.map_eq_bind, Function.comp_def]

theorem paid_and_retained {obs : Legs} {c : Custody} {ledger : Nat} {s : State} {w : Windows}
    (history : AssignmentHistory (s.capital ledger) (s.localService ledger))
    (pending : s.localBurn ledger ≠ 0) (ok : flush obs c ledger s w = some (balance, trace)) :
    balance = credits ledger (active ledger s w) ∧
    trace = ledgerFundingTrace c ledger s ++ [⟨ledger, burnAddress, s.localBurn ledger⟩] := by
  rw [classify obs c ledger s w history pending] at ok
  split at ok
  · cases ran : WithdrawalCallbacks.applyEffect (put s.localBurn ledger 0) (active ledger s w) with
    | none => simp [ran] at ok
    | some q =>
      simp [ran] at ok
      obtain ⟨rfl, rfl⟩ := ok
      exact ⟨by simpa [put] using credit_sum _ ran ledger, rfl⟩
  · contradiction

-- Compare the failed call's committed queue with the actual later opening.
-- The intervening prefix ends before the next successful burn consumption.
theorem retry {c : Custody} {ledger : Nat} {initial later : Inv59EntryReads.Storage}
    {first resumed : Legs} {oldWindows newWindows : Windows}
    (entry : AssignmentHistory ((Inv59EntryReads.decode c initial).capital ledger)
      ((Inv59EntryReads.decode c initial).localService ledger))
    (next : AssignmentHistory ((Inv59EntryReads.decode c later).capital ledger)
      ((Inv59EntryReads.decode c later).localService ledger))
    (positive : (initial (.localBurn ledger)).val ≠ 0)
    (steps : QueuePayments.BeforeCollection (.localBurn ledger) initial later)
    (failed : ObservedBurn.allAccepted first c ledger (Inv59EntryReads.decode c initial) = false ∨
      WithdrawalCallbacks.applyEffect (put (Inv59EntryReads.decode c initial).localBurn ledger 0)
        (active ledger (Inv59EntryReads.decode c initial) oldWindows) = none)
    (accepted : ObservedBurn.allAccepted resumed c ledger (Inv59EntryReads.decode c later) = true)
    (callbacks : WithdrawalCallbacks.applyEffect (put (Inv59EntryReads.decode c later).localBurn ledger 0)
      (active ledger (Inv59EntryReads.decode c later) newWindows) = some q) :
    let s := Inv59EntryReads.decode c initial
    let t := Inv59EntryReads.decode c later
    (flush first c ledger s oldWindows).getD (s.localBurn ledger, []) = (s.localBurn ledger, []) ∧
    s.localBurn ledger ≤ t.localBurn ledger ∧
    flush resumed c ledger t newWindows = some
      (credits ledger (active ledger t newWindows),
       ledgerFundingTrace c ledger t ++ [⟨ledger, burnAddress, t.localBurn ledger⟩]) := by
  intro s t
  change s.localBurn ledger ≠ 0 at positive
  have lower : s.localBurn ledger ≤ t.localBurn ledger := QueuePayments.pending_amount steps
  have stillPending : t.localBurn ledger ≠ 0 := by omega
  rw [classify first c ledger s oldWindows entry positive,
      classify resumed c ledger t newWindows next stillPending, accepted, callbacks]
  refine ⟨?_, lower, ?_⟩
  · rcases failed with rejected | stopped
    · rw [rejected]; rfl
    · rw [stopped]; split <;> rfl
  · have amount := credit_sum _ callbacks ledger
    simpa [put] using amount

private def custody : Custody := ⟨1, 2⟩
private def burnState (assigned : Nat) : State :=
  let queue := put (fun _ => 0) 3 assigned
  ⟨queue, fun _ => 0, put (fun _ => 0) 3 6, queue, 9,
    fun _ => 0, fun _ => 0, fun _ => 0, fun _ => 0⟩

private def leg (expected : Payment) (fromBefore toBefore : Nat) : Observation := fun p =>
  if p = expected then
    some ⟨true, true, .decodedTrue, toBefore, toBefore + p.amount, fromBefore,
      fromBefore - p.amount⟩
  else none

private def legs : Legs :=
  ⟨leg ⟨1, 2, 9⟩ 9 0, leg ⟨2, 3, 8⟩ 9 0, leg ⟨3, burnAddress, 6⟩ 8 0⟩

theorem credit_windows :
    flush legs custody 3 (burnState 8) ⟨.credit 3 1, .credit 3 2, .credit 3 4⟩ =
      some (7, [⟨1, 2, 9⟩, ⟨2, 3, 8⟩, ⟨3, burnAddress, 6⟩]) ∧
    flush legs custody 3 (burnState 0) ⟨.nestedWithdrawal, .nestedWithdrawal, .credit 3 4⟩ =
      some (4, [⟨3, burnAddress, 6⟩]) := by decide

#print axioms classify
#print axioms paid_and_retained
#print axioms retry
#print axioms credit_windows
end Inv59Current.BurnCallbacks
