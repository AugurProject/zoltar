import Lean

namespace Inv03.OperandCaps

def limit : Nat := 2^128

/-- Credit returned by the two branches of _quoteMint. -/
def credit (added q supply : Nat) : Nat :=
  if supply = 0 then added else
    let numerator := (added * supply / q) * q
    numerator / supply + (if numerator % supply = 0 then 0 else 1)

theorem credit_le_added (added q supply : Nat) : credit added q supply ≤ added := by
  by_cases zero : supply = 0
  · simp [credit, zero]
  simp only [credit, ite_eq_right zero]
  let n := (added * supply / q) * q
  change n / supply + (if n % supply = 0 then 0 else 1) ≤ added
  have fit : n ≤ added * supply := Nat.div_mul_le_self _ _
  have split : n / supply * supply + n % supply = n := by
    simpa [Nat.mul_comm] using Nat.div_add_mod n supply
  split
  · have le := Nat.mul_le_mul_right supply (show n / supply * supply ≤ n by omega)
    have fit' : n / supply * supply ≤ added * supply := by omega
    exact Nat.le_of_mul_le_mul_right fit' (Nat.pos_of_ne_zero zero)
  · rename_i nonzero
    have lt : n / supply * supply < added * supply := by omega
    have := Nat.lt_of_mul_lt_mul_right lt
    omega

/-- A live slot loses a debit or leaves the active accounting by losing its
entire weight. A zero slot can stand for an absent claim. -/
inductive Debit : List Nat → List Nat → Nat → Prop where
  | nil : Debit [] [] 0
  | cons {old d before after tailDebit} (fits : d ≤ old)
      (tail : Debit before after tailDebit) :
      Debit (old :: before) ((old - d) :: after) (d + tailDebit)

theorem Debit.balance {before after d} (step : Debit before after d) :
    after.sum + d = before.sum := by
  induction step with
  | nil => simp
  | cons fits _ ih => simp only [List.sum_cons]; omega

private theorem sum_slot (left : List Nat) (q : Nat) (right : List Nat) :
    (left ++ q :: right).sum = left.sum + q + right.sum := by
  induction left with
  | nil => simp
  | cons _ _ ih => simp only [List.cons_append, List.sum_cons, ih]; omega

/-- The list holds only the materialized live weights of one book. A split
identifies the slot that the successful mint reads and replaces. -/
inductive BookHistory : Nat → List Nat → Prop where
  | fresh : BookHistory 0 []
  | zeroSlot {total live} : BookHistory total live → BookHistory total (0 :: live)
  | copy {total live} : BookHistory total live → BookHistory total live
  | mint {total left q right added supply}
      (previous : BookHistory total (left ++ q :: right))
      (guard : added < limit - total) :
      BookHistory (total + credit added q supply) (left ++ (q + credit added q supply) :: right)
  | reduce {total before after d} (previous : BookHistory total before)
      (step : Debit before after d) : BookHistory (total - d) after

theorem BookHistory.accounting {total live} (history : BookHistory total live) :
    total = live.sum ∧ total < limit := by
  induction history with
  | fresh => exact ⟨rfl, by decide⟩
  | zeroSlot _ ih => simpa using ih
  | copy _ ih => exact ih
  | mint previous guard ih =>
    rename_i total left q right added supply
    have creditCap := credit_le_added added q supply
    simp only [sum_slot] at ih ⊢
    exact ⟨by omega, by omega⟩
  | reduce _ step ih =>
    have := step.balance
    exact ⟨by omega, by omega⟩

theorem mint_caps {total left q right added supply}
    (previous : BookHistory total (left ++ q :: right))
    (guard : added < limit - total) :
    total + credit added q supply < limit ∧ q + credit added q supply < limit := by
  have account := previous.accounting
  simp only [sum_slot] at account
  have creditCap := credit_le_added added q supply
  exact ⟨by omega, by omega⟩

/-- Provenance of an individual stored or materialized question weight.
A mint uses its own live book at the accrued pre-mint cut. -/
inductive QuestionHistory : Nat → Prop where
  | fresh : QuestionHistory 0
  | mint {total left q right added supply}
      (previous : BookHistory total (left ++ q :: right))
      (guard : added < limit - total) : QuestionHistory (q + credit added q supply)
  | copy {q} : QuestionHistory q → QuestionHistory q
  | reduce {q} (previous : QuestionHistory q) {debit : Nat} (fits : debit ≤ q) :
      QuestionHistory (q - debit)

theorem QuestionHistory.capped {q} (history : QuestionHistory q) : q < limit := by
  induction history with
  | fresh => decide
  | mint previous guard => exact (mint_caps previous guard).2
  | copy _ ih => exact ih
  | reduce _ _ ih => exact Nat.lt_of_le_of_lt (Nat.sub_le ..) ih

theorem operand_caps {q total live} (question : QuestionHistory q) (book : BookHistory total live) :
    q < 2^128 ∧ total < 2^128 :=
  ⟨question.capped, book.accounting.2⟩

end Inv03.OperandCaps

#print axioms Inv03.OperandCaps.credit_le_added
#print axioms Inv03.OperandCaps.BookHistory.accounting
#print axioms Inv03.OperandCaps.operand_caps
