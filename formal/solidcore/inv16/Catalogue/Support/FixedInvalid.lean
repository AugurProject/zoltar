import SourceSlice

namespace FixedInvalid

abbrev Uint256 := Fin (2 ^ 256)
def invalid : Uint256 := ⟨SourceSlice.invalidId, by decide⟩

/-- Checked evaluation of the coordinator's `outcome + 1` value argument. -/
def storedWord (outcome : Uint256) : Option Uint256 :=
  if fit : outcome.val + SourceSlice.increment < 2 ^ 256 then
    some ⟨outcome.val + SourceSlice.increment, fit⟩
  else none

/-- The coordinator's return expression after the lookup has bound `id`.
In the nonzero branch, subtracting one cannot underflow. -/
def decode (id : Uint256) : Bool × Uint256 :=
  if id.val = SourceSlice.sentinel then
    (SourceSlice.absentFlag, ⟨SourceSlice.absentValue, by decide⟩)
  else
    (SourceSlice.fixedFlag, ⟨id.val - SourceSlice.decrement, Nat.lt_of_le_of_lt (Nat.sub_le ..) id.isLt⟩)

theorem storedInvalid : storedWord invalid = some 1 := by decide

/-- Premise: the successful lookup supplied the stored Invalid word or the
zero sentinel as the local `id`. -/
theorem decodeInvalidOrAbsent (id : Uint256) :
    (id = 1 → decode id = (true, invalid)) ∧
    (id = 0 → decode id = (false, 0)) := by
  constructor
  · intro h
    subst id
    decide
  · intro h
    subst id
    decide

theorem fixedFlagDistinguishes : decode 1 ≠ decode 0 := by decide

theorem decodeStoredInvalid (id : Uint256)
    (readback : storedWord invalid = some id) : decode id = (true, invalid) :=
  (decodeInvalidOrAbsent id).1 (Option.some.inj (readback.symm.trans storedInvalid))

#print axioms storedInvalid
#print axioms decodeInvalidOrAbsent
#print axioms fixedFlagDistinguishes
#print axioms decodeStoredInvalid

end FixedInvalid
