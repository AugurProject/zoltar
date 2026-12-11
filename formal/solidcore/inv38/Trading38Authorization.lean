import Trading38Locked
namespace Trading38
abbrev Allowances := Nat → Nat → Nat
def emptyAllowances : Allowances := fun _ _=>0
def approve (a : Allowances) (owner spender value : Nat) : Allowances :=
  fun query target=>if query=owner ∧ target=spender then value else a query target
def spend (a : Allowances) (owner spender value : Nat) : Allowances :=
  if a owner spender=wordLimit-1 then a else approve a owner spender (a owner spender-value)
def LockedAllowances (a : Allowances) := ∀ spender,a lock spender=0

theorem emptyLocked : LockedAllowances emptyAllowances := by intro spender;rfl

theorem approveLocked (a : Allowances) (owner spender value : Nat) (locked : LockedAllowances a)
    (ordinary : owner≠lock) : LockedAllowances (approve a owner spender value) := by
  intro who
  simp [approve,Ne.symm ordinary,locked who]

theorem spendLocked (a : Allowances) (owner spender value : Nat) (locked : LockedAllowances a) :
    LockedAllowances (spend a owner spender value) := by
  unfold spend
  split
  · exact locked
  · by_cases same : owner=lock
    · subst owner
      intro who
      simp [approve,locked spender,locked who]
    · exact approveLocked a owner spender _ locked same

theorem spendingFromLock (a : Allowances) (owner spender value : Nat)
    (locked : LockedAllowances a)
    (allowed : a owner spender=wordLimit-1 ∨ value≤a owner spender) :
    owner=lock → value=0 := by
  intro same
  subst owner
  rw [locked spender] at allowed
  rcases allowed with impossible | enough
  · have positive : 0<wordLimit-1 := by decide
    omega
  · omega

/-- Approval actions originate from an ordinary caller, or src a successful permit whose owner
    is not the lock address under the ordinary no-lock-signature assumption. Spending itself may
    name the lock, and zero-value transferFrom remains admitted. -/
inductive AuthorizationHistory : Allowances → Prop where
  | start : AuthorizationHistory emptyAllowances
  | approve {a : Allowances} (h : AuthorizationHistory a) (owner spender value : Nat)
      (ordinary : owner≠lock) (fits : value<wordLimit) : AuthorizationHistory (Trading38.approve a owner spender value)
  | spend {a : Allowances} (h : AuthorizationHistory a) (owner spender value : Nat)
      (allowed : a owner spender=wordLimit-1 ∨ value≤a owner spender) :
      AuthorizationHistory (Trading38.spend a owner spender value)

theorem AuthorizationHistory.locked {a : Allowances} (h : AuthorizationHistory a) : LockedAllowances a := by
  induction h with
  | start => exact emptyLocked
  | approve h owner spender value ordinary _ ih => exact approveLocked _ owner spender value ih ordinary
  | spend h owner spender value _ ih => exact spendLocked _ owner spender value ih

theorem AuthorizationHistory.noPositiveLockSpend {a : Allowances} (h : AuthorizationHistory a)
    (owner spender value : Nat) (allowed : a owner spender=wordLimit-1 ∨ value≤a owner spender) :
    owner=lock → value=0 := spendingFromLock a owner spender value h.locked allowed

#print axioms AuthorizationHistory.noPositiveLockSpend
end Trading38
