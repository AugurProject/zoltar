import Inv32QuoteInExec
/-! The internal call to main's `quoteExactInput` and the generated harness entry point that wraps it. -/
open SolidCore.Solidity.Source Inv32Division Inv32Scalar Inv32QuoteExpr Inv32Actions Inv32FloorStart
  Inv32QuoteInShape Inv32MainWords Inv32QuoteInLoop Inv32Exit Inv32CompareValues Inv32FloorFastPath
namespace Inv32QuoteInCall

private theorem pb {α β : Type} (v : α) (k : α → SolI β) : pure v >>= k = k v := rfl
theorem link : Inv32Library.Link Inv32MainBodies.QuoteIn.key
    [.word "reserveIn",.word "reserveOut",.word "amountIn",.word "feeBps"] [.word "amountOut"]
    Inv32MainBodies.QuoteIn.body :=
  Inv32Library.link _ _ _ _ (by native_decide) Inv32MainBodies.QuoteIn.checkedBody

theorem call (n : Nat) (c : Context) (r : Runtime) (s1 s2 s3 s4 : String) (targets : List String)
    (x y g f : Nat) (xR : x<R) (yR : y<R) (gR : g<R) (fR : f<R)
    (A : r.lookupLocal? s1 = some (.word x)) (B : r.lookupLocal? s2 = some (.word y))
    (D : r.lookupLocal? s3 = some (.word g)) (E : r.lookupLocal? s4 = some (.word f)) :
    Inv32CeilCall.Binds r targets (Inv32.quoteExactInput x y g f) (Stmt.eval (n+301) Inv32Dispatch.model.core.table c r
      (.internalCall targets Inv32MainBodies.QuoteIn.key [.var s1,.var s2,.var s3,.var s4])) := by
  obtain ⟨fn,found,ps,rs,bd⟩ := link
  let empty := {r with locals := []}
  let src := empty.withFrame (FI x y g f 0)
  have enter : internalCallEnter? fn [.word x,.word y,.word g,.word f] r = some (src,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs]; simp [Inv32Library.decl,BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,
      BindingDecl.defaultBinding,Ty.coerceValue?,Ty.defaultValue,FI,src,empty,Runtime.withFrame]
  have body := Inv32QuoteInExec.execute n {c with checked := true} empty x y g f xR yR gR fR
  rw [← bd] at body
  have args := Inv32CeilCall.args4 c r s1 s2 s3 s4 x y g f A B D E
  cases result : Inv32.quoteExactInput x y g f with
  | none =>
    change Terminates empty (words (Inv32QuoteInExec.model x y g f)) _ at body
    unfold Inv32QuoteInExec.model at body
    rw [result] at body
    obtain ⟨next,err,ev⟩ := body
    exact ⟨next,err,Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter ev⟩
  | some v =>
    change Terminates empty (words (Inv32QuoteInExec.model x y g f)) _ at body
    unfold Inv32QuoteInExec.model at body
    rw [result] at body
    obtain ⟨next,effect,ev⟩ := body
    change Stmt.eval _ _ _ src fn.body = pure (.returned next [.word v]) at ev
    unfold Inv32CeilCall.Binds
    rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter ev]
    have restore : {next with locals := r.locals} = r := effect _
    have out : coerceReturnBindingsRef fn.returns next [.word v] = .ok [.word v] := by
      rw [rs]; simp [coerceReturnBindingsRef,coerceReturnBindingsRef.coerce,Inv32Library.decl,Runtime.derefMemoryValueDeep,
        Runtime.derefMemoryValueWithFuel,Ty.coerceValue?,Bind.bind,Except.bind]
    simp only [internalCallFinish,List.isEmpty_cons,Bool.false_eq_true,ite_false,out,restore]

abbrev a3 := "_ic_arg_3"
abbrev quoteRet := "_ret___library_TwoWayConstantProductMath_quoteExactInput_0"
def inner : Stmt := .block [Inv32FloorStart.temp a0 "reserveIn",Inv32FloorStart.temp a1 "reserveOut",
  Inv32FloorStart.temp a2 "amountIn",Inv32FloorStart.temp a3 "feeBps",
  .varDecl .uint256 quoteRet none,
  .captureReturn [quoteRet] (.internalCall [quoteRet] Inv32MainBodies.QuoteIn.key [.var a0,.var a1,.var a2,.var a3]),
  .assign (.var hoist) (.var quoteRet)]
theorem shape : Inv32MainBodies.WrapIn.body = .block [cleanParam "reserveIn",cleanParam "reserveOut",
    cleanParam "amountIn",cleanParam "feeBps",.skip,
    .block [.varDecl .uint256 hoist none,inner,.returnValues [(castCopy hoist).core]]] := by rfl

