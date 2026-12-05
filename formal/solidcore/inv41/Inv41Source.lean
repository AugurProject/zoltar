import Inv41Agreement
import Inv52Source

namespace Inv41

/-- On a branch the Solidity bit field is split + 1. Its mask tests just that position. -/
theorem mask_is_zero (probe split : Nat) :
    (probe &&& 2 ^ split) = 0 ↔ probe.testBit split = false := by
  constructor
  · intro zero
    have bit := congrArg (fun key : Nat => key.testBit split) zero
    simpa [Nat.testBit_and] using bit
  · intro clear
    apply Nat.eq_of_testBit_eq
    intro bit
    by_cases same : split = bit
    · subst bit
      simp [Nat.testBit_and, clear]
    · simp [Nat.testBit_and, same]

#print axioms mask_is_zero
#print axioms Inv52.Source.pinned_source

end Inv41
