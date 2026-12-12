import Uni04Shapes
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Uni02
private def neOp : Pattern BinaryOp :=
  ⟨.ne,fun | .ne=>true | _=>false,by intro v h;split at h <;> simp_all⟩
private def addressTy : Pattern Ty :=
  ⟨.address,fun | .address=>true | _=>false,by intro v h;split at h <;> simp_all⟩
def universeAlias : Pattern Stmt :=
  ⟨.storageAliasPath "universe" "universes" [.var "universeId"],
    fun | .storageAliasPath "universe" "universes" [.var "universeId"]=>true | _=>false,
    by intro v h;split at h <;> simp_all⟩
def universeWord (field : Nat) : Pattern Expr :=
  ⟨.index (.var "universe") (.word field),
    fun | .index (.var "universe") (.word i)=>i==field | _=>false,
    by intro v h;split at h <;> simp_all⟩
def forkGuard := Stmt_requireStmt (Expr_binary BinaryOp_eq (clean (universeWord 0)) (num 0))
  (Option_some (lit "Universe already forked"))
def tokenGuard := block [Stmt_varDecl addressTy (lit "#read3280") (Option_some (universeWord 3)),
  Stmt_requireStmt (Expr_binary neOp (varP "#read3280") (num 0)) (Option_some (lit "Unknown universe"))]
def fn? := Uni04.model.core.findFunctionByName? "forkUniverse"
private theorem present : fn?.isSome := by native_decide
def fn := fn?.get present
private def prefixCheck (body : Stmt) : Bool :=
  match body with
  | .block [a,b,c,.block (d::e::f::_)] =>
    (assign "universeId" (Uni04.u248 "universeId")).test a &&
    (param "questionId").test b && (param "maximumThresholdAttoRep").test c &&
    universeAlias.test d && forkGuard.test e && tokenGuard.test f
  | _ => false
/-- The current production body contains both registration guards before any question call. -/
theorem sourcePrefix : ∃ rest,fn.body=.block [
    (assign "universeId" (Uni04.u248 "universeId")).value,(param "questionId").value,
    (param "maximumThresholdAttoRep").value,.block (universeAlias.value::forkGuard.value::tokenGuard.value::rest)] := by
  have h : prefixCheck fn.body=true := by native_decide
  generalize fn.body=s at *
  unfold prefixCheck at h
  split at h
  next a b c d e f rest =>
    simp only [Bool.and_eq_true] at h
    rcases h with ⟨⟨⟨⟨⟨ha,hb⟩,hc⟩,hd⟩,he⟩,hf⟩
    have aa := (assign "universeId" (Uni04.u248 "universeId")).sound a ha
    have bb := (param "questionId").sound b hb
    have cc := (param "maximumThresholdAttoRep").sound c hc
    have dd := universeAlias.sound d hd
    have ee := forkGuard.sound e he
    have ff := tokenGuard.sound f hf
    subst a;subst b;subst c;subst d;subst e;subst f
    exact ⟨rest,rfl⟩
  · contradiction
end Uni02
