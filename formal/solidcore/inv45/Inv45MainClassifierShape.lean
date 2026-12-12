import Inv45StorageArguments
import Inv45MainScalarProved
import Inv45Answer
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.MainClassifier
set_option maxHeartbeats 4000000
def band := Expr_binary BinaryOp_bitAnd
def sub := Expr_binary BinaryOp_sub
def shl := Expr_binary (⟨.shl,(fun | .shl=>true | _=>false),by intro v h;cases v <;> simp_all⟩)
def twice := MulDiv.twice
def mask := twice (Add.uintConvert (shl (twice (sub (num 32768) (num 1))) (num 240)))
def reservedExpr := Expr_binary (⟨.ne,(fun | .ne=>true | _=>false),by intro v h;cases v <;> simp_all⟩)
  (clean (band (wvar "answer") (Expr_ternary (num 1) mask mask))) (num 0)
theorem andValue (check : Bool) (x y : Nat) (X : x<R) (Y : y<R) :
    BinaryOp.apply check .bitAnd (.word x) (.word y)=.ok (.word (x &&& y)) := by
  have h := Inv32WideWords.andWord (bv x) (bv y)
  simp only [BitVec.toNat_and,Inv32WideAdapters.toNat _ X,Inv32WideAdapters.toNat _ Y] at h
  cases check <;> exact h
set_option maxRecDepth 4096 in
set_option maxHeartbeats 2000000 in
theorem maskRead (c : Context) (r : Runtime) : Inv40.Reads c r (Expr_ternary (num 1) mask mask).value ((2^15-1) <<< 240) := by
  intro fuel enough
  change 22≤fuel at enough
  obtain ⟨n,E⟩ := Nat.exists_eq_add_of_le enough
  rw [Nat.add_comm] at E
  subst fuel
  cases C : c.checked <;>
    simp [Expr_ternary,mask,twice,MulDiv.twice,Add.uintConvert,shl,sub,num,clean,Expr_binary,Expr_castOp,Expr_word,CastKind_uintCleanup,CastKind_uintCast,BinaryOp_sub,lit,
      Expr.evalFuel,BinaryOp.apply,BinaryOp.applyWord,
      Value.forceAbiLazy,Value.asStorageWord?,uintCleanup?,uintCast?,Bind.bind,Except.bind,C]
    <;> rfl

theorem reservedRead (c : Context) (r : Runtime) (n k : Nat) (N : n<Answer.radix) (valid : k≤n)
    (input : r.lookupLocal? "answer"=some (.word (Answer.encode n k))) :
    Inv40.Reads c r reservedExpr.value 0 := by
  have E := Answer.fit n k N valid
  have maskFit : (2^15-1) <<< 240 < R := by decide
  have bits := Inv08.ReleaseQuote.binary (MulDiv.wordVar c r "answer" (Answer.encode n k) E input) (maskRead c r)
    .bitAnd (by intro h;cases h) (by intro h;cases h) (andValue c.checked _ _ E maskFit)
  rw [Answer.reserved n k N valid] at bits
  have cleanBits := Inv08.ReleaseQuote.readClean bits (by decide : 0<R)
  exact Inv08.ReleaseQuote.binary cleanBits (Inv08.Authority.literal c r 0 (by decide)) .ne
    (by intro h;cases h) (by intro h;cases h) rfl

def shr := Expr_binary (⟨.shr,(fun | .shr=>true | _=>false),by intro v h;cases v <;> simp_all⟩)
def cast120 (e : Pattern Source.Expr) := Expr_castOp CastKind_uintCast (lit 120) e
def narrow (e : Pattern Source.Expr) := Expr_castOp CastKind_uintCleanup (lit 120) e
def flag := Expr_binary BinaryOp_eq (clean (shr (varP "answer") (num 255))) (num 0)
def firstP := cast120 (clean (shr (varP "answer") (num 120)))
def secondP := cast120 (wvar "answer")
-- Solidity's explicit uint120 zero cast is retained in the invalid branch.
def invalidDifference (name : String) := Expr_binary (⟨.ne,(fun | .ne=>true | _=>false),by intro v h;cases v <;> simp_all⟩)
  (narrow (varP name)) (cast120 (num 0))
def invalidReturn := Stmt_returnValues (seq [Expr_binary BinaryOp_boolOr
  (invalidDifference "firstPart") (invalidDifference "secondPart"),num 1,narrow (varP "secondPart")])
def ticksP : Pattern Source.Expr where
  value := .castOp .uintCleanup 256 (Public.getterMember 4)
  test | .castOp .uintCleanup 256 (.index (.storageRead .element "questions" [.var "questionId"]) (.word 4)) => true
       | _ => false
  sound s h := by split at h <;> simp_all [Public.getterMember]
def sumP := twice (Expr_binary BinaryOp_add (clean (Add.uintConvert (varP "firstPart"))) (wvar "secondPart"))
def malformedP := Expr_binary BinaryOp_boolOr (Expr_binary BinaryOp_eq (wvar "numTicks") (num 0))
  (Expr_binary (⟨.ne,(fun | .ne=>true | _=>false),by intro v h;cases v <;> simp_all⟩) sumP (wvar "numTicks"))
def steps := [Stmt_ifElse reservedExpr (Stmt_returnValues (seq [num 1,num 0,num 0])) Stmt_skip,
  assign "invalid" flag,decl "firstPart" (Option_some firstP),assign "secondPart" secondP,
  Stmt_ifElse (varP "invalid") invalidReturn Stmt_skip,decl "numTicks" (Option_some ticksP),assign "malformed" malformedP]
def body := block [param "questionId",param "answer",Stmt_skip,Stmt_skip,Stmt_skip,block steps]
abbrev key := "__internal__classifyScalarAnswer(uint256,uint256)#[SolidCore.Solidity.Ty.uint 256, SolidCore.Solidity.Ty.uint 256]"
def fn? := model.core.table.lookup? key
theorem present : fn?.isSome := by native_decide
def fn := fn?.get present
theorem source : fn.body=body.value := body.sound _ (by native_decide)
end Inv45.MainClassifier
