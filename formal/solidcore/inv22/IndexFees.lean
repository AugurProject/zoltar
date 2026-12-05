import Inv61

namespace Inv22.IndexFees

/-- A fully evaluated index tag gives each leaf its previewed balance.
    Internal-node fees are evaluated at the membership that earned them. -/
inductive Tree where
  | leaf (id commitment fees : Nat)
  | branch (left right : Tree) (fees : Nat)

open Tree

def weight : Tree → Nat
  | leaf _ k _ => k
  | branch l r _ => weight l + weight r

def add : Tree → Nat → Tree
  | leaf id k fee, extra => leaf id k (fee + extra)
  | branch l r fee, extra => branch l r (fee + extra)

def leftPart (l r : Tree) (fee : Nat) : Nat :=
  fee * weight l / (weight l + weight r)

theorem leftPart_le (l r : Tree) (fee : Nat) : leftPart l r fee ≤ fee := by
  by_cases zero : weight l + weight r = 0
  · simp [leftPart, zero]
  · unfold leftPart
    have parts := Inv61.partition_conserves fee (weight l) 0 (weight r) (by omega)
    simp only [Nat.add_zero] at parts
    rcases eq : Inv61.partition fee (weight l) 0 (weight l + weight r) with ⟨x, y, z⟩
    rw [eq] at parts
    have left : x = fee * weight l / (weight l + weight r) := congrArg Prod.fst eq.symm
    omega

def book : Tree → Nat → List (Nat × Nat)
  | leaf id _ fee, carry => [(id, fee + carry)]
  | branch l r fee, carry =>
    let amount := fee + carry
    let x := leftPart l r amount
    book l x ++ book r (amount - x)

def storedFees : Tree → Nat
  | leaf _ _ fee => fee
  | branch l r fee => storedFees l + storedFees r + fee

theorem book_conserves (t : Tree) (carry : Nat) :
    ((book t carry).map Prod.snd).sum = storedFees t + carry := by
  induction t generalizing carry with
  | leaf => simp [book, storedFees]
  | branch l r fee hl hr =>
    simp [book, storedFees, hl, hr]
    have bound := leftPart_le l r (fee + carry)
    omega

theorem book_add (t : Tree) (fee : Nat) : book (add t fee) 0 = book t fee := by
  cases t <;> simp [add, book]

def push (l r : Tree) (fee : Nat) : Tree :=
  let x := leftPart l r fee
  branch (add l x) (add r (fee - x)) 0

@[simp] theorem weight_add (t : Tree) (fee : Nat) : weight (add t fee) = weight t := by
  cases t <;> rfl

theorem push_preserves_book (l r : Tree) (fee : Nat) :
    book (push l r fee) 0 = book (branch l r fee) 0 := by
  simp [push, book, leftPart, book_add]

/-- A structural edit at a pushed node sees zero old fees at that node.
    The existing sibling keeps its balance and a fresh leaf starts at zero. -/
theorem insert_preserves_old (freshId freshK : Nat) (sibling : Tree) :
    book (branch (leaf freshId freshK 0) sibling 0) 0 =
      (freshId, 0) :: book sibling 0 ∧
    book (branch sibling (leaf freshId freshK 0) 0) 0 =
      book sibling 0 ++ [(freshId, 0)] := by
  simp [book, leftPart]

theorem detach_keeps_fee (id k fee : Nat) (sibling : Tree) :
    book (branch (leaf id k fee) sibling 0) 0 = (id, fee) :: book sibling 0 ∧
    book (branch sibling (leaf id k fee) 0) 0 = book sibling 0 ++ [(id, fee)] := by
  simp [book, leftPart]

/-- After pushing the old root and the pivot, their two new branches
    start with zero fees. The three boundary subtree balances are unchanged. -/
theorem pushed_rotation (a b c : Tree) :
    book (branch a (branch b c 0) 0) 0 =
      book (branch (branch a b 0) c 0) 0 := by
  simp [book, leftPart, List.append_assoc]

/-- Once on a leaf, fees are independent of later changes to its weight. -/
theorem reweight_keeps_fee (id oldK newK fee : Nat) :
    book (leaf id oldK fee) 0 = book (leaf id newK fee) 0 := rfl

#print axioms book_conserves
#print axioms push_preserves_book
#print axioms insert_preserves_old
#print axioms detach_keeps_fee
#print axioms pushed_rotation
#print axioms reweight_keeps_fee

end Inv22.IndexFees
