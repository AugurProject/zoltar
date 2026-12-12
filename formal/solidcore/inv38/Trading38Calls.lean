import Trading38Authorization
namespace Trading38
open Inv39

/-- Source-level LP ledger actions after successful initialization. Pre-initialization approvals
    need not be empty: the start accepts any ordinary authorization history. -/
inductive Calls (recipient scale : Nat) : Balances → Allowances → Prop where
  | start (a : Allowances) (authorizations : AuthorizationHistory a) :
      Calls recipient scale (initialized recipient scale) a
  | approve {b : Balances} {a : Allowances} (h : Calls recipient scale b a)
      (owner spender value : Nat) (ordinary : owner≠lock) (fits : value<wordLimit) :
      Calls recipient scale b (Trading38.approve a owner spender value)
  | mint {b : Balances} {a : Allowances} (h : Calls recipient scale b a)
      (dst amount : Nat) (nonzero : dst≠0) (fits : total b+amount<wordLimit) :
      Calls recipient scale (Trading38.mint dst amount b) a
  | transfer {b : Balances} {a : Allowances} (h : Calls recipient scale b a)
      (src dst amount : Nat) (fromNonzero : src≠0) (toNonzero : dst≠0)
      (ordinaryCaller : src≠lock) (enough : amount≤balance src b) :
      Calls recipient scale (move src dst amount b) a
  | transferFrom {b : Balances} {a : Allowances} (h : Calls recipient scale b a)
      (src dst spender amount : Nat) (fromNonzero : src≠0) (toNonzero : dst≠0)
      (enough : amount≤balance src b)
      (allowed : a src spender=wordLimit-1 ∨ amount≤a src spender) :
      Calls recipient scale (move src dst amount b) (spend a src spender amount)
  | burn {b : Balances} {a : Allowances} (h : Calls recipient scale b a)
      (src amount : Nat) (nonzero : src≠0) (ordinaryCaller : src≠lock)
      (enough : amount≤balance src b) : Calls recipient scale (Trading38.burn src amount b) a

theorem Calls.authorizations {recipient scale : Nat} {b : Balances} {a : Allowances}
    (h : Calls recipient scale b a) : AuthorizationHistory a := by
  induction h with
  | start a history => exact history
  | approve h owner spender value ordinary fits ih => exact ih.approve owner spender value ordinary fits
  | mint h dst amount nonzero fits ih => exact ih
  | transfer h src dst amount fromNonzero toNonzero ordinary enough ih => exact ih
  | transferFrom h src dst spender amount fromNonzero toNonzero enough allowed ih =>
    exact ih.spend src spender amount allowed
  | burn h src amount nonzero ordinary enough ih => exact ih

theorem Calls.ledger {recipient scale : Nat} {b : Balances} {a : Allowances}
    (h : Calls recipient scale b a) : History (initialized recipient scale) b := by
  induction h with
  | start => exact .refl _
  | approve h owner spender value ordinary fits ih => exact ih
  | mint h dst amount nonzero fits ih => exact ih.mint dst amount nonzero fits
  | transfer h src dst amount fromNonzero toNonzero ordinary enough ih =>
    exact ih.transfer src dst amount fromNonzero toNonzero enough (fun same=>False.elim (ordinary same))
  | transferFrom h src dst spender amount fromNonzero toNonzero enough allowed ih =>
    exact ih.transfer src dst amount fromNonzero toNonzero enough
      (h.authorizations.noPositiveLockSpend src spender amount allowed)
  | burn h src amount nonzero ordinary enough ih =>
    exact ih.burn src amount nonzero enough (fun same=>False.elim (ordinary same))

/-- Ordinary approval/permit and transferFrom histories derive the no-positive-lock-debit premise. -/
theorem permanentlyLocked (recipient scale : Nat) (enough : minimum<scale) (fit : scale<wordLimit)
    (b : Balances) (a : Allowances) (calls : Calls recipient scale b a) :
    minimum≤balance lock b ∧ minimum≤total b ∧ total b<wordLimit ∧ total b≠0 :=
  permanent recipient scale enough fit b calls.ledger

#print axioms permanentlyLocked
end Trading38
