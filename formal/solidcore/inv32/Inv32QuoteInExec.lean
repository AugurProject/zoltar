import Inv32QuoteInLoop
/-! Execution of main's generated `quoteExactInput` library body: it returns
`Inv32.quoteExactInput` and reverts exactly when that model is `none`. -/
open SolidCore.Solidity.Source Inv32Division Inv32Scalar Inv32Product Inv32QuoteExpr Inv32NewtonBody
  Inv32WideWords Inv32Actions Inv32FloorStart Inv32QuoteInShape Inv32MainWords Inv32QuoteInLoop Inv32Exit Inv32CompareValues
namespace Inv32QuoteInExec

def Q2 (r : Runtime) (x y g f : Nat) := (base r x y g f).withFrame [("maximum",.word MAX),("factor",.word (10000-f))]
def model (x y g f : Nat) := Inv32.quoteExactInput x y g f

theorem positiveGuard (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (s msg : String)
    (v : Nat) (hv : v<R) (read : locals r s = some v) :
    Stmt.eval (n+1) t c r (requirePositive s msg) = pure (if 0<v then .normal r else .reverted r (.error msg)) := by
  have ev := evalFormula (positive s) c r _ (by change 3≤5; decide) (positiveValue _ _ _ _ hv read)
  simpa [requirePositive] using Inv32QuoteGuard.requireEval n t c r _ _ msg ev

private theorem modelValue (x y g f : Nat) (hx : 0<x) (hy : 0<y) (hg : 0<g) (fb : f<10000) :
    model x y g f = if 0 < answer x y g f then some (answer x y g f) else none := by
  unfold model answer
  rw [Inv32MainArith.forwardModel x y g f hx hy hg fb]

theorem tail (n : Nat) (c : Context) (r : Runtime) (x y g f : Nat) (hx : 0<x) (hy : 0<y) (hg : 0<g)
    (fb : f<10000) (xR : x<R) (yR : y<R) (gR : g<R) :
    Terminates r (words (model x y g f)) (Stmt.evalList (n+290) Inv32Dispatch.model.core.table c (Q2 r x y g f)
      [.varDecl .uint256 "low" none,highDecl,loop,requirePositive "low" "Insufficient output",
        .returnValues [(w "low").core]]) := by
  let t := Inv32Dispatch.model.core.table
  let ans := answer x y g f
  have ansR : ans < R := lt_trans (Inv32MainArith.forwardBelow x y g (10000-f) hx hy) yR
  have Z := zero (n+289) t c (Q2 r x y g f) "low"
  have H : Stmt.eval (n+290) t c ((Q2 r x y g f).declareLocal "low" (.word 0)) highDecl =
      pure (.normal (QS r x y g f 0 (y-1))) :=
    Inv32Hoist.declEval _ _ _ _ _ _ _ _ (evalFormula _ _ _ _ (by decide)
      (subValue _ _ _ _ y 1 yR (by decide) hy (wordVal _ _ _ _ yR (by unfold Q2; read_q)) (literalVal _ _ 1 (by decide)))) rfl
  have L := search (n+2) c r x y g f hx hy xR yR gR
  have P := positiveGuard (n+289) t c (QS r x y g f ans ans) "low" "Insufficient output" ans ansR (by read_q)
  rw [seqStep _ _ _ _ _ _ _ Z,seqStep _ _ _ _ _ _ _ H,seqStep _ _ _ _ _ _ _ L]
  rw [modelValue x y g f hx hy hg fb]
  by_cases pos : 0 < ans
  · rw [ite_eq_left pos] at P
    change Terminates r (words (if 0 < ans then some ans else none)) _
    rw [ite_eq_left pos,seqStep _ _ _ _ _ _ _ P]
    refine ⟨QS r x y g f ans ans,fun _ => rfl,?_⟩
    exact Inv32FloorFastPath.stop _ _ _ _ _ _ _ _ (retOne _ _ _ _ _ _
      (evalFormula (w "low") c _ ans (by decide) (wordVal _ _ _ _ ansR (by read_q))))
  · rw [ite_eq_right pos] at P
    change Terminates r (words (if 0 < ans then some ans else none)) _
    rw [ite_eq_right pos]
    exact ⟨_,_,Inv32Revert.stop _ _ _ _ _ _ _ _ P⟩

def baseO (r : Runtime) (x y g f o : Nat) := (r.withFrame (FI x y g f o)).pushScope
def S2 (r : Runtime) (x y g f o adj sr : Nat) :=
  (((baseO r x y g f o).withFrame [("maximum",.word MAX),("factor",.word (10000-f))]).pushScope.declareLocal
    "adjusted" (.word adj)).declareLocal "scaledReserve" (.word sr)
macro "read_e" : tactic => `(tactic|
  simp +zetaDelta [Inv32Actions.locals,localWord,S2,baseO,Q2,QS,base,FI,hoist,a0,a1,a2,floorRet,Runtime.withFrame,
    Runtime.pushScope,Runtime.popScope,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,
    LocalEnv.declare,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])

theorem fastPath (n : Nat) (c : Context) (r : Runtime) (x y g f : Nat) (hx : 0<x) (hy : 0<y) (hg : 0<g)
    (fb : f<10000) (xR : x<R) (yR : y<R) (gR : g<R) :
    Stmt.eval (n+30) Inv32Dispatch.model.core.table c (Q2 r x y g f) fastStmt = pure (.normal (Q2 r x y g f)) ∨
    Terminates r (words (model x y g f)) (Stmt.eval (n+30) Inv32Dispatch.model.core.table c (Q2 r x y g f) fastStmt) := by
  let t := Inv32Dispatch.model.core.table
  let fac := 10000-f
  have facR : fac < R := lt_of_le_of_lt (Nat.sub_le _ _) (by decide)
  have facPos : 0 < fac := by omega
  let Q := Q2 r x y g f
  let b1 := decide (g ≤ MAX/fac)
  let b2 := decide (x ≤ MAX/10000)
  have maxR : MAX < R := by decide
  have mf : MAX/fac < R := lt_of_le_of_lt (Nat.div_le_self _ _) maxR
  have mb : MAX/10000 < R := by decide
  have run1 : (leF (w "amountIn") (twice (divF (w "maximum") (w "factor")))).run c.checked (locals Q) = some (boolWord b1) :=
    leVal _ _ _ _ g (MAX/fac) gR mf (wordVal _ _ _ _ gR (by read_e))
      (divVal _ _ _ _ MAX fac maxR facR facPos (wordVal _ _ _ _ maxR (by read_e)) (wordVal _ _ _ _ facR (by read_e)))
  have run2 : (leF (w "reserveIn") (twice (divF (w "maximum") bps))).run c.checked (locals Q) = some (boolWord b2) :=
    leVal _ _ _ _ x (MAX/10000) xR mb (wordVal _ _ _ _ xR (by read_e))
      (divVal _ _ _ _ MAX 10000 maxR (by decide) (by decide) (wordVal _ _ _ _ maxR (by read_e)) (bpsValue _ _))
  have L := (leF (w "amountIn") (twice (divF (w "maximum") (w "factor")))).sound fastCond.orderFuel c Q (locals Q) _
    (by decide) (Inv32QuoteGuard.modeled _) run1
  have R' := (leF (w "reserveIn") (twice (divF (w "maximum") bps))).sound fastCond.orderFuel c Q (locals Q) _
    (by decide) (Inv32QuoteGuard.modeled _) run2
  have test : Expr.eval c Q fastCond = pure (.word (boolWord (b1 && b2)),Q) := Inv32QuoteGuard.both _ _ _ _ _ _ _ L R'
  unfold fastStmt
  rw [Inv32Blocks.branch _ _ _ _ _ _ _ _ test]
  by_cases go : (b1 && b2) = true
  · rw [ite_eq_left go]
    simp only [Bool.and_eq_true,b1,b2,decide_eq_true_eq] at go
    obtain ⟨g1,x1⟩ := go
    have adjLe : g*fac ≤ MAX := le_trans (Nat.mul_le_mul_right fac g1) (Nat.div_mul_le_self _ _)
    have srLe : x*10000 ≤ MAX := le_trans (Nat.mul_le_mul_right 10000 x1) (Nat.div_mul_le_self _ _)
    have adjR : g*fac < R := lt_of_le_of_lt adjLe maxR
    have srR : x*10000 < R := lt_of_le_of_lt srLe maxR
    let adj := g*fac
    let sr := x*10000
    have A : Stmt.eval (n+28) t c Q.pushScope adjDecl = pure (.normal (Q.pushScope.declareLocal "adjusted" (.word adj))) :=
      Inv32Hoist.declEval _ _ _ _ _ _ _ _ (evalFormula _ _ _ _ (by decide)
        (mulVal _ _ _ _ g fac gR facR adjR (wordVal _ _ _ _ gR (by read_e)) (wordVal _ _ _ _ facR (by read_e)))) rfl
    have B : Stmt.eval (n+28) t c (Q.pushScope.declareLocal "adjusted" (.word adj)) srDecl =
        pure (.normal (S2 r x y g f 0 adj sr)) :=
      Inv32Hoist.declEval _ _ _ _ _ _ _ _ (evalFormula _ _ _ _ (by decide)
        (mulVal _ _ _ _ x 10000 xR (by decide) srR (wordVal _ _ _ _ xR (by read_e)) (bpsValue _ _))) rfl
    let S := S2 r x y g f 0 adj sr
    have room : MAX - sr < R := lt_of_le_of_lt (Nat.sub_le _ _) maxR
    have test2 : Expr.eval c S innerCond = pure (.word (boolWord (decide (adj ≤ MAX - sr))),S) :=
      evalFormula _ _ _ _ (by decide) (leVal _ _ _ _ adj (MAX - sr) adjR room (wordVal _ _ _ _ adjR (by read_e))
        (subValue _ _ _ _ MAX sr maxR srR srLe (wordVal _ _ _ _ maxR (by read_e)) (wordVal _ _ _ _ srR (by read_e))))
    have I := Inv32Blocks.branch (n+27) t c S _ fastBody .skip _ test2
    by_cases fits : adj ≤ MAX - sr
    · right
      rw [decide_eq_true fits, ite_eq_left rfl] at I
      let den := sr + adj
      have denLe : den ≤ MAX := by
        have h := (Nat.le_sub_iff_add_le srLe).mp fits
        rwa [Nat.add_comm] at h
      have denR : den < R := lt_of_le_of_lt denLe maxR
      have denPos : 0 < den := Nat.lt_of_lt_of_le (Nat.mul_pos hx (by decide)) (Nat.le_add_right _ _)
      let out := y*adj/den
      have outLe : out ≤ y := by
        have h1 : y*adj ≤ y*den := Nat.mul_le_mul_left y (Nat.le_add_left adj sr)
        have h2 := Nat.div_le_div_right (c := den) h1
        rwa [Nat.mul_div_cancel y denPos] at h2
      have outR : out < R := lt_of_le_of_lt outLe yR
      have outEq : out = answer x y g f := by
        change y*(g*fac)/(x*10000 + g*fac) = y*(g*(10000-f))/(10000*x + g*(10000-f))
        rw [Nat.mul_comm x 10000]
      let U1 := S.pushScope.declareLocal hoist (.word 0)
      let V0 := U1.pushScope
      let V4 := ((V0.declareLocal a0 (.word y)).declareLocal a1 (.word adj)).declareLocal a2 (.word den)
      let V5 := V4.declareLocal floorRet (.word 0)
      let V6 := V4.declareLocal floorRet (.word out)
      let V7 := (S.pushScope.declareLocal hoist (.word out)).withFrame
        [(floorRet,.word out),(a2,.word den),(a1,.word adj),(a0,.word y)]
      have T0 := Inv32Temps.temp (n+24) t c V0 a0 "reserveOut" y yR (by read_e)
      have T1 := Inv32Temps.temp (n+24) t c (V0.declareLocal a0 (.word y)) a1 "adjusted" adj adjR (by read_e)
      have D2 : Stmt.eval (n+25) t c ((V0.declareLocal a0 (.word y)).declareLocal a1 (.word adj))
          (.varDecl .uint256 a2 (some (add "scaledReserve" "adjusted").core)) = pure (.normal V4) :=
        Inv32Hoist.declEval _ _ _ _ _ _ _ _ (evalFormula _ _ _ _ (by decide)
          (addVal _ _ _ _ sr adj srR adjR denR (wordVal _ _ _ _ srR (by read_e)) (wordVal _ _ _ _ adjR (by read_e)))) rfl
      have Z := zero (n+24) t c V4 floorRet
      have call := Inv32FloorCall.success (n+23) c V5 a0 a1 a2 [floorRet] y adj den yR adjR denR denPos outR
        (by read_e) (by read_e) (by read_e) (by omega)
      have K := Inv32Hoist.takeReturn (n+24) t c V5 V6 floorRet _ _ _ call (by read_e)
      have CP := Inv32Temps.copy (n+24) t c V6 V7 hoist floorRet 0 out (by read_e) (by read_e) (by read_e)
      have FC : Stmt.eval (n+26) t c U1 floorCall = pure (.normal V7.popScope) := by
        apply Inv32Hoist.block
        refine (seqStep _ _ _ _ _ _ _ T0).trans ?_
        refine (seqStep _ _ _ _ _ _ _ T1).trans ?_
        refine (seqStep _ _ _ _ _ _ _ D2).trans ?_
        refine (seqStep _ _ _ _ _ _ _ Z).trans ?_
        refine (seqStep _ _ _ _ _ _ _ K).trans ?_
        refine (seqStep _ _ _ _ _ _ _ CP).trans ?_
        rw [Stmt.evalList]
      let U3 := (S2 r x y g f out adj sr).pushScope.declareLocal hoist (.word out)
      have AS : Stmt.eval (n+26) t c V7.popScope (.assign (.var "amountOut") (castCopy hoist).core) = pure (.normal U3) :=
        Inv32Assign.scalarCast _ _ _ _ _ _ 0 out _ _ _ (by read_e)
          (evalFormula _ _ _ _ (by decide) (castValue _ _ _ _ outR (by read_e))) (by read_e)
      have P := positiveGuard (n+25) t c U3 "amountOut" "Insufficient output" out outR (by read_e)
      have RV : Expr.evalReturnValue c U3 (w "amountOut").core = pure (.word out,U3) :=
        evalFormula (w "amountOut") c U3 out (by decide) (wordVal _ _ _ _ outR (by read_e))
      have RT := retOne (n+25) t c U3 _ out RV
      rw [modelValue x y g f hx hy hg fb, ← outEq]
      apply Inv32Exit.block
      refine pass _ _ _ _ _ _ _ _ _ A (pass _ _ _ _ _ _ _ _ _ B (stop _ _ _ _ _ _ _ _ ?_))
      rw [I]
      apply Inv32Exit.block
      refine pass _ _ _ _ _ _ _ _ _ (zero _ _ _ _ _) (pass _ _ _ _ _ _ _ _ _ FC (pass _ _ _ _ _ _ _ _ _ AS ?_))
      by_cases pos : 0 < out
      · rw [ite_eq_left pos] at P ⊢
        exact pass _ _ _ _ _ _ _ _ _ P (stop _ _ _ _ _ _ _ _ ⟨U3,fun _ => rfl,RT⟩)
      · rw [ite_eq_right pos] at P ⊢
        exact stop _ _ _ _ _ _ _ _ ⟨_,_,P⟩
    · left
      rw [decide_eq_false fits, ite_eq_right (by simp)] at I
      have SK : Stmt.eval (n+27) t c S .skip = pure (.normal S) := by rw [Stmt.eval]
      exact Inv32Hoist.block _ _ _ _ S _ ((seqStep _ _ _ _ _ _ _ A).trans ((seqStep _ _ _ _ _ _ _ B).trans
        ((seqStep _ _ _ _ _ _ _ (I.trans SK)).trans (by rw [Stmt.evalList]))))
  · left
    rw [ite_eq_right go]
    rw [Stmt.eval]

private theorem invalid (x y g f : Nat) (bad : ¬ (0<x ∧ 0<y ∧ 0<g ∧ f<10000)) : model x y g f = none := by
  unfold model Inv32.quoteExactInput
  have b : Inv32.bps = 10000 := rfl
  simp only [b]
  rw [ite_eq_right (fun h => bad ⟨h.1,h.2.1,h.2.2.1,h.2.2.2.1⟩)]

theorem execute (n : Nat) (c : Context) (r : Runtime) (x y g f : Nat) (xR : x<R) (yR : y<R) (gR : g<R) (fR : f<R) :
    Terminates r (words (model x y g f)) (Stmt.eval (n+300) Inv32Dispatch.model.core.table c
      (r.withFrame (FI x y g f 0)) Inv32MainBodies.QuoteIn.body) := by
  let t := Inv32Dispatch.model.core.table
  let B := base r x y g f
  let Q0 := B.pushScope
  have cx := Inv32FloorFastPath.cleanParamExec (n+298) t c B "reserveIn" x xR (by read_e) (by read_e)
  have cy := Inv32FloorFastPath.cleanParamExec (n+298) t c B "reserveOut" y yR (by read_e) (by read_e)
  have cg := Inv32FloorFastPath.cleanParamExec (n+298) t c B "amountIn" g gR (by read_e) (by read_e)
  have cf := Inv32FloorFastPath.cleanParamExec (n+298) t c B "feeBps" f fR (by read_e) (by read_e)
  have sk : Stmt.eval (n+299) t c B .skip = pure (.normal B) := by rw [Stmt.eval]
  rw [shape]
  apply Inv32Exit.block
  refine pass _ _ _ _ _ _ _ _ _ cx (pass _ _ _ _ _ _ _ _ _ cy (pass _ _ _ _ _ _ _ _ _ cg
    (pass _ _ _ _ _ _ _ _ _ cf (pass _ _ _ _ _ _ _ _ _ sk (stop _ _ _ _ _ _ _ _ ?_)))))
  apply Inv32Exit.block
  have G := Inv32Guards.guardResult (n+297) t c Q0 x y xR yR (by read_e) (by read_e)
  by_cases res : 0<x ∧ 0<y
  swap
  · rw [ite_eq_right res] at G
    rw [invalid x y g f (fun h => res ⟨h.1,h.2.1⟩)]
    exact stop _ _ _ _ _ _ _ _ ⟨_,_,G⟩
  rw [ite_eq_left res] at G
  refine pass _ _ _ _ _ _ _ _ _ G ?_
  have P := positiveGuard (n+297) t c Q0 "amountIn" "Input is zero" g gR (by read_e)
  by_cases hg : 0<g
  swap
  · rw [ite_eq_right hg] at P
    rw [invalid x y g f (fun h => hg h.2.2.1)]
    exact stop _ _ _ _ _ _ _ _ ⟨_,_,P⟩
  rw [ite_eq_left hg] at P
  refine pass _ _ _ _ _ _ _ _ _ P ?_
  have F := Inv32QuoteGuard.feeExec (n+297) t c Q0 f fR (by read_e)
  by_cases fb : f<10000
  swap
  · rw [ite_eq_right fb] at F
    rw [invalid x y g f (fun h => fb h.2.2.2)]
    exact stop _ _ _ _ _ _ _ _ ⟨_,_,F⟩
  rw [ite_eq_left fb] at F
  refine pass _ _ _ _ _ _ _ _ _ F ?_
  have facR : 10000-f < R := lt_of_le_of_lt (Nat.sub_le _ _) (by decide)
  have D1 : Stmt.eval (n+298) t c Q0 factorDecl = pure (.normal (Q0.declareLocal "factor" (.word (10000-f)))) :=
    Inv32Hoist.declEval _ _ _ _ _ _ _ _ (evalFormula _ _ _ _ (by decide)
      (subValue _ _ _ _ 10000 f (by decide) fR (Nat.le_of_lt fb) (bpsValue _ _) (wordVal _ _ _ _ fR (by read_e)))) rfl
  have D2 : Stmt.eval (n+298) t c (Q0.declareLocal "factor" (.word (10000-f))) maxDecl = pure (.normal (Q2 r x y g f)) :=
    Inv32Hoist.declEval _ _ _ _ _ _ _ _ (evalFormula _ _ _ _ (by decide)
      (Inv32ProductValues.cleanup _ _ _ _ (by decide) (literalVal _ _ MAX (by decide)))) rfl
  refine pass _ _ _ _ _ _ _ _ _ D1 (pass _ _ _ _ _ _ _ _ _ D2 ?_)
  rcases fastPath (n+268) c r x y g f res.1 res.2 hg fb xR yR gR with normal | done
  · exact pass _ _ _ _ _ _ _ _ _ normal (tail (n+8) c r x y g f res.1 res.2 hg fb xR yR gR)
  · exact stop _ _ _ _ _ _ _ _ done

end Inv32QuoteInExec
