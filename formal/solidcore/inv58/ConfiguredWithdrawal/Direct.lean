import Accounting

namespace Inv58.ConfiguredWithdrawal
open Withdrawal

/-- A direct call to REPv2 debits msg.sender, then loads and credits the
destination, then calls the logger. An enclosing transfer failure restores the
token storage. The escrow adapters skip calls with amount zero. -/
def dispatch (s : Accounts) (token sender recipient amount : Nat) (logged : Bool) : Frame :=
  if amount = 0 then .ok s else
  if sender = 0 ∨ recipient = 0 ∨ s.balances token sender < amount then .error s else
  let debited := updateSlot s.balances token sender (s.balances token sender - amount)
  if debited token recipient + amount > maxWord ∨ !logged then .error s else
    .ok { s with balances := updateSlot debited token recipient (debited token recipient + amount) }

theorem dispatch_send (s : Accounts) (token sender recipient amount : Nat) (logged : Bool)
    (source : sender ≠ 0) (target : recipient ≠ 0) (word : s.balances token sender ≤ maxWord) :
    dispatch s token sender recipient amount logged = send s token sender recipient amount logged := by
  by_cases zero : amount = 0
  · simp [dispatch, send, zero]
  by_cases funds : amount ≤ s.balances token sender
  · by_cases alias : recipient = sender
    · subst recipient
      have fits := Nat.sub_add_cancel funds
      cases logged <;> simp [dispatch, send, source, zero, Nat.not_lt_of_ge funds, updateSlot,
        fits, Nat.not_lt_of_ge word, move]
    · cases logged <;> simp [dispatch, send, source, target, zero, Nat.not_lt_of_ge funds, funds,
        updateSlot, alias, Ne.symm alias, move] <;> split <;> split <;> simp_all <;> omega
  · simp [dispatch, send, zero, funds, Nat.lt_of_not_ge funds]

def leg (e : Escrow) (oracle : Address) (s : Accounts) (recipient : Address) (r : Response) : Frame :=
  if recipient = 0 then .error s else
  match dispatch (debit e s e.rep) e.rep oracle recipient
    (released e (view e s) e.rep) r.oracleSend with
  | .error pending => .error pending
  | .ok middle => if r.balanceRead then
      dispatch middle e.rep e.account recipient (middle.balances e.rep e.account) r.escrowSend
    else .error middle

theorem leg_projection (e : Escrow) (oracle : Address) (s : Accounts)
    (recipient : Address) (r : Response) (sender : oracle ≠ 0) (escrow : e.account ≠ 0)
    (outside : recipient ≠ e.account) (distinct : oracle ≠ e.account)
    (oracleWord : s.balances e.rep oracle ≤ maxWord)
    (escrowWord : s.balances e.rep e.account ≤ maxWord) :
    leg e oracle s recipient r = runLeg e oracle s e.rep recipient r := by
  by_cases zero : recipient = 0
  · simp [leg, runLeg, zero]
  unfold leg runLeg
  simp only [ite_eq_right zero, dispatch_send (debit e s e.rep) e.rep oracle recipient _ _ sender zero oracleWord]
  cases sent : send (debit e s e.rep) e.rep oracle recipient (released e (view e s) e.rep)
      r.oracleSend with
  | error => rfl
  | ok middle =>
    by_cases read : r.balanceRead = true
    · simp only [read, ite_true]
      apply dispatch_send _ _ _ _ _ _ escrow zero
      rw [send_success sent]
      simpa [move, updateSlot, debit, Ne.symm outside, Ne.symm distinct] using escrowWord
    · simp [read]

def withdraw (e : Escrow) (oracle : Address) (s : Accounts) (caller token recipient : Address)
    (r : Response) : Frame :=
  if authorized e caller token recipient then
    if token = e.rep then leg e oracle s recipient r else runLeg e oracle s token recipient r
  else .error s

/-- At the public single-token return, success certifies both actual sends and
preserves the unselected claim and balances. -/
theorem single {e : Escrow} {oracle caller recipient : Address} {s out : Accounts} {r : Response}
    (sender : oracle ≠ 0) (escrow : e.account ≠ 0) (distinct : oracle ≠ e.account)
    (oracleWord : s.balances e.rep oracle ≤ maxWord)
    (escrowWord : s.balances e.rep e.account ≤ maxWord)
    (slot : s.holder e.account e.rep ≤ maxWord)
    (call : withdraw e oracle s caller e.rep recipient r = .ok out) :
    authorized e caller e.rep recipient ∧ Accounting e oracle s out e.rep recipient := by
  simp only [withdraw] at call
  split at call
  · rename_i auth
    rw [leg_projection _ _ _ _ _ sender escrow auth.2.1 distinct oracleWord escrowWord] at call
    exact ⟨auth, leg_accounting call distinct auth.2.1 slot⟩
  · contradiction

