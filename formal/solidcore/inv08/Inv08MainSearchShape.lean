import Inv08Model
import Inv08Middle
import Inv08ExpiryPatterns
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv08.MainExpiry
open Expiry

def indexP (base idx : Pattern Expr) : Pattern Expr where
  value := .index base.value idx.value
  test | .index b i => base.test b && idx.test i | _ => false
  sound s h := by
    split at h
    next b i => simp only [Bool.and_eq_true] at h;rw [base.sound _ h.1,idx.sound _ h.2]
    next => contradiction

def memberP (i : Nat) := indexP (varP "schedule") (num i)
def endField (name : String) := indexP (indexP (memberP 5) (varP name)) (num 0)
def logicalNot : Pattern UnaryOp :=
  ⟨.logicalNot,fun | .logicalNot=>true | _=>false,by intro s h;cases s <;> simp_all⟩
def atEnd (label index : String) := typed label (clean48 (endField index))
def upperTest := block [
  Stmt_varDecl Ty_bool (lit "#cond907") (Option_some (Expr_binary BinaryOp_eq (w48 "high") (uint48 (num 0)))),
  Stmt_ifElse (Expr_unary logicalNot (varP "#cond907"))
    (block [atEnd "#read904" "high",assign "#cond907" (Expr_binary BinaryOp_le (w48 "#read904") (w48 "timestamp"))]) Stmt_skip,
  Stmt_ifElse (varP "#cond907") (ret (w48 "high")) Stmt_skip]
def lowerInit := typed "low" (twice (Expr_binary BinaryOp_add (clean48 (memberP 2)) (uint48 (num 1))))
def lowerTest := block [atEnd "#read922" "low",Stmt_ifElse (Expr_binary BinaryOp_gt (w48 "#read922") (w48 "timestamp"))
  (ret (clean48 (memberP 2))) Stmt_skip]
def guard := Expr_binary BinaryOp_lt (w48 "low") (w48 "high")
def past := Expr_binary BinaryOp_le (w48 "#read949") (w48 "timestamp")
def decrement := twice (Expr_binary BinaryOp_sub (w48 "middle") (uint48 (num 1)))
def update := Stmt_ifElse past (assign "low" (w48 "middle")) (assign "high" decrement)
def iteration := block [typed "middle" midpoint,block [atEnd "#read949" "middle",update]]
def whileLoop := Stmt_whileLoop guard iteration
def body := block [Stmt_skip,assign "timestamp" (w48 "timestamp"),Stmt_skip,block [
  typed "high" (clean48 (memberP 1)),upperTest,lowerInit,lowerTest,whileLoop,ret (w48 "low")]]
abbrev key := "__internal__expired(?)#[SolidCore.Solidity.Ty.struct\n   { segments := [\"SecurityPoolCapitalFeeStreams\", \"Schedule\"] }\n   [SolidCore.Solidity.Ty.uint 48,\n    SolidCore.Solidity.Ty.uint 48,\n    SolidCore.Solidity.Ty.uint 48,\n    SolidCore.Solidity.Ty.uint 256,\n    SolidCore.Solidity.Ty.uint 256,\n    SolidCore.Solidity.Ty.mapping\n      (SolidCore.Solidity.Ty.uint 48)\n      (SolidCore.Solidity.Ty.struct\n        { segments := [\"SecurityPoolCapitalFeeStreams\", \"Expiry\"] }\n        [SolidCore.Solidity.Ty.uint 48, SolidCore.Solidity.Ty.uint 256, SolidCore.Solidity.Ty.uint 256])],\n SolidCore.Solidity.Ty.uint 48]"
def fn? := model.core.table.lookup? key
theorem present : fn?.isSome := by native_decide
def fn := fn?.get present
theorem source : fn.body=body.value := body.sound _ (by native_decide)

def loopMidpoint : Option Expr := do
  let .block [_,_,_,.block stmts] := fn.body | none
  let some (.whileLoop _ (.block (.varDecl .uint256 "middle" (some expr) :: _))) := stmts[stmts.length-2]? | none
  return expr

theorem boundToSolidity : loopMidpoint=some midpoint.value := (Option_some midpoint).sound _ (by native_decide)

theorem midpointEvaluates (c : Context) (r : Runtime) (lo hi : Nat) (checked : c.checked=true)
    (positive : 0<lo) (ordered : lo<hi) (fit : hi<2^48)
    (L : Inv32Actions.locals r "low"=some lo) (H : Inv32Actions.locals r "high"=some hi) :
    ∃ term, loopMidpoint=some term ∧ term.eval c r=pure (.word (Inv08.middle lo hi),r) := by
  refine ⟨formula.core,by rw [boundToSolidity,Expiry.shape],Inv32Actions.evalFormula formula _ _ _ (by decide) ?_⟩
  rw [checked]
  exact computes _ _ _ positive ordered fit L H

#print axioms midpointEvaluates
end Inv08.MainExpiry
