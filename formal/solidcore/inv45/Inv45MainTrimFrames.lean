import Inv45MainTrimBindings
import Inv45LocalWords

open SolidCore.Solidity.Source Inv32Division
open Inv45.MainTrim Inv45.LocalWords
namespace Inv45.MainTrimFrames

private theorem pb {α β : Type} (a : α) (k : α → SolI β) : pure a >>= k=k a := rfl
private theorem lookupPush (r : Runtime) (name : String) : r.pushScope.lookupLocal? name=r.lookupLocal? name := by
  simp [Runtime.lookupLocal?,Runtime.pushScope,LocalEnv.lookup?,Frame.lookup?]

private theorem step (fuel : Nat) (t : FunctionTable) (c : Context) (r a b : Runtime) (q w : Nat)
    (Q : q<R) (W : w+1<R)
    (located : r.lookupLocal? "fractionalPart"=some (.word q))
    (divided : r.assignLocal? "fractionalPart" (.word (q/10))=some a)
    (width : a.lookupLocal? "width"=some (.word (w+1)))
    (decreased : a.assignLocal? "width" (.word w)=some b) :
    Stmt.eval (fuel+2) t c r work=pure (.normal b) := by
  have divideRun : Stmt.eval (fuel+1) t c r.pushScope divide=pure (.normal a.pushScope) := by
    apply Inv32Compound.stmt fuel t .div c r.pushScope a.pushScope "fractionalPart" q 10 (q/10)
      (Inv32Scalar.literal 10) (by decide) ((lookupPush r _).trans located) rfl
      (Inv32Eval.divideWords _ _ _ Q (by decide) (by decide))
      (lt_of_le_of_lt (Nat.div_le_self ..) Q) (pushAssignment r a _ _ _ located divided)
  have widthRun := decrement fuel t c a.pushScope b.pushScope w ((lookupPush a _).trans width) W
    (pushAssignment a b _ _ _ width decreased)
  have sequence : Stmt.evalList (fuel+1) t c r.pushScope [divide,down]=pure (.normal b.pushScope) := by
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ divideRun).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ widthRun).trans
    rw [Stmt.evalList]
  change Stmt.eval _ _ _ _ (.block _)=_
  rw [Stmt.eval];dsimp only;rw [sequence];rfl

/-- The current numeric loop with no assumption about the positions of its
locals in the frame. Every other visible local and every nonlocal runtime
field is retained. The earlier exact-frame theorem remains unchanged. -/
theorem run (fuel : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (w q : Nat)
    (positive : 0<q) (fraction : q<10^w) (word : q<R) (width : w<R)
    (locatedQ : r.lookupLocal? "fractionalPart"=some (.word q))
    (locatedW : r.lookupLocal? "width"=some (.word w)) :
    ∃ after, Stmt.evalWhile (fuel+w+3) t c r test work=pure (.normal after) ∧
      LocalsOnly r after ∧
      after.lookupLocal? "fractionalPart"=some (.word (trim w q).2) ∧
      after.lookupLocal? "width"=some (.word (trim w q).1) ∧
      ∀ name, name≠"fractionalPart" → name≠"width" → after.lookupLocal? name=r.lookupLocal? name := by
  induction w generalizing r q with
  | zero => simp at fraction;omega
  | succ w ih =>
      have cond := testRead c r q word locatedQ
      by_cases last : q%10=0
      · rw [ite_eq_left last] at cond
        have ten : 10≤q := by
          by_contra small
          rw [Nat.mod_eq_of_lt (by omega)] at last
          omega
        have positiveNext : 0<q/10 := Nat.div_pos ten (by decide)
        have below : q/10<10^w := by
          apply (Nat.div_lt_iff_lt_mul (by decide : 0<10)).mpr
          simpa [Nat.pow_succ] using fraction
        obtain ⟨a,divided,aOnly,aReads⟩ := wordEdit r "fractionalPart" q (q/10) locatedQ
        have aWidth : a.lookupLocal? "width"=some (.word (w+1)) := by simpa [aReads] using locatedW
        obtain ⟨b,decreased,bOnly,bReads⟩ := wordEdit a "width" (w+1) w aWidth
        have bQ : b.lookupLocal? "fractionalPart"=some (.word (q/10)) := by simp [bReads,aReads]
        have bW : b.lookupLocal? "width"=some (.word w) := by simp [bReads]
        obtain ⟨after,rest,kept,finalQ,finalW,others⟩ := ih b (q/10) positiveNext below
          (lt_of_le_of_lt (Nat.div_le_self ..) word) (by omega) bQ bW
        have body := step (fuel+w+1) t c r a b q w word width locatedQ divided aWidth decreased
        have read : Expr.eval c r test=pure (.word 1,r) := cond _ (by decide)
        have execution : Stmt.evalWhile (fuel+(w+1)+3) t c r test work=pure (.normal after) := by
          rw [show fuel+(w+1)+3=(fuel+w+3)+1 by omega,Stmt.evalWhile,read]
          change (do match ← Stmt.eval (fuel+w+3) t c r work with
            | .normal z | .continued z => Stmt.evalWhile (fuel+w+3) t c z test work
            | .broke z => pure (.normal z)
            | result => pure result)=_
          rw [body,pb]
          exact rest
        refine ⟨after,execution,Inv45.LocalWords.trans (Inv45.LocalWords.trans aOnly bOnly) kept,
          by simpa [trim,last] using finalQ,by simpa [trim,last] using finalW,?_⟩
        intro name notQ notW
        rw [others name notQ notW,bReads,ite_eq_right notW,aReads,ite_eq_right notQ]
      · rw [ite_eq_right last] at cond
        have read : Expr.eval c r test=pure (.word 0,r) := cond _ (by decide)
        have execution : Stmt.evalWhile (fuel+(w+1)+3) t c r test work=pure (.normal r) := by
          rw [show fuel+(w+1)+3=(fuel+w+3)+1 by omega,Stmt.evalWhile,read]
          rfl
        exact ⟨r,execution,⟨r.locals,rfl⟩,by simpa [trim,last] using locatedQ,
          by simpa [trim,last] using locatedW,fun _ _ _ => rfl⟩

theorem generated_run (fuel : Nat) (c : Context) (r : Runtime) (w q : Nat)
    (positive : 0<q) (fraction : q<10^w) (word : q<R) (width : w<R)
    (locatedQ : r.lookupLocal? "fractionalPart"=some (.word q))
    (locatedW : r.lookupLocal? "width"=some (.word w)) :
    ∃ actual after, Inv45.MainTrim.selectLoop Inv45.MainTrim.fn.body=some actual ∧
      Stmt.eval (fuel+w+4) Inv45.model.core.table c r actual=pure (.normal after) ∧
      LocalsOnly r after ∧
      after.lookupLocal? "fractionalPart"=some (.word (trim w q).2) ∧
      after.lookupLocal? "width"=some (.word (trim w q).1) ∧
      ∀ name, name≠"fractionalPart" → name≠"width" → after.lookupLocal? name=r.lookupLocal? name := by
  obtain ⟨after,execution,kept,finalQ,finalW,others⟩ :=
    run fuel Inv45.model.core.table c r w q positive fraction word width locatedQ locatedW
  refine ⟨loop,after,Inv45.MainTrim.source,?_,kept,finalQ,finalW,others⟩
  rw [show fuel+w+4=(fuel+w+3)+1 by omega,show loop=Stmt.whileLoop test work from rfl,Stmt.eval]
  exact execution

#print axioms run
#print axioms generated_run
end Inv45.MainTrimFrames
