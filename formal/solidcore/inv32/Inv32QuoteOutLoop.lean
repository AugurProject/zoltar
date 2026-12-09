import Inv32MainWords
import Inv32QuoteOutShape
import Inv32LowerSearch
/-! One iteration of the lower binary search in main's generated `quoteExactOutput`, and the whole
loop: it converges on the least gross input that `_canBuy` accepts. -/
open SolidCore.Solidity.Source Inv32Division Inv32Scalar Inv32Product Inv32QuoteExpr Inv32NewtonBody
  Inv32WideWords Inv32Actions Inv32FloorStart Inv32QuoteInShape Inv32MainWords
namespace Inv32QuoteOutLoop

def FO (x y t f o : Nat) : Frame :=
  [("reserveIn",.word x),("reserveOut",.word y),("amountOut",.word t),("feeBps",.word f),("amountIn",.word o)]
def base (r : Runtime) (x y t f : Nat) := (r.withFrame (FO x y t f 0)).pushScope
def QS (r : Runtime) (x y t f lo hi : Nat) :=
  (base r x y t f).withFrame [("high",.word hi),("low",.word lo),("maximum",.word MAX),("remaining",.word (y-t)),
    ("factor",.word (10000-f))]
def answer (x y t f : Nat) := Inv32.ceilDiv (Inv32.bps*x*t) ((y-t)*(Inv32.bps-f))