def batch (e : Escrow) (oracle : Address) (s : Accounts) (cr rr : Response) : Frame := do
  let middle ← runLeg e oracle s e.collateral e.sponsor cr
  leg e oracle middle e.sponsor rr

theorem batch_projection (e : Escrow) (oracle : Address) (s : Accounts) (cr rr : Response)
    (source : oracle ≠ 0) (escrow : e.account ≠ 0) (distinct : oracle ≠ e.account)
    (outside : e.sponsor ≠ e.account) (assets : e.rep ≠ e.collateral)
    (cw : s.holder e.account e.collateral ≤ maxWord)
    (oracleWord : s.balances e.rep oracle ≤ maxWord) (escrowWord : s.balances e.rep e.account ≤ maxWord) :
    batch e oracle s cr rr = runBoth e oracle s cr rr := by
  unfold batch runBoth
  cases h : runLeg e oracle s e.collateral e.sponsor cr with
  | error => rfl
  | ok middle =>
    have frame := (leg_accounting h distinct outside cw).2.2.2.2
    exact leg_projection _ _ _ _ _ source escrow outside distinct
      (by rwa [frame _ oracle (.inl assets)])
      (by rwa [frame _ e.account (.inl assets)])

theorem retry {e : Escrow} {oracle chosen : Address} {s out pending : Accounts}
    {cr rr next : Response} (source : oracle ≠ 0) (escrow : e.account ≠ 0)
    (distinct : oracle ≠ e.account) (outside : e.sponsor ≠ e.account)
    (slot : s.holder e.account chosen ≤ maxWord)
    (ow : s.balances e.rep oracle ≤ maxWord) (ew : s.balances e.rep e.account ≤ maxWord)
    (failed : batch e oracle s cr rr = .error pending)
    (supported : chosen = e.collateral ∨ chosen = e.rep)
    (ready : (if chosen = e.rep then leg e oracle s e.sponsor next
              else runLeg e oracle s chosen e.sponsor next) = .ok out) :
    atomic s (batch e oracle s cr rr) = s ∧
    (∀ caller, withdraw e oracle (atomic s (batch e oracle s cr rr)) caller chosen e.sponsor next = .ok out) ∧
    Accounting e oracle s out chosen e.sponsor := by
  have proceeds : runLeg e oracle s chosen e.sponsor next = .ok out := by
    split at ready
    · rename_i rep
      subst chosen
      rwa [leg_projection _ _ _ _ _ source escrow outside distinct ow ew] at ready
    · exact ready
  refine ⟨by rw [failed]; rfl, ?_, leg_accounting proceeds distinct outside slot⟩
  intro caller
  have auth : authorized e caller chosen e.sponsor := ⟨.inr rfl, outside, supported⟩
  simpa only [failed, atomic, withdraw, ite_eq_left auth] using ready

private def escrow : Escrow := ⟨1, 2, 3, 4⟩
private def opening : Accounts :=
  ⟨fun owner token => if owner = 1 then (if token = 3 then 6 else 11) else 0,
    fun token owner => if owner = 1 then (if token = 3 then 2 else 4)
      else if owner = 9 then 100 else 0⟩
private def ready : Response := ⟨true, true, true⟩

/-- Two funded tokens, a rejected REP logger return, and independent caller
7 subsequently delivering collateral to sponsor 2. -/
example :
    (batch escrow 9 opening ready ⟨false, true, true⟩).isOk = false ∧
    (atomic opening (batch escrow 9 opening ready ⟨false, true, true⟩)).holder 1 4 = 11 ∧
    (atomic opening (withdraw escrow 9 opening 7 3 2 ready)).balances 3 2 = 7 ∧
    (atomic opening (withdraw escrow 9 opening 7 3 2 ready)).holder 1 4 = 11 ∧
    (atomic opening (leg escrow 9 opening 2 ready)).balances 4 2 = 14 := by decide

end Inv58.ConfiguredWithdrawal

#print axioms Inv58.ConfiguredWithdrawal.dispatch_send
#print axioms Inv58.ConfiguredWithdrawal.leg_projection
#print axioms Inv58.ConfiguredWithdrawal.single
#print axioms Inv58.ConfiguredWithdrawal.batch_projection
#print axioms Inv58.ConfiguredWithdrawal.retry
