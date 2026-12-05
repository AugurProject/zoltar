import Inv46

namespace Inv46

-- A live funded book with fractional fee carry and a stored ratio of 3:2
-- requires 197 raw units. Its funded fork snapshots 199 and clears carry.
def fundedSource : Book := ⟨131200000000, 199, 200000000, ⟨3, 2⟩⟩
def partialChild : Book := fundedSource.child 198
def zeroChild : Book := partialChild.child 0
def partialGrandchild : Book := zeroChild.child 99
def topUpBelow : Book := partialGrandchild.topUp 99
def topUpEqual : Book := topUpBelow.topUp 1

example : fundedSource.valid := by unfold Book.valid Book.funded; decide
example : fundedSource.requiredCash = 197 := by decide
example : fundedSource.funded := by unfold Book.funded; decide
example : fundedSource.requiredForkCash = 199 := by decide
example : partialChild.target.numerator = 199 * scale := by decide
example : partialChild.target.denominator = fundedSource.units := by decide
example : partialChild.carry = 0 := by decide
example : partialChild.cash = 198 := by decide
example : partialChild.requiredCash = 199 := by decide
example : partialChild.runoff := by unfold Book.runoff; decide
example : zeroChild.requiredCash = 199 := by decide
example : partialGrandchild.requiredForkCash = 199 := by decide
example : topUpBelow.cash = 198 := by decide
example : topUpBelow.requiredCash = 199 := by decide
example : topUpBelow.runoff := by unfold Book.runoff; decide
example : topUpEqual.cash = 199 := by decide
example : topUpEqual.requiredCash = 199 := by decide
example : topUpEqual.funded := by unfold Book.funded; decide
example : (topUpEqual.child 199).funded := by unfold Book.funded; decide

example : Trace partialChild [zeroChild, partialGrandchild, topUpBelow, topUpEqual] :=
  .next (.fork 0 (by decide)) <|
    .next (.fork 99 (by decide)) <|
    .next (.topUp 99 (by decide)) <|
    .next (.topUp 1 (by decide)) <| .nil _

-- The raw threshold could drop if a fictitious underfunded parent had
-- nonzero carry. Such a state is excluded by reachable_valid.
def fabricated : Book := ⟨scale, 0, 1, ⟨1, 1⟩⟩
example : fabricated.requiredForkCash < fabricated.requiredCash := by decide
example : ¬ Reachable fabricated := by
  intro h
  have carry := runoff_carry_zero (reachable_valid h) (show fabricated.runoff by unfold Book.runoff; decide)
  exact (show fabricated.carry ≠ 0 by decide) carry

end Inv46
