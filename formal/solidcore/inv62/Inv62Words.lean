import SolidCore.Solidity.Interpreter

namespace Inv62

open SolidCore.Solidity
abbrev limit : Nat := Shared.wordModulus

def add (a b : Nat) : Option Nat := if a + b < limit then some (a + b) else none
def mul (a b : Nat) : Option Nat := if a * b < limit then some (a * b) else none
def sub (a b : Nat) : Option Nat := if b ≤ a then some (a - b) else none

private theorem norm_eq {n : Nat} (h : n < limit) : Shared.norm n = n :=
  Nat.mod_eq_of_lt h

theorem add_checked (a b : Nat) (ha : a < limit) (hb : b < limit) :
    (Source.checkedAdd true a b).toOption = add a b := by
  by_cases fit : a + b < limit
  · have word : Shared.addWord a b = a + b := by
      change ((((a % limit) % limit) + ((b % limit) % limit)) % limit) % limit = _
      simp [Nat.mod_eq_of_lt ha, Nat.mod_eq_of_lt hb, Nat.mod_eq_of_lt fit]
    simp [Source.checkedAdd, Source.wordModulus, Except.toOption, add, norm_eq ha, norm_eq hb, fit, Nat.not_le.mpr fit, word]
  · simp [Source.checkedAdd, Source.wordModulus, Except.toOption, add, norm_eq ha, norm_eq hb, fit, Nat.le_of_not_gt fit]

theorem mul_checked (a b : Nat) (ha : a < limit) (hb : b < limit) :
    (Source.checkedMul true a b).toOption = mul a b := by
  by_cases fit : a * b < limit
  · have word : Shared.mulWord a b = a * b := by
      change ((((a % limit) % limit) * ((b % limit) % limit)) % limit) % limit = _
      simp [Nat.mod_eq_of_lt ha, Nat.mod_eq_of_lt hb, Nat.mod_eq_of_lt fit]
    simp [Source.checkedMul, Source.wordModulus, Except.toOption, mul, norm_eq ha, norm_eq hb, fit, Nat.not_le.mpr fit, word]
  · simp [Source.checkedMul, Source.wordModulus, Except.toOption, mul, norm_eq ha, norm_eq hb, fit, Nat.le_of_not_gt fit]

theorem sub_checked (a b : Nat) (ha : a < limit) (hb : b < limit) :
    (Source.checkedSub true a b).toOption = sub a b := by
  by_cases le : b ≤ a
  · have word : Shared.subWord a b = a - b := by
      change ((limit - ((b % limit) % limit) + ((a % limit) % limit)) % limit) % limit = _
      simp only [Nat.mod_eq_of_lt ha, Nat.mod_eq_of_lt hb]
      have h : limit - b + a = (a - b) + limit := by omega
      rw [h, Nat.add_mod_right, Nat.mod_eq_of_lt (show a - b < limit by omega)]
      exact Nat.mod_eq_of_lt (by omega)
    simp [Source.checkedSub, Except.toOption, sub, norm_eq ha, norm_eq hb, le, Nat.not_lt_of_ge le, word]
  · simp [Source.checkedSub, Except.toOption, sub, norm_eq ha, norm_eq hb, le, Nat.lt_of_not_ge le]

end Inv62

#print axioms Inv62.add_checked
#print axioms Inv62.mul_checked
#print axioms Inv62.sub_checked
