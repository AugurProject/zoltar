import Trading38Supply
import Inv03Bodies
import CheckedWordCall
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Trading38.Initializer
abbrev getterKey := "__internal_totalSupply()#[]"
def supplyRef : Pattern Expr :=
  ⟨.storageIdent "_totalSupply",fun | .storageRead .ref "_totalSupply" []=>true | _=>false,
    by intro e h;split at h <;> first | rfl | contradiction⟩
def retExpr := clean supplyRef
def getterShape := block [Stmt_skip,block [ret retExpr]]
theorem internalGetter : ∃ f,pairModel.core.table.lookup? getterKey=some f ∧
    f.params=Inv32Internal.wordBindings [] ∧ f.returns=Inv32Internal.wordBindings ["_ret0"] ∧
    f.body=getterShape.value := Inv32Internal.linkedOfCheck _ _ _ _ _ (by native_decide)
end Trading38.Initializer
