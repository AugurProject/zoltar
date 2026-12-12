import Std

namespace Inv43DecoderBounds

theorem halfAllocations (payload : List UInt8) (hlen : payload.length ≤ 49150) :
    let k := payload.length / 2
    let fits := fun (n : Nat) => 128 + (((n + 31) / 32) * 32 + 32) ≤ 0xffffffffffffffff
    fits (payload.take k).length ∧ fits (payload.drop k).length := by
  simp only [List.length_take, List.length_drop]
  omega

#print axioms halfAllocations

end Inv43DecoderBounds
