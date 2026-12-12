import Custody

namespace Inv58.SupportedDelivery
open Withdrawal

/-- Only the selected asset is called by this public selector. Call results
    are observed after the oracle's and escrow's respective safe wrappers. -/
structure Adapter where
  transfer : Accounts → Address → Address → Nat → Frame
  balanceOf : Accounts → Address → Option Nat

structure Ordinary (a : Adapter) (token recipient : Address) : Prop where
  truthful : ∀ s owner, a.balanceOf s owner = some (s.balances token owner)
  exact : ∀ s sender n, 0 < n → n ≤ s.balances token sender →
    (sender = recipient ∨ s.balances token recipient+n ≤ maxWord) →
    a.transfer s sender recipient n = .ok (move s token sender recipient n)

def Adapter.send (a : Adapter) (s : Accounts) (sender recipient n : Nat) : Frame :=
  if n = 0 then .ok s else a.transfer s sender recipient n

def Adapter.leg (a : Adapter) (e : Escrow) (oracle : Address) (s : Accounts)
    (token recipient : Address) : Frame := do
  if recipient = 0 then .error s else
  let middle ← a.send (debit e s token) oracle recipient (released e (view e s) token)
  match a.balanceOf middle e.account with
  | none => .error middle
  | some residual => a.send middle e.account recipient residual

def Adapter.single (a : Adapter) (e : Escrow) (oracle : Address) (s : Accounts)
    (caller token recipient : Address) : Frame :=
  if authorized e caller token recipient then a.leg e oracle s token recipient else .error s

private theorem send_match (ordinary : Ordinary a token recipient)
    (run : send s token sender recipient n true = .ok out) :
    a.send s sender recipient n = .ok out := by
  by_cases zero : n = 0
  · simpa [send, Adapter.send, zero] using run
  · have fit := ((IndependentRetry.payable_iff ..).mpr ⟨_, run⟩).resolve_left zero
    rw [Adapter.send, ite_eq_right zero, ordinary.exact s sender n (Nat.pos_of_ne_zero zero) fit.2.1 fit.2.2,
      send_success run]

private theorem leg_match (ordinary : Ordinary a token recipient)
    (run : runLeg e oracle s token recipient CanonicalWithdrawal.ready = .ok out) :
    a.leg e oracle s token recipient = .ok out := by
  obtain ⟨nz, middle, first, last⟩ := leg_success run
  simp only [Adapter.leg, ite_eq_right nz, send_match ordinary first, Bind.bind, Except.bind,
    ordinary.truthful, send_match ordinary last]

/-- Every funded eligible call is realized by any ordinary asset adapter.
    The public guard still rejects an unauthorized redirect before either send. -/
theorem ordinary_rights (ordinary : Ordinary a token recipient) (c : Closing e s oracle token)
    (supply : Supply s token) (supported : token = e.collateral ∨ token = e.rep)
    (distinct : oracle ≠ e.account) (outside : recipient ≠ e.account) (nz : recipient ≠ 0)
    (word : s.holder e.account token ≤ maxWord) (caller : Address) :
    ((∃ out, a.single e oracle s caller token recipient = .ok out) ↔
      caller = e.sponsor ∨ recipient = e.sponsor) ∧
    ∀ out, a.single e oracle s caller token recipient = .ok out → Accounting e oracle s out token recipient := by
  have avail := available e s oracle token recipient supply distinct outside nz c.funded
  obtain ⟨out, candidate⟩ := (IndependentRetry.available_iff ..).mp avail
  have done := leg_match ordinary candidate
  have acc := leg_accounting candidate distinct outside word
  by_cases allowed : caller = e.sponsor ∨ recipient = e.sponsor
  · have auth : authorized e caller token recipient := ⟨allowed, outside, supported⟩
    simp only [Adapter.single, ite_eq_left auth, done, Except.ok.injEq]
    exact ⟨⟨fun _ => allowed, fun _ => ⟨out, rfl⟩⟩, fun _ eq => eq ▸ acc⟩
  · have rejected : ¬ authorized e caller token recipient := fun h => allowed h.1
    simp [Adapter.single, rejected, allowed]

theorem ordinary_retry (ordinary : Ordinary a token recipient) (c : Closing e s oracle token)
    (supply : Supply s token) (supported : token = e.collateral ∨ token = e.rep)
    (different : other ≠ token) (distinct : oracle ≠ e.account) (outside : recipient ≠ e.account)
    (nz : recipient ≠ 0) (word : s.holder e.account token ≤ maxWord)
    (prior : Frame) (failed : ∃ pending, prior = .error pending)
    (caller : Address) (permitted : caller = e.sponsor ∨ recipient = e.sponsor) :
    atomic s prior = s ∧ ∃ out, a.single e oracle (atomic s prior) caller token recipient = .ok out ∧
      (recipient ≠ e.sponsor → caller = e.sponsor) ∧ Accounting e oracle s out token recipient ∧
      out.holder e.account other = s.holder e.account other ∧
      (∀ owner, out.balances other owner = s.balances other owner) := by
  obtain ⟨_, rfl⟩ := failed
  obtain ⟨rights, full⟩ := ordinary_rights ordinary c supply supported distinct outside nz word caller
  obtain ⟨out, paid⟩ := rights.mpr permitted
  have accounting := full out paid
  exact ⟨rfl, out, paid, fun d => permitted.resolve_right d, accounting,
    accounting.2.2.2.1 e.account other (.inr different),
    fun owner => accounting.2.2.2.2 other owner (.inl different)⟩

end Inv58.SupportedDelivery

#print axioms Inv58.SupportedDelivery.ordinary_rights
#print axioms Inv58.SupportedDelivery.ordinary_retry
