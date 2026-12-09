import Inv32QuoteOutLoop
import Inv32QuoteInExec
/-! Execution of main's generated `quoteExactOutput` library body: it returns
`Inv32.quoteExactOutput` and reverts exactly when that model is `none`. -/
open SolidCore.Solidity.Source Inv32Division Inv32Scalar Inv32Product Inv32QuoteExpr Inv32NewtonBody
  Inv32WideWords Inv32Actions Inv32FloorStart Inv32QuoteInShape Inv32MainWords Inv32QuoteOutLoop
  Inv32Exit Inv32CompareValues
namespace Inv32QuoteOutExec

def Q3 (r : Runtime) (x y q f : Nat) :=
  (base r x y q f).withFrame [("maximum",.word MAX),("remaining",.word (y-q)),("factor",.word (10000-f))]
def model (x y q f : Nat) := Inv32.quoteExactOutput x y q f

macro "read_o" : tactic => `(tactic|
  simp +zetaDelta [Inv32Actions.locals,localWord,Q3,QS,base,FO,hoist,a0,a1,a2,a3,a4,buyRet,
    Inv32CeilFlags.h0,Inv32FloorHoist.start,Inv32FloorHoist.st1,Inv32FloorHoist.st2,Inv32FloorHoist.a0,
    Inv32FloorHoist.a1,Inv32FloorHoist.a2,Inv32OneArg.store,Runtime.withFrame,
    Runtime.pushScope,Runtime.popScope,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,
    LocalEnv.declare,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])

private theorem modelValue (x y q f : Nat) (hx : 0<x) (hq : 0<q) (qy : q<y) (fb : f<10000) :
    model x y q f = if answer x y q f ≤ MAX then some (answer x y q f) else none := by
  unfold model answer
  rw [Inv32MainArith.inverseModel x y q f hx hq qy fb]
  rfl

private theorem invalid (x y q f : Nat) (bad : ¬ (0<x ∧ 0<q ∧ q<y ∧ f<10000)) : model x y q f = none := by
  unfold model Inv32.quoteExactOutput
  have b : Inv32.bps = 10000 := rfl
  simp only [b]
  rw [ite_eq_right (fun h => bad ⟨h.1,h.2.1,h.2.2.1,h.2.2.2.1⟩)]

/-- The `require(_canBuy(x, y, type(uint256).max, amountOut, factor))` block. -/
theorem guard (n : Nat) (c : Context) (r : Runtime) (x y q f : Nat) (xR : x<R) (yR : y<R) (qy : q<y)
    (fb : f<10000) :
    (answer x y q f ≤ MAX ∧
      Stmt.eval (n+30) Inv32Dispatch.model.core.table c (Q3 r x y q f) Inv32QuoteOutShape.overflowGuard = pure (.normal (Q3 r x y q f))) ∨
    (MAX < answer x y q f ∧ ∃ s e,
      Stmt.eval (n+30) Inv32Dispatch.model.core.table c (Q3 r x y q f) Inv32QuoteOutShape.overflowGuard = pure (.reverted s e)) := by
  let t := Inv32Dispatch.model.core.table
  let fac := 10000-f
  have qR : q < R := lt_trans qy yR
  have facR : fac < R := lt_of_le_of_lt (Nat.sub_le _ _) (by decide)
  have maxR : MAX < R := by decide
  let G0 := (Q3 r x y q f).pushScope
  let G1 := G0.declareLocal hoist (.word 0)
  let b := Inv32MainArith.canBuy R x y MAX q fac
  let D0 := G1.pushScope
  let D5 := ((((D0.declareLocal a0 (.word x)).declareLocal a1 (.word y)).declareLocal a2 (.word MAX)).declareLocal
    a3 (.word q)).declareLocal a4 (.word fac)
  let D6 := D5.declareLocal buyRet (.word 0)
  let D7 := D5.declareLocal buyRet (.word (boolWord b))
  let D8 := (G0.declareLocal hoist (.word (boolWord b))).withFrame
    [(buyRet,.word (boolWord b)),(a4,.word fac),(a3,.word q),(a2,.word MAX),(a1,.word y),(a0,.word x)]
  have T0 := Inv32Temps.temp (n+27) t c D0 a0 "reserveIn" x xR (by read_o)
  have T1 := Inv32Temps.temp (n+27) t c (D0.declareLocal a0 (.word x)) a1 "reserveOut" y yR (by read_o)
  have T2 := Inv32Temps.temp (n+27) t c ((D0.declareLocal a0 (.word x)).declareLocal a1 (.word y)) a2 "maximum" MAX maxR
    (by read_o)
  have T3 := Inv32Temps.temp (n+27) t c (((D0.declareLocal a0 (.word x)).declareLocal a1 (.word y)).declareLocal a2
    (.word MAX)) a3 "amountOut" q qR (by read_o)
  have T4 := Inv32Temps.temp (n+27) t c ((((D0.declareLocal a0 (.word x)).declareLocal a1 (.word y)).declareLocal a2
    (.word MAX)).declareLocal a3 (.word q)) a4 "factor" fac facR (by read_o)
  have Z := Inv32Hoist.zeroBool (n+27) t c D5 buyRet
  have call := Inv32CanBuyExec.call (n+10) c D6 a0 a1 a2 a3 a4 [buyRet] x y MAX q fac xR yR maxR (Nat.le_of_lt qy) facR
    (by read_o) (by read_o) (by read_o) (by read_o) (by read_o)
  have K := Inv32Hoist.takeReturn (n+27) t c D6 D7 buyRet _ _ _ call (by read_o)
  have CP := Inv32Temps.copy (n+27) t c D7 D8 hoist buyRet 0 (boolWord b) (by read_o) (by read_o) (by read_o)
  have callBlock : Stmt.eval (n+29) t c G1 (Inv32QuoteOutShape.buyCall "maximum") = pure (.normal D8.popScope) := by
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
  let G3 := D8.popScope.declareLocal "#view3660" (.word (boolWord b))
  have VD : Stmt.eval (n+29) t c D8.popScope (.varDecl .bool "#view3660" (some (.var hoist))) = pure (.normal G3) :=
    Inv32Hoist.declEval _ _ _ _ _ _ _ _ (Inv32Guards.readWord _ _ _ _ _ (by read_o)) (Inv32Hoist.boolCoerce b)
  have RQ := Inv32QuoteGuard.requireEval (n+28) t c G3 (.var "#view3660") b "Swap input exceeds uint256"
    (Inv32Guards.readWord _ _ _ _ _ (by read_o))
  have spec := buys x y q f MAX xR yR maxR qy fb
  by_cases yes : b = true
  · left
    refine ⟨spec.mp yes,?_⟩
    rw [ite_eq_left yes] at RQ
    exact Inv32Hoist.block _ _ _ _ G3 _ ((seqStep _ _ _ _ _ _ _ (Inv32Hoist.zeroBool _ _ _ _ _)).trans
      ((seqStep _ _ _ _ _ _ _ callBlock).trans ((seqStep _ _ _ _ _ _ _ VD).trans
      ((seqStep _ _ _ _ _ _ _ RQ).trans (by rw [Stmt.evalList])))))
  · right
    refine ⟨Nat.lt_of_not_le (fun h => yes (spec.mpr h)),G3.popScope,.error "Swap input exceeds uint256",?_⟩
    rw [ite_eq_right yes] at RQ
    exact Inv32Revert.blockRevert _ _ _ _ G3 _ _ ((seqStep _ _ _ _ _ _ _ (Inv32Hoist.zeroBool _ _ _ _ _)).trans
      ((seqStep _ _ _ _ _ _ _ callBlock).trans ((seqStep _ _ _ _ _ _ _ VD).trans
      (Inv32Revert.stop _ _ _ _ _ _ _ _ RQ))))

theorem ceilValue (x y q f : Nat) (fits : answer x y q f ≤ MAX) :
    Inv32CeilBody.ceilResult (x*10000) q ((y-q)*(10000-f)) = some (answer x y q f) := by
  have e : (x*10000*q + (y-q)*(10000-f) - 1)/((y-q)*(10000-f)) = answer x y q f := by
    unfold answer Inv32.ceilDiv
    rw [Nat.mul_comm x 10000]
  unfold Inv32CeilBody.ceilResult
  simp only [e]
  rw [ite_eq_left (lt_of_le_of_lt fits (by decide))]

theorem fastPath (n : Nat) (c : Context) (r : Runtime) (x y q f : Nat) (xR : x<R) (yR : y<R) (qy : q<y)
    (fb : f<10000) (fits : answer x y q f ≤ MAX) :
    Stmt.eval (n+40) Inv32Dispatch.model.core.table c (Q3 r x y q f) Inv32QuoteOutShape.fastStmt = pure (.normal (Q3 r x y q f)) ∨
    Terminates r (some [.word (answer x y q f)])
      (Stmt.eval (n+40) Inv32Dispatch.model.core.table c (Q3 r x y q f) Inv32QuoteOutShape.fastStmt) := by
  let t := Inv32Dispatch.model.core.table
  let fac := 10000-f
  let rem := y-q
  have facR : fac < R := lt_of_le_of_lt (Nat.sub_le _ _) (by decide)
  have facPos : 0 < fac := by omega
  have remR : rem < R := lt_of_le_of_lt (Nat.sub_le _ _) yR
  have qR : q < R := lt_trans qy yR
  have maxR : MAX < R := by decide
  have mf : MAX/fac < R := lt_of_le_of_lt (Nat.div_le_self _ _) maxR
  have mb : MAX/10000 < R := by decide
  let Q := Q3 r x y q f
  let b1 := decide (x ≤ MAX/10000)
  let b2 := decide (rem ≤ MAX/fac)
  have run1 : (leF (w "reserveIn") (twice (divF (w "maximum") bps))).run c.checked (locals Q) = some (boolWord b1) :=
    leVal _ _ _ _ x (MAX/10000) xR mb (wordVal _ _ _ _ xR (by read_o))
      (divVal _ _ _ _ MAX 10000 maxR (by decide) (by decide) (wordVal _ _ _ _ maxR (by read_o)) (bpsValue _ _))
  have run2 : (leF (w "remaining") (twice (divF (w "maximum") (w "factor")))).run c.checked (locals Q) = some (boolWord b2) :=
    leVal _ _ _ _ rem (MAX/fac) remR mf (wordVal _ _ _ _ remR (by read_o))
      (divVal _ _ _ _ MAX fac maxR facR facPos (wordVal _ _ _ _ maxR (by read_o)) (wordVal _ _ _ _ facR (by read_o)))
  have L := (leF (w "reserveIn") (twice (divF (w "maximum") bps))).sound Inv32QuoteOutShape.fastCond.orderFuel c Q
    (locals Q) _ (by decide) (Inv32QuoteGuard.modeled _) run1
  have R' := (leF (w "remaining") (twice (divF (w "maximum") (w "factor")))).sound Inv32QuoteOutShape.fastCond.orderFuel
    c Q (locals Q) _ (by decide) (Inv32QuoteGuard.modeled _) run2
  have test : Expr.eval c Q Inv32QuoteOutShape.fastCond = pure (.word (boolWord (b1 && b2)),Q) :=
    Inv32QuoteGuard.both _ _ _ _ _ _ _ L R'
  unfold Inv32QuoteOutShape.fastStmt
  rw [Inv32Blocks.branch _ _ _ _ _ _ _ _ test]
  by_cases go : (b1 && b2) = true
  · right
    rw [ite_eq_left go]
    simp only [Bool.and_eq_true,b1,b2,decide_eq_true_eq] at go
    obtain ⟨x1,r1⟩ := go
    have xbLe : x*10000 ≤ MAX := le_trans (Nat.mul_le_mul_right 10000 x1) (Nat.div_mul_le_self _ _)
    have dLe : rem*fac ≤ MAX := le_trans (Nat.mul_le_mul_right fac r1) (Nat.div_mul_le_self _ _)
    have xbR : x*10000 < R := lt_of_le_of_lt xbLe maxR
    have dR : rem*fac < R := lt_of_le_of_lt dLe maxR
    have dPos : 0 < rem*fac := Nat.mul_pos (by omega) facPos
    let P0 := Q.pushScope
    have inputs : Inv32FloorHoist.Inputs c P0 Inv32CeilFlags.h0 Inv32QuoteOutShape.ex Inv32QuoteOutShape.ey Inv32QuoteOutShape.ed (x*10000) q (rem*fac) :=
      ⟨evalFormula _ _ _ _ (by decide) (mulVal _ _ _ _ x 10000 xR (by decide) xbR (wordVal _ _ _ _ xR (by read_o))
          (bpsValue _ _)),
        evalFormula _ _ _ _ (by decide) (wordVal _ _ _ _ qR (by read_o)),
        evalFormula _ _ _ _ (by decide) (mulVal _ _ _ _ rem fac remR facR dR (wordVal _ _ _ _ remR (by read_o))
          (wordVal _ _ _ _ facR (by read_o)))⟩
    have C := Inv32CeilHoist.run (n+8) c P0 Inv32QuoteOutShape.ex Inv32QuoteOutShape.ey Inv32QuoteOutShape.ed (x*10000) q (rem*fac) xbR qR dR dPos inputs
    rw [ceilValue x y q f fits] at C
    let k := answer x y q f
    have kR : k < R := lt_of_le_of_lt fits maxR
    have RV : Expr.evalReturnValue c (Inv32OneArg.store P0 Inv32CeilFlags.h0 k) (castCopy hoist).core =
        pure (.word k,Inv32OneArg.store P0 Inv32CeilFlags.h0 k) :=
      evalFormula _ c _ k (by decide) (castValue _ _ _ _ kR (by read_o))
    apply Inv32Exit.block
    refine pass _ _ _ _ _ _ _ _ _ (zero _ _ _ _ _) (pass _ _ _ _ _ _ _ _ _ C ?_)
    exact stop _ _ _ _ _ _ _ _ ⟨Inv32OneArg.store P0 Inv32CeilFlags.h0 k,fun _ => rfl,retOne _ _ _ _ _ _ RV⟩
  · left
    rw [ite_eq_right go]
    rw [Stmt.eval]

theorem tail (n : Nat) (c : Context) (r : Runtime) (x y q f : Nat) (xR : x<R) (yR : y<R) (qy : q<y)
    (fb : f<10000) (pos : 1 ≤ answer x y q f) (fits : answer x y q f ≤ MAX) :
    Terminates r (some [.word (answer x y q f)]) (Stmt.evalList (n+290) Inv32Dispatch.model.core.table c
      (Q3 r x y q f) [Inv32QuoteOutShape.lowDecl,Inv32QuoteOutShape.highDecl,Inv32QuoteOutShape.loop,.returnValues [(w "low").core]]) := by
  let t := Inv32Dispatch.model.core.table
  have maxR : MAX < R := by decide
  let k := answer x y q f
  have kR : k < R := lt_of_le_of_lt fits maxR
  have Lo : Stmt.eval (n+290) t c (Q3 r x y q f) Inv32QuoteOutShape.lowDecl = pure (.normal ((Q3 r x y q f).declareLocal "low" (.word 1))) :=
    Inv32Hoist.declEval _ _ _ _ _ _ _ _ (evalFormula (literal 1) _ _ _ (by decide) (literalVal _ _ 1 (by decide))) rfl
  have Hi : Stmt.eval (n+290) t c ((Q3 r x y q f).declareLocal "low" (.word 1)) Inv32QuoteOutShape.highDecl =
      pure (.normal (QS r x y q f 1 MAX)) :=
    Inv32Hoist.declEval _ _ _ _ _ _ _ _ (evalFormula _ _ _ _ (by decide) (wordVal _ _ _ _ maxR (by read_o))) rfl
  have Lp := search (n+2) c r x y q f xR yR qy fb pos fits
  have RV : Expr.evalReturnValue c (QS r x y q f k k) (w "low").core = pure (.word k,QS r x y q f k k) :=
    evalFormula (w "low") c _ k (by decide) (wordVal _ _ _ _ kR (by read_o))
  exact pass _ _ _ _ _ _ _ _ _ Lo (pass _ _ _ _ _ _ _ _ _ Hi (pass _ _ _ _ _ _ _ _ _ Lp
    (stop _ _ _ _ _ _ _ _ ⟨QS r x y q f k k,fun _ => rfl,retOne _ _ _ _ _ _ RV⟩)))

theorem execute (n : Nat) (c : Context) (r : Runtime) (x y q f : Nat) (xR : x<R) (yR : y<R) (qR : q<R) (fR : f<R) :
    Terminates r (words (model x y q f)) (Stmt.eval (n+300) Inv32Dispatch.model.core.table c
      (r.withFrame (FO x y q f 0)) Inv32MainBodies.QuoteOut.body) := by
  let t := Inv32Dispatch.model.core.table
  let B := base r x y q f
  let Q0 := B.pushScope
  have cx := Inv32FloorFastPath.cleanParamExec (n+298) t c B "reserveIn" x xR (by read_o) (by read_o)
  have cy := Inv32FloorFastPath.cleanParamExec (n+298) t c B "reserveOut" y yR (by read_o) (by read_o)
  have cq := Inv32FloorFastPath.cleanParamExec (n+298) t c B "amountOut" q qR (by read_o) (by read_o)
  have cf := Inv32FloorFastPath.cleanParamExec (n+298) t c B "feeBps" f fR (by read_o) (by read_o)
  have sk : Stmt.eval (n+299) t c B .skip = pure (.normal B) := by rw [Stmt.eval]
  rw [Inv32QuoteOutShape.shape]
  apply Inv32Exit.block
  refine pass _ _ _ _ _ _ _ _ _ cx (pass _ _ _ _ _ _ _ _ _ cy (pass _ _ _ _ _ _ _ _ _ cq
    (pass _ _ _ _ _ _ _ _ _ cf (pass _ _ _ _ _ _ _ _ _ sk (stop _ _ _ _ _ _ _ _ ?_)))))
  apply Inv32Exit.block
  have G := Inv32Guards.guardResult (n+297) t c Q0 x y xR yR (by read_o) (by read_o)
  by_cases res : 0<x ∧ 0<y
  swap
  · rw [ite_eq_right res] at G
    rw [invalid x y q f (fun h => res ⟨h.1,lt_of_le_of_lt (Nat.zero_le _) h.2.2.1⟩)]
    exact stop _ _ _ _ _ _ _ _ ⟨_,_,G⟩
  rw [ite_eq_left res] at G
  refine pass _ _ _ _ _ _ _ _ _ G ?_
  have O := Inv32QuoteGuard.outputExec (n+297) t c Q0 y q yR qR (by read_o) (by read_o)
  by_cases ok : 0<q ∧ q<y
  swap
  · rw [ite_eq_right ok] at O
    rw [invalid x y q f (fun h => ok ⟨h.2.1,h.2.2.1⟩)]
    exact stop _ _ _ _ _ _ _ _ ⟨_,_,O⟩
  rw [ite_eq_left ok] at O
  refine pass _ _ _ _ _ _ _ _ _ O ?_
  have F := Inv32QuoteGuard.feeExec (n+297) t c Q0 f fR (by read_o)
  by_cases fb : f<10000
  swap
  · rw [ite_eq_right fb] at F
    rw [invalid x y q f (fun h => fb h.2.2.2)]
    exact stop _ _ _ _ _ _ _ _ ⟨_,_,F⟩
  rw [ite_eq_left fb] at F
  refine pass _ _ _ _ _ _ _ _ _ F ?_
  have D1 : Stmt.eval (n+298) t c Q0 factorDecl = pure (.normal (Q0.declareLocal "factor" (.word (10000-f)))) :=
    Inv32Hoist.declEval _ _ _ _ _ _ _ _ (evalFormula _ _ _ _ (by decide)
      (subValue _ _ _ _ 10000 f (by decide) fR (Nat.le_of_lt fb) (bpsValue _ _) (wordVal _ _ _ _ fR (by read_o)))) rfl
  have D2 : Stmt.eval (n+298) t c (Q0.declareLocal "factor" (.word (10000-f))) Inv32QuoteOutShape.remDecl =
      pure (.normal ((Q0.declareLocal "factor" (.word (10000-f))).declareLocal "remaining" (.word (y-q)))) :=
    Inv32Hoist.declEval _ _ _ _ _ _ _ _ (evalFormula _ _ _ _ (by decide)
      (subValue _ _ _ _ y q yR qR (Nat.le_of_lt ok.2) (wordVal _ _ _ _ yR (by read_o)) (wordVal _ _ _ _ qR (by read_o)))) rfl
  have D3 : Stmt.eval (n+298) t c ((Q0.declareLocal "factor" (.word (10000-f))).declareLocal "remaining" (.word (y-q)))
      maxDecl = pure (.normal (Q3 r x y q f)) :=
    Inv32Hoist.declEval _ _ _ _ _ _ _ _ (evalFormula _ _ _ _ (by decide)
      (Inv32ProductValues.cleanup _ _ _ _ (by decide) (literalVal _ _ MAX (by decide)))) rfl
  refine pass _ _ _ _ _ _ _ _ _ D1 (pass _ _ _ _ _ _ _ _ _ D2 (pass _ _ _ _ _ _ _ _ _ D3 ?_))
  rw [modelValue x y q f res.1 ok.1 ok.2 fb]
  rcases guard (n+268) c r x y q f xR yR ok.2 fb with ⟨fits,pass'⟩ | ⟨over,s,e,rev⟩
  swap
  · rw [ite_eq_right (Nat.not_le_of_gt over)]
    exact stop _ _ _ _ _ _ _ _ ⟨s,e,rev⟩
  rw [ite_eq_left fits]
  refine pass _ _ _ _ _ _ _ _ _ pass' ?_
  have pos := Inv32MainArith.inversePositive x y q (10000-f) res.1 ok.1 ok.2 (by omega)
  rcases fastPath (n+258) c r x y q f xR yR ok.2 fb fits with normal | done
  · exact pass _ _ _ _ _ _ _ _ _ normal (tail (n+8) c r x y q f xR yR ok.2 fb pos fits)
  · exact stop _ _ _ _ _ _ _ _ done

end Inv32QuoteOutExec
