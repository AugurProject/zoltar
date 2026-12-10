import Inv45FormatterExpressions
import Inv45TrimCopy
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.Format
open Bytes
def fraction := [blank temp0,decimalHoist "fractionalPart",blank temp1,padHoist,aliasBytes "fractionalBytes" temp1,
  Add.fromVar "trimIndex" (size "fractionalBytes"),Trim.loop,allocatedBytes "trimmed" "trimIndex",Trim.prefixCopy,
  Decimal.mem "result" (Option_some (pack [varP "integerString",Decimal.bytesLiteral [46],varP "trimmed"])),sign "result"]
def body := block [assign "value" (Shapes.signedCast (varP "value")),param "decimals",Decimal.initRet,block (integerSteps++fraction)]
def fn? := model.core.table.lookup? key
theorem present : fn?.isSome := by native_decide
def fn := fn?.get present
theorem source : fn.body=body.value := body.sound _ (by native_decide)
private def sig : List BindingDecl→List BindingDecl→Bool
  | [⟨"value",.int256,false⟩,⟨"decimals",.uint256,false⟩],[⟨"_ret0",.bytesCalldata,false⟩]=>true
  | _,_=>false
theorem signature : fn.params=[⟨"value",.int256,false⟩,⟨"decimals",.uint256,false⟩] ∧ fn.returns=[⟨"_ret0",.bytesCalldata,false⟩] := by
  have h : sig fn.params fn.returns := by native_decide
  generalize fn.params=ps at *;generalize fn.returns=rs at *
  unfold sig at h;split at h <;> simp_all
end Inv45.Format
