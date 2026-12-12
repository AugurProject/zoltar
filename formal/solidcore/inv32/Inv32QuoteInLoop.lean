import Inv32MainWords
import Inv32Loop
/-! One iteration of the binary search in main's generated `quoteExactInput`, and the whole loop:
it converges on the largest `q < y` that `_canBuy` accepts. -/
open SolidCore.Solidity.Source Inv32Division Inv32Scalar Inv32Product Inv32QuoteExpr Inv32NewtonBody
  Inv32WideWords Inv32Actions Inv32FloorStart Inv32QuoteInShape Inv32MainWords
namespace Inv32QuoteInLoop

def FI (x y g f o : Nat) : Frame :=
  [("reserveIn",.word x),("reserveOut",.word y),("amountIn",.word g),("feeBps",.word f),("amountOut",.word o)]
def base (r : Runtime) (x y g f : Nat) := (r.withFrame (FI x y g f 0)).pushScope
def QS (r : Runtime) (x y g f lo hi : Nat) :=
  (base r x y g f).withFrame [("high",.word hi),("low",.word lo),("maximum",.word MAX),("factor",.word (10000-f))]
def answer (x y g f : Nat) := y*(g*(10000-f))/(10000*x + g*(10000-f))

set_option maxRecDepth 12000
macro "read_q" : tactic => `(tactic|
  simp +zetaDelta [Inv32Actions.locals,localWord,QS,base,FI,hoist,a0,a1,a2,a3,a4,buyRet,floorRet,Runtime.withFrame,
    Runtime.pushScope,Runtime.popScope,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,
    LocalEnv.declare,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])

theorem buys (x y g f q : Nat) (hx : 0<x) (xR : x<R) (yR : y<R) (gR : g<R) (hq : q ≤ y) :
    Inv32MainArith.canBuy R x y g q (10000-f) = true ↔ q ≤ answer x y g f := by
  rw [Inv32MainArith.canBuy_iff R x y g q (10000-f) (by decide) xR yR gR hq (lt_of_le_of_lt (Nat.sub_le _ _) (by decide))]
  exact Inv32MainArith.forwardThreshold x y g (10000-f) q hx

theorem iteration (fuel : Nat) (c : Context) (r : Runtime) (x y g f lo hi : Nat)
    (hx : 0<x) (xR : x<R) (yR : y<R) (gR : g<R) (run : lo<hi) (top : hi<y) (enough : 30 ≤ fuel) :
    ∃ rt', loopBody.eval fuel Inv32Dispatch.model.core.table c (QS r x y g f lo hi) = pure (.normal rt') ∧
      let mid := lo + (hi-lo)/2 + 1
      (mid ≤ answer x y g f ∧ rt' = QS r x y g f mid hi) ∨ (answer x y g f < mid ∧ rt' = QS r x y g f lo (mid-1)) := by
  obtain ⟨n,rfl⟩ := Nat.exists_eq_add_of_le enough
  let t := Inv32Dispatch.model.core.table
  let mid := lo + (hi-lo)/2 + 1
  let fac := 10000-f
  have hiR : hi < R := lt_trans top yR
  have loR : lo < R := lt_trans run hiR
  have midLe : mid ≤ hi := by omega
  have midR : mid < R := lt_of_le_of_lt midLe hiR
  have facR : fac < R := lt_of_le_of_lt (Nat.sub_le _ _) (by decide)
  let Q := QS r x y g f lo hi
  let B1 := Q.pushScope.declareLocal "midpoint" (.word mid)
  have M : midF.run c.checked (locals Q.pushScope) = some mid := by
    have H : (w "high").run c.checked (locals Q.pushScope) = some hi := wordVal _ _ _ _ hiR (by read_q)
    have L : (w "low").run c.checked (locals Q.pushScope) = some lo := wordVal _ _ _ _ loR (by read_q)
    have D := subValue _ _ _ _ hi lo hiR loR (by omega) H L
    have b1 : hi-lo < R := lt_of_le_of_lt (Nat.sub_le _ _) hiR
    have b2 : (hi-lo)/2 < R := lt_of_le_of_lt (Nat.div_le_self _ _) b1
    have b3 : lo + (hi-lo)/2 < R := lt_of_le_of_lt (by omega) hiR
    have V := divVal _ _ _ _ (hi-lo) 2 b1 (by decide) (by decide) D (literalVal _ _ 2 (by decide))
    have A := addVal _ _ _ _ lo ((hi-lo)/2) loR b2 b3 L V
    exact addVal _ _ _ _ _ 1 b3 (by decide) midR A (literalVal _ _ 1 (by decide))
  have DM : Stmt.eval (n+29) t c Q.pushScope midDecl = pure (.normal B1) :=
    Inv32Hoist.declEval _ _ _ _ _ _ _ _ (evalFormula _ _ _ _ (by decide) M) rfl
  let b := Inv32MainArith.canBuy R x y g mid fac
  let C1 := B1.pushScope.declareLocal hoist (.word 0)
  let D0 := C1.pushScope
  let D5 := ((((D0.declareLocal a0 (.word x)).declareLocal a1 (.word y)).declareLocal a2 (.word g)).declareLocal
    a3 (.word mid)).declareLocal a4 (.word fac)
  let D6 := D5.declareLocal buyRet (.word 0)
  let D7 := D5.declareLocal buyRet (.word (boolWord b))
  let D8 := (B1.pushScope.declareLocal hoist (.word (boolWord b))).withFrame
    [(buyRet,.word (boolWord b)),(a4,.word fac),(a3,.word mid),(a2,.word g),(a1,.word y),(a0,.word x)]
  have T0 := Inv32Temps.temp (n+26) t c D0 a0 "reserveIn" x xR (by read_q)
  have T1 := Inv32Temps.temp (n+26) t c (D0.declareLocal a0 (.word x)) a1 "reserveOut" y yR (by read_q)
  have T2 := Inv32Temps.temp (n+26) t c ((D0.declareLocal a0 (.word x)).declareLocal a1 (.word y)) a2 "amountIn" g gR
    (by read_q)
  have T3 := Inv32Temps.temp (n+26) t c (((D0.declareLocal a0 (.word x)).declareLocal a1 (.word y)).declareLocal a2
    (.word g)) a3 "midpoint" mid midR (by read_q)
  have T4 := Inv32Temps.temp (n+26) t c ((((D0.declareLocal a0 (.word x)).declareLocal a1 (.word y)).declareLocal a2
    (.word g)).declareLocal a3 (.word mid)) a4 "factor" fac facR (by read_q)
  have Z := Inv32Hoist.zeroBool (n+26) t c D5 buyRet
  have call := Inv32CanBuyExec.call (n+9) c D6 a0 a1 a2 a3 a4 [buyRet] x y g mid fac xR yR gR (by omega) facR
    (by read_q) (by read_q) (by read_q) (by read_q)
    (by read_q)
  have K := Inv32Hoist.takeReturn (n+26) t c D6 D7 buyRet _ _ _ call (by read_q)
  have CP := Inv32Temps.copy (n+26) t c D7 D8 hoist buyRet 0 (boolWord b) (by read_q)
    (by read_q) (by read_q)
  have callBlock : Stmt.eval (n+28) t c C1 buyCall = pure (.normal D8.popScope) := by
    apply Inv32Hoist.block
    refine (seqStep _ _ _ _ _ _ _ T0).trans ?_
    refine (seqStep _ _ _ _ _ _ _ T1).trans ?_
    refine (seqStep _ _ _ _ _ _ _ T2).trans ?_
    refine (seqStep _ _ _ _ _ _ _ T3).trans ?_
    refine (seqStep _ _ _ _ _ _ _ T4).trans ?_
    refine (seqStep _ _ _ _ _ _ _ Z).trans ?_
    refine (seqStep _ _ _ _ _ _ _ K).trans ?_
    refine (seqStep _ _ _ _ _ _ _ CP).trans ?_
    rw [Stmt.evalList]
  let C2 := D8.popScope
  let C3 := C2.declareLocal "#view3567" (.word (boolWord b))
  have VD : Stmt.eval (n+28) t c C2 (.varDecl .bool "#view3567" (some (.var hoist))) = pure (.normal C3) :=
    Inv32Hoist.declEval _ _ _ _ _ _ _ _ (Inv32Guards.readWord _ _ _ _ _ (by read_q))
      (Inv32Hoist.boolCoerce b)
  have test : Expr.eval c C3 (.var "#view3567") = pure (.word (boolWord b),C3) :=
    Inv32Guards.readWord _ _ _ _ _ (by read_q)
  have spec := buys x y g f mid hx xR yR gR (by omega)
  have finish (lo' hi' : Nat)
      (pick : Stmt.eval (n+28) t c C3 (choose "#view3567") = pure (.normal
        ((((QS r x y g f lo' hi').pushScope.declareLocal "midpoint" (.word mid)).pushScope.declareLocal hoist
          (.word (boolWord b))).declareLocal "#view3567" (.word (boolWord b))))) :
      loopBody.eval (30+n) t c Q = pure (.normal (QS r x y g f lo' hi')) := by
    have dec : Stmt.eval (n+29) t c B1 (decide' "#view3567") = pure (.normal
        (((((QS r x y g f lo' hi').pushScope.declareLocal "midpoint" (.word mid)).pushScope.declareLocal hoist
          (.word (boolWord b))).declareLocal "#view3567" (.word (boolWord b))).popScope)) := by
      unfold decide'
      apply Inv32Hoist.block
      refine (seqStep _ _ _ _ _ _ _ (Inv32Hoist.zeroBool _ _ _ _ _)).trans ?_
      refine (seqStep _ _ _ _ _ _ _ callBlock).trans ?_
      refine (seqStep _ _ _ _ _ _ _ VD).trans ?_
      refine (seqStep _ _ _ _ _ _ _ pick).trans ?_
      rw [Stmt.evalList]
    rw [Nat.add_comm 30 n]
    unfold loopBody
    rw [Inv32Hoist.block _ _ _ _ _ _ ((seqStep _ _ _ _ _ _ _ DM).trans ((seqStep _ _ _ _ _ _ _ dec).trans
      (by rw [Stmt.evalList])))]
    rfl
  by_cases yes : b = true
  · have below : mid ≤ answer x y g f := spec.mp yes
    have up : Stmt.eval (n+27) t c C3 (.assign (.var "low") (w "midpoint").core) = pure (.normal
        ((((QS r x y g f mid hi).pushScope.declareLocal "midpoint" (.word mid)).pushScope.declareLocal hoist
          (.word (boolWord b))).declareLocal "#view3567" (.word (boolWord b)))) :=
      Inv32Assign.scalarCast _ _ _ _ _ _ lo mid _ _ _ (by read_q)
        (evalFormula (w "midpoint") c C3 mid (by decide) (wordVal _ _ _ _ midR (by read_q)))
        (by read_q)
    refine ⟨QS r x y g f mid hi,finish mid hi ?_,Or.inl ⟨below,rfl⟩⟩
    unfold choose; rw [Inv32Blocks.branch _ _ _ _ _ _ _ _ test, ite_eq_left yes]; exact up
  · have above : answer x y g f < mid := by
      have : ¬ mid ≤ answer x y g f := fun h => yes (spec.mpr h)
      omega
    have up : Stmt.eval (n+27) t c C3 (.assign (.var "high") (nonnegativeSub (w "midpoint") (literal 1)).core) =
        pure (.normal ((((QS r x y g f lo (mid-1)).pushScope.declareLocal "midpoint" (.word mid)).pushScope.declareLocal
          hoist (.word (boolWord b))).declareLocal "#view3567" (.word (boolWord b)))) :=
      Inv32Assign.scalarCast _ _ _ _ _ _ hi (mid-1) _ _ _ (by read_q)
        (evalFormula _ c C3 (mid-1) (by decide) (subValue _ _ _ _ mid 1 midR (by decide) (by omega)
          (wordVal _ _ _ _ midR (by read_q)) (literalVal _ _ 1 (by decide))))
        (by read_q)
    refine ⟨QS r x y g f lo (mid-1),finish lo (mid-1) ?_,Or.inr ⟨above,rfl⟩⟩
    unfold choose; rw [Inv32Blocks.branch _ _ _ _ _ _ _ _ test, ite_eq_right yes]; exact up

theorem condition (c : Context) (r : Runtime) (x y g f lo hi : Nat) (loR : lo<R) (hiR : hi<R) :
    (smaller "low" "high").core.eval c (QS r x y g f lo hi) =
      pure (.word (if lo < hi then 1 else 0),QS r x y g f lo hi) := by
  have e := evalFormula (smaller "low" "high") c (QS r x y g f lo hi) _ (by decide)
    (less _ _ _ _ lo hi loR hiR (by read_q) (by read_q))
  rw [e]; by_cases h : lo < hi <;> simp [h,boolWord]

theorem search (n : Nat) (c : Context) (r : Runtime) (x y g f : Nat)
    (hx : 0<x) (hy : 0<y) (xR : x<R) (yR : y<R) (gR : g<R) :
    Stmt.eval (n+288) Inv32Dispatch.model.core.table c (QS r x y g f 0 (y-1)) loop =
      pure (.normal (QS r x y g f (answer x y g f) (answer x y g f))) := by
  have below := Inv32MainArith.forwardBelow x y g (10000-f) hx hy
  obtain ⟨rt,ev,eq,_⟩ := Inv32Loop.binarySearch Inv32Dispatch.model.core.table c (smaller "low" "high").core loopBody
    (fun rt lo hi => rt = QS r x y g f lo hi ∧ hi < y ∧ lo < y) (answer x y g f) (n+30)
    (by
      rintro rt lo hi ⟨rfl,top,bot⟩
      exact condition c r x y g f lo hi (lt_trans bot yR) (lt_trans top yR))
    (by
      rintro rt lo hi fuel ⟨rfl,top,bot⟩ _ _ run enough
      obtain ⟨rt',ev,branch⟩ := iteration fuel c r x y g f lo hi hx xR yR gR run top (by omega)
      refine ⟨rt',ev,?_⟩
      dsimp only at branch ⊢
      rcases branch with ⟨le,e⟩ | ⟨gt,e⟩
      · exact Or.inl ⟨le,e,top,by omega⟩
      · exact Or.inr ⟨gt,e,by omega,bot⟩)
    256 (QS r x y g f 0 (y-1)) 0 (y-1) ⟨rfl,by omega,hy⟩ (Nat.zero_le _) (by unfold answer; omega)
    (lt_of_le_of_lt (Nat.sub_le _ _) (lt_of_le_of_lt (Nat.sub_le _ _) yR))
  unfold loop
  rw [Stmt.eval, ← eq]
  exact ev

end Inv32QuoteInLoop
