import Trading38TransientEvent
open SolidCore.Solidity.Source
namespace Trading38.Auth
open Inv39
theorem emitTransient (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (name : String) (es : List Expr)
    (valid : ∀ e∈es,Frame.ReadOnly e) : Fold.Ensures (Stmt.eval n t c r (.emitEvent name es))
      (normal (fun q=>q.state.transient=r.state.transient)) := by
  cases n with
  | zero=>rw [Stmt.eval]; exact Fold.reject _ _
  | succ n=>
    rw [Stmt.eval]; dsimp only
    have sched (ids : List Nat) : ∀ x∈ids.filterMap (fun i=>es[i]?), Frame.ReadOnly x := by
      intro x hx; obtain ⟨i,_,get⟩ := List.mem_filterMap.mp hx; exact valid x (List.mem_of_getElem? get)
    let P := normal (fun q=>q.state.transient=r.state.transient)
    apply Fold.bind (Q:=P) (Fold.fromFrame (Frame.caught (Frame.inputs _ (sched _) _ c r)))
    rintro (err|⟨vs,mid⟩) eq
    · exact Fold.pureValue (Result.reverted r _) P trivial
    · change mid=r at eq; subst mid; dsimp only
      split <;> try exact Fold.pureValue (Result.reverted r _) P trivial
      split
      · rename_i out written; exact Fold.pureValue (Result.normal out) P (logPreservesTransient _ _ _ _ _ written)
      · exact Fold.pureValue (Result.reverted r _) P trivial
end Trading38.Auth
