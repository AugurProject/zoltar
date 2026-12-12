import Rep039BurnPublic
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Rep039.Burn
open Inv39
abbrev selector : Nat := 2646777772

theorem selectorFound : model.core.findFunctionBySelector? selector=func := by
  let p := fun (f : FunctionDef) => match f.selector? with | some value => wordEq value selector | none => false
  let q := fun (f : FunctionDef) => f.name=="burn"
  have checked : model.core.functions.all (fun f => p f==q f)=true := by native_decide
  have same : ∀ f∈model.core.functions,p f=q f := by
    simpa only [beq_iff_eq] using List.all_eq_true.mp checked
  have congruent (xs : List FunctionDef) (h : ∀ f∈xs,p f=q f) : xs.find? p=xs.find? q := by
    induction xs with
    | nil => rfl
    | cons f rest ih =>
      simp only [List.find?_cons]
      rw [h f (by simp)]
      split
      · rfl
      · exact ih (fun x hx=>h x (by simp [hx]))
  exact congruent _ same

theorem publicSelector (s : State) (A : Nat → Prop) (b : Balances) (sender self addr val : Nat)
    (senderFit : sender<R) (authorized : s.immutable? "zoltar"=some (.word sender))
    (valid : addr<2^160) (nonzero : addr≠0) (seen : A addr) (sep : SlotSeparation A) (book : Books A s b)
    (enough : val≤balance addr b) (solvent : total b≤s.loadSlot theoretical.slot) (fit : s.loadSlot theoretical.slot<R) :
    ∃ post,TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.selector selector) (callContext sender self) s [.word addr,.word val]=
        some (.returned post []) ∧ Books A post (setBalance addr (balance addr b-val) b) ∧
        post.loadSlot theoretical.slot=s.loadSlot theoretical.slot-val ∧
        post.loadSlot circulating.slot=s.loadSlot circulating.slot-val := by
  obtain ⟨post,run,books,theory,circ⟩ := publicBurnBoth s A b sender self addr val senderFit authorized valid nonzero seen sep book enough solvent fit
  obtain ⟨f,found,params,returns,_⟩ := linked
  have frame : f.initialFrame? [.word addr,.word val]=some [("account",.word addr),("valueAttoRep",.word val)] := by
    unfold FunctionDef.initialFrame? FunctionDef.returnDefaultBindings
    rw [params,returns]
    simp [BindingDecl.bindArgs?,BindingDecl.bindArg?,Ty.coerceValue?]
  have byName := resolve model f "burn" [.word addr,.word val] _ found frame
  have bySelector : model.core.resolveCallFunction? (.selector selector) [.word addr,.word val]=some f := by
    exact selectorFound.trans found
  refine ⟨post,?_,books,theory,circ⟩
  unfold TypeCheck.CheckedContract.callTargetWithContext? at run ⊢
  rw [byName] at run
  rw [bySelector]
  exact run

#print axioms publicSelector
end Rep039.Burn
