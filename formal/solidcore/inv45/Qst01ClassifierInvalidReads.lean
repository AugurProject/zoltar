import Qst01ClassifierBooleans
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.AllWordClassifier
open MainClassifier

theorem narrowWord {c r e x} (read : Inv40.Reads c r (e : Pattern Source.Expr).value x)
    (small : x<2^120) : Inv40.Reads c r (narrow e).value x := by
  have W : x<R := lt_trans small (by decide)
  have nx : Shared.norm x=x := Nat.mod_eq_of_lt W
  have bound : x<1329227995784915872903807060280344576 := small
  have cleanup : uintCleanup? c.checked 120 (.word x)=.ok (.word x) := by
    simp [uintCleanup?,uintCast?,Value.forceAbiLazy,Value.asStorageWord?,nx,Nat.not_le_of_gt bound,
      Nat.mod_eq_of_lt bound,Bind.bind,Except.bind]
  intro fuel enough
  change e.value.orderFuel+1≤fuel at enough
  cases fuel with
  | zero => omega
  | succ fuel =>
    rw [show (narrow e).value=Source.Expr.castOp .uintCleanup 120 e.value from rfl,Expr.evalFuel,
      read fuel (by omega)]
    simp only [Inv08.Authority.bindPure,Inv08.Authority.liftPure,cleanup]

def invalidMalformedValue (a : Nat) := if firstPart a=0 ∧ secondPart a=0 then 0 else 1

theorem invalidDifferenceWord (c : Context) (r : Runtime) (name : String) (x : Nat)
    (small : x<2^120) (look : r.lookupLocal? name=some (.word x)) :
    Inv40.Reads c r (invalidDifference name).value (if x=0 then 0 else 1) := by
  have lhs := narrowWord (e:=varP name) (Inv08.localReads c r name x look) small
  have rhs := Inv08.Authority.castBits (Inv08.Authority.literal c r 0 (by decide)) 120
    (by decide) (by decide) (by decide)
  exact Inv08.ReleaseQuote.binary lhs rhs .ne (by intro h;cases h) (by intro h;cases h)
    (neWords c.checked x 0 (lt_trans small (by decide)) (by decide))

theorem invalidBoolWord (c : Context) (r : Runtime) (a : Nat)
    (first : r.lookupLocal? "firstPart"=some (.word (firstPart a)))
    (second : r.lookupLocal? "secondPart"=some (.word (secondPart a))) :
    Inv40.Reads c r (Expr_binary BinaryOp_boolOr
      (invalidDifference "firstPart") (invalidDifference "secondPart")).value (invalidMalformedValue a) := by
  have F : firstPart a<2^120 := Nat.mod_lt _ (by decide)
  have S : secondPart a<2^120 := Nat.mod_lt _ (by decide)
  have left := invalidDifferenceWord c r "firstPart" (firstPart a) F first
  have right := invalidDifferenceWord c r "secondPart" (secondPart a) S second
  have result := boolOrRead left right (by split <;> decide) (by split <;> decide)
  have value : (if wordTruthy (if firstPart a=0 then 0 else 1) then 1
      else boolWord (wordTruthy (if secondPart a=0 then 0 else 1)))=invalidMalformedValue a := by
    by_cases both : firstPart a=0 ∧ secondPart a=0
    · rw [invalidMalformedValue,ite_eq_left both]
      rcases both with ⟨f,s⟩
      rw [ite_eq_left f,ite_eq_left s]
      rfl
    · rw [invalidMalformedValue,ite_eq_right both]
      by_cases f : firstPart a=0
      · have s : secondPart a≠0 := by intro s;exact both ⟨f,s⟩
        rw [ite_eq_left f,ite_eq_right s]
        rfl
      · rw [ite_eq_right f]
        rfl
  rw [value] at result
  exact result

theorem invalidReturnExecution (fuel : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (a : Nat)
    (first : r.lookupLocal? "firstPart"=some (.word (firstPart a)))
    (second : r.lookupLocal? "secondPart"=some (.word (secondPart a))) :
    Stmt.eval (fuel+1) t c r invalidReturn.value=
      pure (.returned r [.word (invalidMalformedValue a),.word 1,.word (secondPart a)]) := by
  let e := (Expr_binary BinaryOp_boolOr (invalidDifference "firstPart") (invalidDifference "secondPart")).value
  let z := (narrow (varP "secondPart")).value
  have left : Expr.eval c r e=pure (.word (invalidMalformedValue a),r) := by
    change Expr.evalFuel (e.orderFuel+1) c r e=_
    exact invalidBoolWord c r a first second _ (Nat.le_succ _)
  have last : Expr.eval c r z=pure (.word (secondPart a),r) := by
    change Expr.evalFuel (z.orderFuel+1) c r z=_
    exact narrowWord (e:=varP "secondPart") (Inv08.localReads c r "secondPart" (secondPart a) second)
      (Nat.mod_lt _ (by decide)) _ (Nat.le_succ _)
  have one : Expr.eval c r (.word 1)=pure (.word 1,r) := rfl
  have lret : Expr.evalReturnValue c r e=pure (.word (invalidMalformedValue a),r) := left
  have oret : Expr.evalReturnValue c r (.word 1)=pure (.word 1,r) := one
  have zret : Expr.evalReturnValue c r z=pure (.word (secondPart a),r) := last
  have values : Expr.evalReturnList c r [e,.word 1,z]=
      pure ([.word (invalidMalformedValue a),.word 1,.word (secondPart a)],r) := by
    change Expr.evalReturnListFuel (_+1+1+1+1) c r _=_
    simp only [Expr.evalReturnListFuel,lret,oret,zret,Inv08.Authority.bindPure]
  change Stmt.eval _ _ _ _ (.returnValues [e,.word 1,z])=_
  rw [Stmt.eval]
  dsimp only
  rw [values]
  rfl
#print axioms invalidReturnExecution
end Inv45.AllWordClassifier
