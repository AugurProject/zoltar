import Inv32Library
open SolidCore.Solidity.Source
namespace Inv32Rejection
/-- The internal functions that the rejection proofs call are stored in the function table with the
    expected signatures and bodies. -/
structure Links (t : FunctionTable) where
  /-- `Math.mul512` is linked. -/
  product : Inv32Internal.ProductLinked t
  /-- The floor `Math.mulDiv` is linked. -/
  floor : Inv32FloorCall.FloorLinked t
  /-- `SafeCast.toUint` is linked. -/
  uint : Inv32Library.LinkAt t Inv32Bodies.ToUint.key [.flag "b"] [.word "u"] Inv32Bodies.ToUint.body
  /-- `Math.ternary` is linked. -/
  ternary : Inv32Library.LinkAt t Inv32Bodies.Ternary.key [.flag "condition",.word "a",.word "b"] [.word "_ret0"] Inv32Bodies.Ternary.body
  /-- `Panic.panic` is linked. -/
  panic : Inv32Library.LinkAt t Inv32Bodies.Panic.key [.word "code"] [] Inv32Bodies.Panic.body
/-- The deployed function table links every function used by the rejection proofs. -/
theorem trading : Links Inv32Dispatch.model.core.table :=
  ⟨Inv32Internal.signature,Inv32FloorCall.sig,Inv32Library.linkToUint,Inv32Library.linkTernary,Inv32Library.linkPanic⟩
end Inv32Rejection
