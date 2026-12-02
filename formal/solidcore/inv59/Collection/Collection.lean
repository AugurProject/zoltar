import Init.Omega

namespace Inv59.Collection

structure Cash where
  escrow : Nat
  pending : Nat
  assigned : Nat → Nat
  mirrored : Nat → Nat

inductive CreditKind where
  | timed | resolution
  deriving DecidableEq

structure Credit where
  owner : Nat
  kind : CreditKind
  amount : Nat
  deriving DecidableEq

def wordLimit : Nat := 2 ^ 256

-- Book totals and fee escrow are read after the caller's book operation.
-- A successful collection returns the old escrow and adds it to custody.
def collect (isServices : Bool) (before : Cash) : Option (Cash × Nat) :=
  if before.escrow = 0 then some (before, 0)
  else if isServices = true ∧ before.pending + before.escrow < wordLimit then
    some ({before with escrow := 0, pending := before.pending + before.escrow}, before.escrow)
  else none

def addAt (balances : Nat → Nat) (owner amount : Nat) : Nat → Nat :=
  fun key => if key = owner then balances key + amount else balances key

-- On success, the Services assignment and the receiving ledger's mirror
-- increase together. The trace records the ledger entry and its argument.
def credit (owner : Nat) (kind : CreditKind) (amount : Nat) (s : Cash) :
    Option (Cash × List Credit) :=
  if amount = 0 then some (s, [])
  else if s.assigned owner + amount < wordLimit ∧ s.mirrored owner + amount < wordLimit then
    some ({s with assigned := addAt s.assigned owner amount,
                  mirrored := addAt s.mirrored owner amount}, [⟨owner, kind, amount⟩])
  else none

def receipt (owner : Nat) (kind : CreditKind) (amount : Nat) : List Credit :=
  if amount = 0 then [] else [⟨owner, kind, amount⟩]

theorem collect_success (s t : Cash) (isServices : Bool) (amount : Nat)
    (h : collect isServices s = some (t, amount)) :
    t.escrow = 0 ∧ amount = s.escrow ∧ t.pending = s.pending + amount ∧
    t.assigned = s.assigned ∧ t.mirrored = s.mirrored ∧
    (amount ≠ 0 → isServices = true) := by
  unfold collect at h
  split at h
  · obtain ⟨rfl, rfl⟩ := Option.some.inj h
    simp_all
  · split at h
    · obtain ⟨rfl, rfl⟩ := Option.some.inj h
      simp_all
    · contradiction

@[simp] theorem addAt_zero (balances : Nat → Nat) (owner : Nat) :
    addAt balances owner 0 = balances := by
  funext key
  by_cases h : key = owner <;> simp [addAt, h]

theorem credit_success (owner : Nat) (kind : CreditKind) (amount : Nat) (s t : Cash)
    (log : List Credit) (h : credit owner kind amount s = some (t, log)) :
    t.escrow = s.escrow ∧ t.pending = s.pending ∧
    t.assigned = addAt s.assigned owner amount ∧ t.mirrored = addAt s.mirrored owner amount ∧
    log = receipt owner kind amount := by
  unfold credit at h
  split at h
  · obtain ⟨rfl, rfl⟩ := Option.some.inj h
    simp_all [receipt]
  · split at h
    · obtain ⟨rfl, rfl⟩ := Option.some.inj h
      simp_all [receipt]
    · contradiction

theorem addAt_addAt (balances : Nat → Nat) (owner x y : Nat) :
    addAt (addAt balances owner x) owner y = addAt balances owner (x + y) := by
  funext key
  by_cases h : key = owner <;> simp [addAt, h, Nat.add_assoc]

structure Routed (s t : Cash) (owner amount : Nat) : Prop where
  drained : t.escrow = 0
  custody : t.pending = s.pending + amount
  assigned : t.assigned = addAt s.assigned owner amount
  mirrored : t.mirrored = addAt s.mirrored owner amount

end Inv59.Collection
