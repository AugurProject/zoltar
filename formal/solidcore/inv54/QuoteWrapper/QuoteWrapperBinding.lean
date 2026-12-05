import QuoteWrapperMin
import PrefixBinding

set_option maxRecDepth 8192
set_option maxHeartbeats 1500000

namespace Inv54.PrefixExecution

open SolidCore.Solidity.Source

shape_ctor shape_FunctionDef_mk for FunctionDef.mk : FunctionDef with
  (name : String) (selector : Option Nat) (payable : Bool) (params : List BindingDecl)
  (cleanups : List AbiCleanup) (returns : List BindingDecl) (body : Stmt)
  (dispatchId : Option Nat) total
shape_ctor shape_AbiCleanup_uint for AbiCleanup.uint : AbiCleanup with (bits : Nat)
shape_ctor shape_Expr_ternary for Expr.ternary : Expr with (test : Expr) (yes : Expr) (no : Expr)
shape_ctor shape_Stmt_unchecked for Stmt.unchecked : Stmt with (body : Stmt)
shape_ctor shape_BinaryOp_div for BinaryOp.div : BinaryOp with
shape_ctor shape_BinaryOp_mul for BinaryOp.mul : BinaryOp with
shape_ctor shape_BinaryOp_bitXor for BinaryOp.bitXor : BinaryOp with
shape_ctor shape_CastKind_uintCast for CastKind.uintCast : CastKind with

end Inv54.PrefixExecution

namespace Inv54.QuoteWrapper

open SolidCore.Solidity.Source Inv54.QuoteRead Inv54.PrefixExecution

private def entryShape : Shape (Option FunctionDef) := checked_shape% (some wrapperEntry)
private def bidsShape : Shape (Option StorageField) := checked_shape% (some bidField)
private def finalizedShape : Shape (Option StorageField) := checked_shape% (some finalizedField)
private def targetShape : Shape (Option StorageField) := checked_shape% (some (uintField "targetLots" 2))
private def inventoryShape : Shape (Option StorageField) := checked_shape% (some (uintField "inventoryAttoRep" 3))
private def lotValueShape : Shape (Option StorageField) := checked_shape% (some (uintField "lotAttoEth" 1))
private def minShape : Shape (Option InternalFunction) := checked_shape% (some minFunction)
private def ternaryShape : Shape (Option InternalFunction) := checked_shape% (some ternaryFunction)
private def safeCastShape : Shape (Option InternalFunction) := checked_shape% (some safeCastFunction)

private theorem entry_field (contract : Contract) (key : BitVec 256) (name : String) :
    (entryContext contract key).storageField? name = contract.context.storageField? name := rfl

theorem checked_wrapper_binding : WrapperBinding checkedPrefixModel := by
  refine ⟨PrefixExecution.checked_binding.checkedModel, entryShape.sound _ ?_,
    fun _ => bidsShape.sound _ ?_, fun _ => finalizedShape.sound _ ?_,
    fun _ => targetShape.sound _ ?_, fun _ => inventoryShape.sound _ ?_,
    fun _ => lotValueShape.sound _ ?_⟩
  all_goals first | (rw [entry_field]; native_decide) | native_decide

theorem checked_min_binding : MinBinding checkedPrefixModel.core.table := by
  refine ⟨minShape.sound _ ?_, ternaryShape.sound _ ?_, safeCastShape.sound _ ?_⟩
  all_goals native_decide

end Inv54.QuoteWrapper

#print axioms Inv54.QuoteWrapper.checked_wrapper_binding
#print axioms Inv54.QuoteWrapper.checked_min_binding
