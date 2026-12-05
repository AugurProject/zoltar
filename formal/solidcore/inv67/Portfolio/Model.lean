import Inv67

namespace Inv67.Portfolio

open Inv66

structure Question where
  id : Nat
  units : Nat
  supply : Nat
  held : Nat

def Question.claim (q : Question) : Nat := q.held * q.units / q.supply

def Question.WellFormed (q : Question) : Prop :=
  q.held ≤ q.supply ∧ (q.supply = 0 → q.units = 0)

structure Book where
  cash : Nat
  escrow : Nat
  carry : Nat
  weight : Nat
  targetNum : Nat
  targetDen : Nat
  questions : List Question

def Book.net (b : Book) : Nat := netCash b.cash b.carry

def units (qs : List Question) : Nat := (qs.map Question.units).sum

def claims (qs : List Question) : Nat := (qs.map Question.claim).sum

def Book.WellFormed (b : Book) : Prop :=
  (b.questions.map Question.id).Nodup ∧
  (∀ q ∈ b.questions, q.WellFormed) ∧
  units b.questions ≤ b.weight ∧ b.carry < scale ∧ b.carry ≤ b.cash * scale ∧
  (b.weight = 0 → b.cash = 0) ∧
  0 < b.targetDen ∧ b.weight * b.targetNum ≤ b.net * b.targetDen

theorem claims_le_units (qs : List Question) (valid : ∀ q ∈ qs, q.WellFormed) :
    claims qs ≤ units qs := by
  induction qs with
  | nil => decide
  | cons q qs ih =>
    exact Nat.add_le_add (floor_le _ _ _ (valid q (by simp)).1)
      (ih (fun r hr => valid r (by simp [hr])))

theorem Book.claims_le_weight (b : Book) (valid : b.WellFormed) : claims b.questions ≤ b.weight :=
  Nat.le_trans (claims_le_units _ valid.2.1) valid.2.2.1

theorem claims_eq_zero (qs : List Question) (empty : ∀ q ∈ qs, q.held = 0) : claims qs = 0 := by
  induction qs with
  | nil => rfl
  | cons q qs ih =>
    change q.held * q.units / q.supply + claims qs = 0
    simp [empty q (by simp), ih (fun r hr => empty r (by simp [hr]))]

-- List position selects one distinct question ID. Unlisted units have no
-- actor holdings and are untouched by every step.
def Book.account (b : Book) (q : Question) : Account :=
  ⟨b.cash, b.escrow, b.carry, b.weight, q.units, q.supply, q.held⟩

def replace (b : Book) (left : List Question) (q : Question)
    (right : List Question) (a : Account) : Book :=
  ⟨a.cash, a.escrow, a.carry, a.weight,
    if a.weight = 0 then 1 else b.targetNum,
    if a.weight = 0 then 1 else b.targetDen,
    left ++ ⟨q.id, a.question, a.supply, a.held⟩ :: right⟩

def Book.value (b : Book) : Nat := claims b.questions * b.net / b.weight

def Book.potential (b : Book) : Nat := b.value + b.carry

def Book.openingAllowance (b : Book) : Nat := b.potential / scale

def Book.aggregateQuote (b : Book) : Nat :=
  (b.questions.map fun q => (b.account q).quote).sum

-- Successful ordinary funded active-book transitions at an unchanged
-- accounting clock. Each update uses the INV-67 source projection.
inductive Step : Book → Nat → Nat → Book → Prop where
  | mint (b : Book) (left right : List Question) (q : Question) (deposit : Nat)
      (selected : b.questions = left ++ q :: right)
      (valid : b.WellFormed) (positive : 0 < deposit)
      (shares : 0 < (mintQuote deposit b.weight b.net q.units q.supply).1)
      (emptyTarget : b.weight = 0 → b.targetNum ≤ b.targetDen) :
      Step b deposit 0 (replace b left q right (afterMint (b.account q) deposit))
  | redeem (b : Book) (left right : List Question) (q : Question) (shares : Nat)
      (selected : b.questions = left ++ q :: right)
      (valid : b.WellFormed) (positive : 0 < shares) (owned : shares ≤ q.held) :
      Step b 0 (afterBurn (b.account q) shares).1
        (replace b left q right (afterBurn (b.account q) shares).2)

-- A run can stop at any state. Counters accumulate from the opening
-- state, so every intermediate boundary has a Run witness as well.
inductive Run (opening : Book) : Nat → Nat → Book → Prop where
  | nil : opening.WellFormed → Run opening 0 0 opening
  | snoc {b z : Book} {d p deposit payout : Nat} :
      Run opening d p b → Step b deposit payout z → z.WellFormed →
      Run opening (d + deposit) (p + payout) z

end Inv67.Portfolio
