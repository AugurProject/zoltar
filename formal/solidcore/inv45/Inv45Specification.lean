import Inv45Labels
import Inv45Interpolation
namespace Inv45
/-- The complete numerical and textual scalar specification, independently of storage. -/
theorem scalarSpecification (lo hi : Int) (n : Nat) (unit : List Nat) (rise : lo<hi) (pos : 0<n) :
    Function.Injective (fun k => Text.label (Scale.display lo (hi-lo).toNat n k) unit n (Scale.tag (hi-lo).toNat n k)) ∧
    Monotone (Scale.display lo (hi-lo).toNat n) ∧
    Scale.display lo (hi-lo).toNat n 0=lo ∧ Scale.display lo (hi-lo).toNat n n=hi :=
  ⟨fun x y e=>Text.labelDistinct lo hi n unit x y rise pos e, Scale.monotone _ _ _,
    Scale.leftEndpoint _ _ _,Scale.rightEndpoint _ _ _ rise pos⟩
end Inv45

namespace Inv45.Public
def labelFor (lo hi : Int) (unit : List Nat) (n k : Nat) :=
  Text.label (Scale.display lo (hi-lo).toNat n k) unit n (Scale.tag (hi-lo).toNat n k)
end Inv45.Public
