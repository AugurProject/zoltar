import Inv32Library
import Inv32ExactRatio
open SolidCore.Solidity.Source
namespace Inv32Library
open Inv32Bodies.Ratio in
theorem linkRatio : Link key [.word "scale", .word "numeratorPart", .word "otherPart"] [.word "_ret0"] body :=
  link _ _ _ _ (by native_decide) checkedBody
end Inv32Library
