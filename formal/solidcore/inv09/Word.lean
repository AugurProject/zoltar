import Std

namespace Inv09.Word

abbrev limit : Nat := 2 ^ 256

def add (a b : Nat) : Option Nat := if a + b < limit then some (a + b) else none

def sub (a b : Nat) : Option Nat := if b ≤ a then some (a - b) else none

theorem add_value {a b result : Nat} (ok : add a b = some result) : result = a + b := by
  unfold add at ok
  split at ok <;> simp_all

theorem sub_value {a b result : Nat} (ok : sub a b = some result) :
    b ≤ a ∧ result = a - b := by
  unfold sub at ok
  split at ok <;> simp_all

end Inv09.Word
