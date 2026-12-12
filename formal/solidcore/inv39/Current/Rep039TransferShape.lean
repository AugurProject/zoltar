import Rep039MintShape
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Rep039.Transfer
open Inv39
def address (s : String) := Stmt_varDecl Motion.addressTy (lit s)
def go := block [address "_ic_arg_0" (Option_some (varP "owner")),address "_ic_arg_1" (Option_some (varP "to")),
  decl "_ic_arg_2" (Option_some (wvar "value")),
  Stmt_captureReturn List_nil (Stmt_internalCall List_nil (lit (Motion.key .transfer)) (seq [varP "_ic_arg_0",varP "_ic_arg_1",varP "_ic_arg_2"]))]
def caller : Pattern Expr := ⟨.caller,fun | .caller => true | _ => false,by intro x h;split at h <;> simp_all⟩
def shape := block [Stmt_skip,param "value",Stmt_skip,block [address "owner" (Option_some caller),go,ret (num 1)]]
private def isPublic (f : FunctionDef) : Bool := match f.params,f.returns with
  | [⟨"to",.address,false⟩,⟨"value",.uint256,false⟩],[⟨"_ret0",.bool,false⟩] => true | _,_ => false
private def checked := ((model.core.findFunctionByName? "transfer").map fun f => isPublic f && shape.test f.body)==some true
private theorem verified : checked=true := by native_decide
private theorem certify {α} (o : Option α) (m : α → Bool) (p : Pattern Stmt) (body : α → Stmt)
    (h : (o.map fun f => m f && p.test (body f))=some true) : ∃ f, o=some f ∧ m f ∧ body f=p.value := by
  cases o with
  | none => contradiction
  | some f =>
    simp only [Option.map_some,Option.some.injEq,Bool.and_eq_true] at h
    exact ⟨f,rfl,h.1,p.sound _ h.2⟩
theorem publicLink : ∃ f, model.core.findFunctionByName? "transfer"=some f ∧ f.params=[⟨"to",.address,false⟩,⟨"value",.uint256,false⟩] ∧
    f.returns=[⟨"_ret0",.bool,false⟩] ∧ f.body=shape.value := by
  have h := beq_iff_eq.mp verified
  obtain ⟨f,found,m,b⟩ := certify _ _ _ _ h
  refine ⟨f,found,?_,?_,b⟩ <;> unfold isPublic at m <;> split at m <;> simp_all
end Rep039.Transfer
