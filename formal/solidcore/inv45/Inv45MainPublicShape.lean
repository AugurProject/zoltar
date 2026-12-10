import Inv45StorageArguments
import Inv45MainScalarProved
import Inv45MainClassifierCall
open SolidCore.Solidity.Source
namespace Inv45.MainPublic
open Public

def getter? := model.core.findFunctionByName? "getAnswerOptionName"
theorem getterPresent : getter?.isSome := by native_decide
def getter := getter?.get getterPresent
end Inv45.MainPublic

open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv45.MainPublic
open Bytes

def labelsP : Pattern Expr where
  value := .storageRead .element "outcomeLabels" [.var "questionId"]
  test | .storageRead .element "outcomeLabels" [.var "questionId"] => true | _ => false
  sound s h := by split at h <;> simp_all

def labelCountP : Pattern Expr where
  value := .castOp .uintCleanup 256 Public.lengthExpr
  test | .castOp .uintCleanup 256 (.length (.storageRead .element "outcomeLabels" [.var "questionId"])) => true
       | _ => false
  sound s h := by split at h <;> simp_all [Public.lengthExpr]

def invalidP := ret (Decimal.bytesLiteral [73,110,118,97,108,105,100])
def malformedP := ret (Decimal.bytesLiteral [77,97,108,102,111,114,109,101,100])
def categorical := block [Stmt_ifElse (Expr_binary BinaryOp_eq (wvar "answer") (num 0)) invalidP Stmt_skip,
  Stmt_ifElse (Expr_binary BinaryOp_gt (wvar "answer") (wvar "labelCount")) malformedP
    (ret (index labelsP (MulDiv.twice (Expr_binary BinaryOp_sub (wvar "answer") (num 1)))))]
def classifyTargets := ["_ret__classifyScalarAnswer_0","_ret__classifyScalarAnswer_1","_ret__classifyScalarAnswer_2"]
def boolDecl (name : String) := Stmt_varDecl Ty_bool (lit name) Option_none
def classifierCall := Stmt_captureReturn (seq (classifyTargets.map lit))
  (Stmt_internalCall (seq (classifyTargets.map lit)) (lit MainClassifier.key) (seq [varP "_ic_arg_0",varP "_ic_arg_1"]))
def classifySteps := [boolDecl "malformed",boolDecl "invalid",decl "secondPart" Option_none,
  Add.fromVar "_ic_arg_0" (wvar "questionId"),Add.fromVar "_ic_arg_1" (wvar "answer"),
  boolDecl "_ret__classifyScalarAnswer_0",boolDecl "_ret__classifyScalarAnswer_1",decl "_ret__classifyScalarAnswer_2" Option_none,
  classifierCall,assign "malformed" (varP "_ret__classifyScalarAnswer_0"),
  assign "invalid" (varP "_ret__classifyScalarAnswer_1"),assign "secondPart" (varP "_ret__classifyScalarAnswer_2"),
  Stmt_ifElse (varP "malformed") malformedP Stmt_skip,Stmt_ifElse (varP "invalid") invalidP Stmt_skip]

def aliasQuestion : Pattern Stmt where
  value := .storageAliasPath "question" "questions" [.var "questionId"]
  test | .storageAliasPath "question" "questions" [.var "questionId"] => true | _ => false
  sound s h := by split at h <;> simp_all

def questionMemberP (i : Nat) := index (varP "question") (num i)
abbrev scalarSlot := "_ret___library_ScalarOutcomes_getScalarOutcomeName_0"
def scalarJoinSteps := [Add.fromVar "_ic_arg_0" (wvar "secondPart"),
  Decimal.mem "_ic_arg_1" (Option_some (questionMemberP 7)),
  Add.fromVar "_ic_arg_2" (clean (questionMemberP 4)),
  Scalar.sint "_ic_arg_3" (Option_some (Shapes.signedCast (questionMemberP 5))),
  Scalar.sint "_ic_arg_4" (Option_some (Shapes.signedCast (questionMemberP 6))),
  Format.blank scalarSlot,Format.callBytes scalarSlot MainScalar.key ["_ic_arg_0","_ic_arg_1","_ic_arg_2","_ic_arg_3","_ic_arg_4"],
  assign Format.temp0 (varP scalarSlot)]
def scalarJoin := block scalarJoinSteps
def steps := [decl "labelCount" (Option_some labelCountP),
  Stmt_ifElse (Scalar.neZero (wvar "labelCount")) categorical Stmt_skip]++classifySteps++
  [aliasQuestion,Format.blank Format.temp0,scalarJoin,ret (varP Format.temp0)]
def body := block [param "questionId",param "answer",Decimal.initRet,block steps]
theorem source : getter.body=body.value := body.sound _ (by native_decide)
end Inv45.MainPublic
