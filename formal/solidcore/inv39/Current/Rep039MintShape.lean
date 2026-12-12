import Inv39MotionCall
import Inv39GetterBinding
import Inv39Authority
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Rep039.Mint
abbrev model := Inv39.model

def authority : Pattern Stmt := ⟨.requireStmt (.binary .eq .caller (.immutable "zoltar")) (some "ReputationToken caller must be the Zoltar contract"),
  fun | .requireStmt (.binary .eq .caller (.immutable "zoltar")) (some "ReputationToken caller must be the Zoltar contract") => true | _ => false,
  by intro x h;split at h <;> simp_all⟩
def go := block [Stmt_varDecl Inv39.Motion.addressTy (lit "_ic_arg_0") (Option_some (varP "account")),
  decl "_ic_arg_1" (Option_some (wvar "valueAttoRep")),
  Stmt_captureReturn List_nil (Stmt_internalCall List_nil (lit (Inv39.Motion.key .mint)) (seq [varP "_ic_arg_0",varP "_ic_arg_1"]))]
abbrev supplyRet := "_ret_totalSupply_0"
abbrev tmp := "_sol_hoist_0"
def fetch := block [decl supplyRet Option_none,
  Stmt_captureReturn (seq [lit supplyRet]) (Stmt_internalCall (seq [lit supplyRet]) (lit "__internal_totalSupply()#[]") List_nil),
  assign tmp (varP supplyRet)]
def mintGuard := block [decl tmp Option_none,fetch,decl "#view1434" (Option_some (wvar tmp)),
  decl "#operand1435" (Option_some (wvar "valueAttoRep")),
  decl "#operand1436" (Option_some (Inv03.Bodies.clean (Inv03.Bodies.clean (Expr_binary BinaryOp_add (wvar "#view1434") (wvar "#operand1435"))))),
  decl "#operand1437" (Option_some (Inv03.Bodies.clean (Inv39.Getter.ref "totalTheoreticalSupplyAttoRep"))),
  Stmt_requireStmt (Expr_binary BinaryOp_le (wvar "#operand1436") (wvar "#operand1437")) (Option_some (lit "Mint exceeds theoretical supply"))]
def effects := block [mintGuard,go]
def shape := block [Stmt_skip,param "valueAttoRep",block [block [authority,Stmt_captureReturn List_nil effects]]]
def func := model.core.findFunctionByName? "mint"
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
end Rep039.Mint