macro "read_w" : tactic => `(tactic|
  simp +zetaDelta [Inv32Actions.locals,localWord,FI,hoist,a0,a1,a2,a3,quoteRet,Runtime.withFrame,
    Runtime.pushScope,Runtime.popScope,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,
    LocalEnv.declare,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])

theorem wrapper (n : Nat) (c : Context) (r : Runtime) (x y g f : Nat) (xR : x<R) (yR : y<R) (gR : g<R) (fR : f<R) :
    Terminates r (words (Inv32.quoteExactInput x y g f)) (Stmt.eval (n+307) Inv32Dispatch.model.core.table c
      (r.withFrame (FI x y g f 0)) Inv32MainBodies.WrapIn.body) := by
  let t := Inv32Dispatch.model.core.table
  let W := (r.withFrame (FI x y g f 0)).pushScope
  let X1 := W.pushScope.declareLocal hoist (.word 0)
  let Y0 := X1.pushScope
  let Y4 := (((Y0.declareLocal a0 (.word x)).declareLocal a1 (.word y)).declareLocal a2 (.word g)).declareLocal a3 (.word f)
  let Y5 := Y4.declareLocal quoteRet (.word 0)
  have cx := cleanParamExec (n+305) t c W "reserveIn" x xR (by read_w) (by read_w)
  have cy := cleanParamExec (n+305) t c W "reserveOut" y yR (by read_w) (by read_w)
  have cg := cleanParamExec (n+305) t c W "amountIn" g gR (by read_w) (by read_w)
  have cf := cleanParamExec (n+305) t c W "feeBps" f fR (by read_w) (by read_w)
  have sk : Stmt.eval (n+306) t c W .skip = pure (.normal W) := by rw [Stmt.eval]
  have T0 := Inv32Temps.temp (n+303) t c Y0 a0 "reserveIn" x xR (by read_w)
  have T1 := Inv32Temps.temp (n+303) t c (Y0.declareLocal a0 (.word x)) a1 "reserveOut" y yR (by read_w)
  have T2 := Inv32Temps.temp (n+303) t c ((Y0.declareLocal a0 (.word x)).declareLocal a1 (.word y)) a2 "amountIn" g gR
    (by read_w)
  have T3 := Inv32Temps.temp (n+303) t c (((Y0.declareLocal a0 (.word x)).declareLocal a1 (.word y)).declareLocal a2
    (.word g)) a3 "feeBps" f fR (by read_w)
  have Z := zero (n+303) t c Y4 quoteRet
  have bind := call (n+2) c Y5 a0 a1 a2 a3 [quoteRet] x y g f xR yR gR fR (by read_w) (by read_w) (by read_w) (by read_w)
  rw [shape]
  apply Inv32Exit.block
  refine pass _ _ _ _ _ _ _ _ _ cx (pass _ _ _ _ _ _ _ _ _ cy (pass _ _ _ _ _ _ _ _ _ cg
    (pass _ _ _ _ _ _ _ _ _ cf (pass _ _ _ _ _ _ _ _ _ sk (stop _ _ _ _ _ _ _ _ ?_)))))
  apply Inv32Exit.block
  refine pass _ _ _ _ _ _ _ _ _ (zero _ _ _ _ _) ?_
  cases result : Inv32.quoteExactInput x y g f with
  | none =>
    rw [result] at bind
    obtain ⟨s,e,ev⟩ := bind
    refine stop _ _ _ _ _ _ _ _ ⟨s.popScope,e,Inv32Revert.blockRevert _ _ _ _ _ _ _ ?_⟩
    refine (seqStep _ _ _ _ _ _ _ T0).trans ?_
    refine (seqStep _ _ _ _ _ _ _ T1).trans ?_
    refine (seqStep _ _ _ _ _ _ _ T2).trans ?_
    refine (seqStep _ _ _ _ _ _ _ T3).trans ?_
    refine (seqStep _ _ _ _ _ _ _ Z).trans ?_
    exact Inv32Revert.stop _ _ _ _ _ _ _ _ (Inv32Revert.capture _ _ _ _ _ _ _ _ ev)
  | some q =>
    rw [result] at bind
    have qR : q < R := by
      have le : q ≤ y := by
        unfold Inv32.quoteExactInput at result
        dsimp only at result
        split at result
        · cases result
          exact Nat.div_le_of_le_mul (by rw [Nat.mul_comm _ y]; exact Nat.mul_le_mul_left y (Nat.le_add_left _ _))
        · cases result
      exact lt_of_le_of_lt le yR
    let Y6 := Y4.declareLocal quoteRet (.word q)
    let X2 := W.pushScope.declareLocal hoist (.word q)
    have K := Inv32Hoist.takeReturn (n+303) t c Y5 Y6 quoteRet _ _ _ bind (by read_w)
    have CP := Inv32Temps.copy (n+303) t c Y6 (X2.withFrame [(quoteRet,.word q),(a3,.word f),(a2,.word g),(a1,.word y),
      (a0,.word x)]) hoist quoteRet 0 q (by read_w) (by read_w) (by read_w)
    let X3 := X2.withFrame [(quoteRet,.word q),(a3,.word f),(a2,.word g),(a1,.word y),(a0,.word x)]
    have I : Stmt.eval (n+305) t c X1 inner = pure (.normal X3.popScope) := by
      apply Inv32Hoist.block
      refine (seqStep _ _ _ _ _ _ _ T0).trans ?_
      refine (seqStep _ _ _ _ _ _ _ T1).trans ?_
      refine (seqStep _ _ _ _ _ _ _ T2).trans ?_
      refine (seqStep _ _ _ _ _ _ _ T3).trans ?_
      refine (seqStep _ _ _ _ _ _ _ Z).trans ?_
      refine (seqStep _ _ _ _ _ _ _ K).trans ?_
      refine (seqStep _ _ _ _ _ _ _ CP).trans ?_
      rw [Stmt.evalList]
    have RV : Expr.evalReturnValue c X2 (castCopy hoist).core = pure (.word q,X2) :=
      evalFormula _ c X2 q (by decide) (castValue _ _ _ _ qR (by read_w))
    exact pass _ _ _ _ _ _ _ _ _ (I.trans rfl : Stmt.eval (n+305) t c X1 inner = pure (.normal X2)) (stop _ _ _ _ _ _ _ _ ⟨X2,fun _ => rfl,retOne _ _ _ _ _ _ RV⟩)

end Inv32QuoteInCall