set_option maxRecDepth 12000
macro "read_q" : tactic => `(tactic|
  simp +zetaDelta [Inv32Actions.locals,localWord,QS,base,FO,hoist,a0,a1,a2,a3,a4,buyRet,floorRet,Runtime.withFrame,
    Runtime.pushScope,Runtime.popScope,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,
    LocalEnv.declare,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])

theorem buys (x y t f a : Nat) (xR : x<R) (yR : y<R) (aR : a<R) (ht : t<y) (fb : f<10000) :
    Inv32MainArith.canBuy R x y a t (10000-f) = true ↔ answer x y t f ≤ a := by
  rw [Inv32MainArith.canBuy_iff R x y a t (10000-f) (by decide) xR yR aR (Nat.le_of_lt ht)
    (lt_of_le_of_lt (Nat.sub_le _ _) (by decide))]
  exact Inv32MainArith.inverseThreshold x y t (10000-f) a ht (by omega)

theorem iteration (fuel : Nat) (c : Context) (r : Runtime) (x y q f lo hi : Nat)
    (xR : x<R) (yR : y<R) (qy : q<y) (fb : f<10000) (run : lo<hi) (hiR : hi<R) (enough : 30 ≤ fuel) :
    ∃ rt', Inv32QuoteOutShape.loopBody.eval fuel Inv32Dispatch.model.core.table c (QS r x y q f lo hi) = pure (.normal rt') ∧
      let mid := lo + (hi-lo)/2
      (answer x y q f ≤ mid ∧ rt' = QS r x y q f lo mid) ∨ (mid < answer x y q f ∧ rt' = QS r x y q f (mid+1) hi) := by
  obtain ⟨n,rfl⟩ := Nat.exists_eq_add_of_le enough
  let t := Inv32Dispatch.model.core.table
  let mid := lo + (hi-lo)/2
  have qR : q < R := lt_trans qy yR
  let fac := 10000-f
  have loR : lo < R := lt_trans run hiR
  have midLt : mid < hi := by omega
  have midLe : mid ≤ hi := Nat.le_of_lt midLt
  have midR : mid < R := lt_of_le_of_lt midLe hiR
  have facR : fac < R := lt_of_le_of_lt (Nat.sub_le _ _) (by decide)
  let Q := QS r x y q f lo hi
  let B1 := Q.pushScope.declareLocal "midpoint" (.word mid)
  have M : Inv32QuoteOutShape.midF.run c.checked (locals Q.pushScope) = some mid := by
    have H : (w "high").run c.checked (locals Q.pushScope) = some hi := wordVal _ _ _ _ hiR (by read_q)
    have L : (w "low").run c.checked (locals Q.pushScope) = some lo := wordVal _ _ _ _ loR (by read_q)
    have D := subValue _ _ _ _ hi lo hiR loR (by omega) H L
    have b1 : hi-lo < R := lt_of_le_of_lt (Nat.sub_le _ _) hiR
    have b2 : (hi-lo)/2 < R := lt_of_le_of_lt (Nat.div_le_self _ _) b1
    have b3 : lo + (hi-lo)/2 < R := lt_of_le_of_lt (by omega) hiR
    have V := divVal _ _ _ _ (hi-lo) 2 b1 (by decide) (by decide) D (literalVal _ _ 2 (by decide))
    exact addVal _ _ _ _ lo ((hi-lo)/2) loR b2 b3 L V
  have DM : Stmt.eval (n+29) t c Q.pushScope Inv32QuoteOutShape.midDecl = pure (.normal B1) :=
    Inv32Hoist.declEval _ _ _ _ _ _ _ _ (evalFormula _ _ _ _ (by decide) M) rfl
  let b := Inv32MainArith.canBuy R x y mid q fac
  let C1 := B1.pushScope.declareLocal hoist (.word 0)
  let D0 := C1.pushScope
  let D5 := ((((D0.declareLocal a0 (.word x)).declareLocal a1 (.word y)).declareLocal a2 (.word mid)).declareLocal
    a3 (.word q)).declareLocal a4 (.word fac)
  let D6 := D5.declareLocal buyRet (.word 0)
  let D7 := D5.declareLocal buyRet (.word (boolWord b))
  let D8 := (B1.pushScope.declareLocal hoist (.word (boolWord b))).withFrame
    [(buyRet,.word (boolWord b)),(a4,.word fac),(a3,.word q),(a2,.word mid),(a1,.word y),(a0,.word x)]
  have T0 := Inv32Temps.temp (n+26) t c D0 a0 "reserveIn" x xR (by read_q)
  have T1 := Inv32Temps.temp (n+26) t c (D0.declareLocal a0 (.word x)) a1 "reserveOut" y yR (by read_q)
  have T2 := Inv32Temps.temp (n+26) t c ((D0.declareLocal a0 (.word x)).declareLocal a1 (.word y)) a2 "midpoint" mid midR
    (by read_q)
  have T3 := Inv32Temps.temp (n+26) t c (((D0.declareLocal a0 (.word x)).declareLocal a1 (.word y)).declareLocal a2
    (.word mid)) a3 "amountOut" q qR (by read_q)
  have T4 := Inv32Temps.temp (n+26) t c ((((D0.declareLocal a0 (.word x)).declareLocal a1 (.word y)).declareLocal a2
    (.word mid)).declareLocal a3 (.word q)) a4 "factor" fac facR (by read_q)
  have Z := Inv32Hoist.zeroBool (n+26) t c D5 buyRet
  have call := Inv32CanBuyExec.call (n+9) c D6 a0 a1 a2 a3 a4 [buyRet] x y mid q fac xR yR midR (Nat.le_of_lt qy) facR
    (by read_q) (by read_q) (by read_q) (by read_q)
    (by read_q)
  have K := Inv32Hoist.takeReturn (n+26) t c D6 D7 buyRet _ _ _ call (by read_q)
  have CP := Inv32Temps.copy (n+26) t c D7 D8 hoist buyRet 0 (boolWord b) (by read_q)
    (by read_q) (by read_q)
  have callBlock : Stmt.eval (n+28) t c C1 (Inv32QuoteOutShape.buyCall "midpoint") = pure (.normal D8.popScope) := by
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
  let C3 := C2.declareLocal "#view3718" (.word (boolWord b))
  have VD : Stmt.eval (n+28) t c C2 (.varDecl .bool "#view3718" (some (.var hoist))) = pure (.normal C3) :=
    Inv32Hoist.declEval _ _ _ _ _ _ _ _ (Inv32Guards.readWord _ _ _ _ _ (by read_q))
      (Inv32Hoist.boolCoerce b)
  have test : Expr.eval c C3 (.var "#view3718") = pure (.word (boolWord b),C3) :=
    Inv32Guards.readWord _ _ _ _ _ (by read_q)
  have spec := buys x y q f mid xR yR midR qy fb
  have finish (lo' hi' : Nat)
      (pick : Stmt.eval (n+28) t c C3 Inv32QuoteOutShape.choose = pure (.normal
        ((((QS r x y q f lo' hi').pushScope.declareLocal "midpoint" (.word mid)).pushScope.declareLocal hoist
          (.word (boolWord b))).declareLocal "#view3718" (.word (boolWord b))))) :
      Inv32QuoteOutShape.loopBody.eval (30+n) t c Q = pure (.normal (QS r x y q f lo' hi')) := by
    have dec : Stmt.eval (n+29) t c B1 Inv32QuoteOutShape.decide' = pure (.normal
        (((((QS r x y q f lo' hi').pushScope.declareLocal "midpoint" (.word mid)).pushScope.declareLocal hoist
          (.word (boolWord b))).declareLocal "#view3718" (.word (boolWord b))).popScope)) := by
      unfold Inv32QuoteOutShape.decide'
      apply Inv32Hoist.block
      refine (seqStep _ _ _ _ _ _ _ (Inv32Hoist.zeroBool _ _ _ _ _)).trans ?_
      refine (seqStep _ _ _ _ _ _ _ callBlock).trans ?_
      refine (seqStep _ _ _ _ _ _ _ VD).trans ?_
      refine (seqStep _ _ _ _ _ _ _ pick).trans ?_
      rw [Stmt.evalList]
    rw [Nat.add_comm 30 n]
    unfold Inv32QuoteOutShape.loopBody
    rw [Inv32Hoist.block _ _ _ _ _ _ ((seqStep _ _ _ _ _ _ _ DM).trans ((seqStep _ _ _ _ _ _ _ dec).trans
      (by rw [Stmt.evalList])))]
    rfl
  by_cases yes : b = true
  · have below : answer x y q f ≤ mid := spec.mp yes
    have up : Stmt.eval (n+27) t c C3 (.assign (.var "high") (w "midpoint").core) = pure (.normal
        ((((QS r x y q f lo mid).pushScope.declareLocal "midpoint" (.word mid)).pushScope.declareLocal hoist
          (.word (boolWord b))).declareLocal "#view3718" (.word (boolWord b)))) :=
      Inv32Assign.scalarCast _ _ _ _ _ _ hi mid _ _ _ (by read_q)
        (evalFormula (w "midpoint") c C3 mid (by decide) (wordVal _ _ _ _ midR (by read_q)))
        (by read_q)
    refine ⟨QS r x y q f lo mid,finish lo mid ?_,Or.inl ⟨below,rfl⟩⟩
    unfold Inv32QuoteOutShape.choose; rw [Inv32Blocks.branch _ _ _ _ _ _ _ _ test, ite_eq_left yes]; exact up
  · have above : mid < answer x y q f := by
      have : ¬ answer x y q f ≤ mid := fun h => yes (spec.mpr h)
      omega
    have m1R : mid+1 < R := lt_of_le_of_lt midLt hiR
    have up : Stmt.eval (n+27) t c C3 (.assign (.var "low") (twice (addF (w "midpoint") (literal 1))).core) =
        pure (.normal ((((QS r x y q f (mid+1) hi).pushScope.declareLocal "midpoint" (.word mid)).pushScope.declareLocal
          hoist (.word (boolWord b))).declareLocal "#view3718" (.word (boolWord b)))) :=
      Inv32Assign.scalarCast _ _ _ _ _ _ lo (mid+1) _ _ _ (by read_q)
        (evalFormula _ c C3 (mid+1) (by decide) (addVal _ _ _ _ mid 1 midR (by decide) m1R
          (wordVal _ _ _ _ midR (by read_q)) (literalVal _ _ 1 (by decide))))
        (by read_q)
    refine ⟨QS r x y q f (mid+1) hi,finish (mid+1) hi ?_,Or.inr ⟨above,rfl⟩⟩
    unfold Inv32QuoteOutShape.choose; rw [Inv32Blocks.branch _ _ _ _ _ _ _ _ test, ite_eq_right yes]; exact up

theorem condition (c : Context) (r : Runtime) (x y q f lo hi : Nat) (loR : lo<R) (hiR : hi<R) :
    (smaller "low" "high").core.eval c (QS r x y q f lo hi) =
      pure (.word (if lo < hi then 1 else 0),QS r x y q f lo hi) := by
  have e := evalFormula (smaller "low" "high") c (QS r x y q f lo hi) _ (by decide)
    (less _ _ _ _ lo hi loR hiR (by read_q) (by read_q))
  rw [e]; by_cases h : lo < hi <;> simp [h,boolWord]

theorem search (n : Nat) (c : Context) (r : Runtime) (x y q f : Nat) (xR : x<R) (yR : y<R) (qy : q<y)
    (fb : f<10000) (pos : 1 ≤ answer x y q f) (fits : answer x y q f ≤ MAX) :
    Stmt.eval (n+288) Inv32Dispatch.model.core.table c (QS r x y q f 1 MAX) Inv32QuoteOutShape.loop =
      pure (.normal (QS r x y q f (answer x y q f) (answer x y q f))) := by
  obtain ⟨rt,ev,eq,_⟩ := Inv32LowerSearch.lowerSearch Inv32Dispatch.model.core.table c (smaller "low" "high").core
    Inv32QuoteOutShape.loopBody (fun rt lo hi => rt = QS r x y q f lo hi ∧ hi < R ∧ lo < R) (answer x y q f) (n+30)
    (by
      rintro rt lo hi ⟨rfl,top,bot⟩
      exact condition c r x y q f lo hi bot top)
    (by
      rintro rt lo hi fuel ⟨rfl,top,bot⟩ _ _ run enough
      obtain ⟨rt',ev,branch⟩ := iteration fuel c r x y q f lo hi xR yR qy fb run top (by omega)
      refine ⟨rt',ev,?_⟩
      dsimp only at branch ⊢
      rcases branch with ⟨le,e⟩ | ⟨gt,e⟩
      · exact Or.inl ⟨le,e,lt_of_le_of_lt (by omega) top,bot⟩
      · exact Or.inr ⟨gt,e,top,lt_of_le_of_lt (by omega) top⟩)
    256 (QS r x y q f 1 MAX) 1 MAX ⟨rfl,by decide,by decide⟩ pos fits (by decide)
  unfold Inv32QuoteOutShape.loop
  rw [Stmt.eval, ← eq]
  exact ev

end Inv32QuoteOutLoop
