import Inv39MotionCall
import Inv39GetterBinding
import Inv39Authority
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Rep039.Burn
abbrev model := Inv39.model

def authority : Pattern Stmt := ⟨.requireStmt (.binary .eq .caller (.immutable "zoltar")) (some "ReputationToken caller must be the Zoltar contract"),
  fun | .requireStmt (.binary .eq .caller (.immutable "zoltar")) (some "ReputationToken caller must be the Zoltar contract") => true | _ => false,
  by intro x h;split at h <;> simp_all⟩
def go := block [Stmt_varDecl Inv39.Motion.addressTy (lit "_ic_arg_0") (Option_some (varP "account")),
  decl "_ic_arg_1" (Option_some (wvar "valueAttoRep")),
  Stmt_captureReturn List_nil (Stmt_internalCall List_nil (lit (Inv39.Motion.key .burn)) (seq [varP "_ic_arg_0",varP "_ic_arg_1"]))]
def logged : Pattern Stmt := ⟨.emitEvent "Burn" [.var "account",.var "valueAttoRep",.storageRead .load "totalTheoreticalSupplyAttoRep" []],
  fun | .emitEvent "Burn" [.var "account",.var "valueAttoRep",.storageRead .load "totalTheoreticalSupplyAttoRep" []] => true | _ => false,
  by intro x h;split at h <;> simp_all⟩
def cost := Stmt_exprStmt (Inv39.supplyOp BinaryOp_sub Inv39.theoretical.name "valueAttoRep")
def effects := block [go,cost,logged]
def shape := block [Stmt_skip,param "valueAttoRep",block [block [authority,Stmt_captureReturn List_nil effects]]]
def func := model.core.findFunctionByName? "burn"
private def metaOk (f : FunctionDef) := match f.params,f.returns with
  | [⟨"account",.address,false⟩,⟨"valueAttoRep",.uint256,false⟩],[] => true | _,_ => false
private def bodyOk := (func.map fun f => metaOk f && shape.test f.body)==some true
private theorem checked : bodyOk=true := by native_decide

theorem linked : ∃ f,func=some f ∧ f.params=[⟨"account",.address,false⟩,⟨"valueAttoRep",.uint256,false⟩] ∧
    f.returns=[] ∧ f.body=shape.value := by
  have found := beq_iff_eq.mp checked
  cases present : func with
  | none => simp [present] at found
  | some f =>
    simp only [present,Option.map_some,Option.some.injEq,Bool.and_eq_true] at found
    obtain ⟨metadata,body⟩ := found
    refine ⟨f,rfl,?_,?_,shape.sound _ body⟩ <;> unfold metaOk at metadata <;> split at metadata <;> simp_all

#print axioms linked
end Rep039.Burn
