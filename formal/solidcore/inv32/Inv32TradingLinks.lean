import Inv32Library
import Inv32ExactForward
import Inv32ExactInverse
import Inv32ExactRatio
open SolidCore.Solidity.Source
namespace Inv32Library
open Inv32Bodies.Ratio in
theorem linkRatio : Link key [.word "scale", .word "numeratorPart", .word "otherPart"] [.word "_ret0"] body :=
  link _ _ _ _ (by native_decide) checkedBody
open Inv32Bodies.Forward in
theorem linkForward : Link key [.word "reserveIn", .word "reserveOut", .word "amountIn", .word "feeBps"] [.word "amountOut", .word "feeAmount"] body :=
  link _ _ _ _ (by native_decide) checkedBody
open Inv32Bodies.Inverse in
theorem linkInverse : Link key [.word "reserveIn", .word "reserveOut", .word "amountOut", .word "feeBps"] [.word "amountIn", .word "feeAmount"] body :=
  link _ _ _ _ (by native_decide) checkedBody
end Inv32Library
