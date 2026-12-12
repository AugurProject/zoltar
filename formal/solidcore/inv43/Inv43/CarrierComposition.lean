import Init

namespace CarrierComposition

/-- The two code reads skip one byte per carrier and occupy adjacent intervals. -/
theorem loadLayout (base length : Nat) (supported : length ≤ 49_150) :
    let firstCodeLength := length / 2 + 1
    let secondCodeLength := length - length / 2 + 1
    firstCodeLength ≤ 24_576 ∧ secondCodeLength ≤ 24_576 ∧
    firstCodeLength + secondCodeLength - 2 = length ∧
    base + 31 + firstCodeLength = base + 32 + (firstCodeLength - 1) ∧
    base + 31 + firstCodeLength + (secondCodeLength - 1) = base + 32 + length := by
  dsimp
  omega

/-- The two stored runtimes are stable and exactly STOP followed by their half. -/
theorem readBack (payload firstRuntime secondRuntime : List UInt8)
    (firstStored : firstRuntime = 0 :: payload.take (payload.length / 2))
    (secondStored : secondRuntime = 0 :: payload.drop (payload.length / 2)) :
    firstRuntime.drop 1 ++ secondRuntime.drop 1 = payload := by
  subst firstRuntime
  subst secondRuntime
  exact List.take_append_drop _ _

#print axioms loadLayout
#print axioms readBack

end CarrierComposition
