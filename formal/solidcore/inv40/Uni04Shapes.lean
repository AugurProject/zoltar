import Uni04Models
import Uni04Encoding
import Inv03Bodies
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Uni04

abbrev helperKey := "__internal___library_UniverseIds_child(uint248,uint256)#[SolidCore.Solidity.Ty.uint 248, SolidCore.Solidity.Ty.uint 256]"
abbrev digest := "#digest441"
abbrev tmp := "_sol_hoist_0"
abbrev retName := "_ret___library_UniverseIds_child_0"
def u248 (name : String) := Expr_castOp CastKind_uintCleanup (lit 248) (varP name)
def cast (bits : Nat) := Expr_castOp CastKind_uintCast (lit bits)

def pair : Pattern Source.Expr where
  value := .abiEncode [.uint256,.uint256] [.var "universeId",.var "outcomeIndex"]
  test
    | .encode .plain none [] [.uint256,.uint256] [a,b] =>
      (varP "universeId").test a && (varP "outcomeIndex").test b
    | _ => false
  sound s h := by
    split at h
    next a b =>
      simp only [Bool.and_eq_true] at h
      have ha := (varP "universeId").sound a h.1
      have hb := (varP "outcomeIndex").sound b h.2
      subst a;subst b;rfl
    · contradiction

def hash (p : Pattern Source.Expr) : Pattern Source.Expr where
  value := .keccak256 p.value
  test | .keccak256 e => p.test e | _ => false
  sound s h := by
    split at h
    next e => exact congrArg Source.Expr.keccak256 (p.sound e h)
    · contradiction

def bytes32 : Pattern Source.Ty :=
  ⟨.fixedBytes 32,fun | .fixedBytes 32 => true | _ => false,by intro v h;split at h <;> simp_all⟩

def librarySteps := [Stmt_varDecl bytes32 (lit digest) (Option_some (hash pair)),
  ret (cast 248 (clean (cast 256 (varP digest))))]
def libraryBody := block [assign "universeId" (u248 "universeId"),param "outcomeIndex",Stmt_skip,
  block [block librarySteps]]

def callCaptured :=
  let targets := seq [lit retName]
  Stmt_captureReturn targets (Stmt_internalCall targets (lit helperKey) (seq [varP "_ic_arg_0",varP "_ic_arg_1"]))
def helperCall := block [decl "_ic_arg_0" (Option_some (u248 "universeId")),
  decl "_ic_arg_1" (Option_some (wvar "outcomeIndex")),decl retName Option_none,
  callCaptured,assign tmp (varP retName)]
def getterBody := block [assign "universeId" (u248 "universeId"),param "outcomeIndex",Stmt_skip,
  block [decl tmp Option_none,helperCall,ret (cast 248 (cast 248 (u248 tmp)))]]

def helper? := model.core.table.lookup? helperKey
theorem helperPresent : helper?.isSome := by native_decide
def helper := helper?.get helperPresent
theorem helperSource : helper.body=libraryBody.value := libraryBody.sound _ (by native_decide)

def getter? := model.core.findFunctionByName? "getChildUniverseId"
theorem getterPresent : getter?.isSome := by native_decide
def getter := getter?.get getterPresent
theorem publicSource : getter.body=getterBody.value := getterBody.sound _ (by native_decide)

end Uni04
