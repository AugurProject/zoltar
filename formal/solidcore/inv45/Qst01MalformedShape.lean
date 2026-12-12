import Qst01ReservedCall
import Qst01ClassifierNonInvalidCall
import Inv45MainPublicReturnCall
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv45.MalformedPublic
open Public MainPublic
def fn? := model.core.findFunctionByName? "isMalformedAnswerOption"
theorem present : fn?.isSome := by native_decide
def fn := fn?.get present
def classifySteps := [Add.fromVar "_ic_arg_0" (wvar "questionId"),
  Add.fromVar "_ic_arg_1" (wvar "answer"),boolDecl "_ret__classifyScalarAnswer_0",
  boolDecl "_ret__classifyScalarAnswer_1",decl "_ret__classifyScalarAnswer_2" Option_none,
  classifierCall,assign "malformed" (varP "_ret__classifyScalarAnswer_0")]
def categorical := Stmt_returnValues (seq [Expr_binary BinaryOp_gt (wvar "answer") (wvar "labelCount")])
def steps := [decl "labelCount" (Option_some labelCountP),
  Stmt_ifElse (Scalar.neZero (wvar "labelCount")) categorical Stmt_skip,block classifySteps]
def body := block [param "questionId",param "answer",Stmt_skip,block steps]
theorem source : fn.body=body.value := body.sound _ (by native_decide)
private def metadataCheck (f : FunctionDef) : Bool :=
  f.name=="isMalformedAnswerOption" && f.selector?==some 0x29d637e6 && !f.payable &&
  match f.params,f.returns with
  | [⟨"questionId",.uint256,false⟩,⟨"answer",.uint256,false⟩],[⟨"malformed",.bool,false⟩] => true
  | _,_ => false

theorem metadata : fn.name="isMalformedAnswerOption" ∧ fn.selector?=some 0x29d637e6 ∧ fn.payable=false ∧
    fn.params=[⟨"questionId",.uint256,false⟩,⟨"answer",.uint256,false⟩] ∧
    fn.returns=[⟨"malformed",.bool,false⟩] := by
  have h : metadataCheck fn=true := by native_decide
  unfold metadataCheck at h
  simp only [Bool.and_eq_true,beq_iff_eq,Bool.not_eq_true'] at h
  rcases h with ⟨⟨⟨hn,hs⟩,hp⟩,h⟩
  refine ⟨hn,hs,hp,?_⟩
  generalize fn.params=ps at *
  generalize fn.returns=rs at *
  split at h <;> simp_all
#print axioms source
#print axioms metadata
end Inv45.MalformedPublic
