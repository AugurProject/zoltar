import Rep039BurnWrapper
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Rep039.Burn
open Inv39

def callContext (sender self : Nat) := {model.core.context with sender,self}

theorem resolve (m : TypeCheck.CheckedContract) (f : FunctionDef) (name : String)
    (args : List Source.Value) (frame : Frame) (found : m.core.findFunctionByName? name=some f)
    (fit : f.initialFrame? args=some frame) : m.core.resolveCallFunction? (.name name) args=some f := by
  obtain ⟨ok,before,after,parts,skip⟩ := List.find?_eq_some_iff_append.mp found
  apply List.find?_eq_some_iff_append.mpr
  exact ⟨by simp [ok,fit],before,after,parts,by intro other mem;have absent := skip other mem;simp_all⟩

theorem dispatch (s : State) (sender self addr val : Nat) (next : Runtime)
    (evaluated : let c := callContext sender self
      Stmt.eval 50000 model.core.table c (enter (CheckedWordCall.initial c s) addr val) shape.value=pure (.normal next)) :
    TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "burn") (callContext sender self) s [.word addr,.word val]=
      some (.returned {next.state with constructorOutput?:=none,rawReturnData?:=none} []) := by
  obtain ⟨f,found,params,returns,body⟩ := linked
  let c := callContext sender self
  let r := enter (CheckedWordCall.initial c s) addr val
  have frame : f.initialFrame? [.word addr,.word val]=some [("account",.word addr),("valueAttoRep",.word val)] := by
    unfold FunctionDef.initialFrame? FunctionDef.returnDefaultBindings
    rw [params,returns]
    simp [BindingDecl.bindArgs?,BindingDecl.bindArg?,Ty.coerceValue?]
  have accepts : f.acceptsValue c.value=true := by simp [c,callContext,FunctionDef.acceptsValue,Contract.context,wordEq]
  have start : f.evalBodyEntry 50000 model.core.table c s [.word addr,.word val]=
      some (Stmt.eval 50000 model.core.table c r f.body) := by
    unfold FunctionDef.evalBodyEntry
    rw [ite_eq_left accepts,frame]
    rfl
  unfold TypeCheck.CheckedContract.callTargetWithContext?
  rw [resolve _ _ _ _ _ found frame]
  change f.call? 50000 model.core.table c s [.word addr,.word val]=_
  unfold FunctionDef.call? FunctionDef.call
  rw [start,body]
  change Stmt.eval 50000 _ c r _=pure (.normal next) at evaluated
  rw [evaluated]
  change some (f.callBodyResult s (.normal next))=_
  simp [FunctionDef.callBodyResult,FunctionDef.collectReturns,returns,collectReturnBindings,collectReturnBindings.collect]

theorem publicBurn (s : State) (A : Nat → Prop) (b : Balances) (sender self addr val : Nat)
    (senderFit : sender<R) (authorized : s.immutable? "zoltar"=some (.word sender))
    (valid : addr<2^160) (nonzero : addr≠0) (seen : A addr) (sep : SlotSeparation A) (book : Books A s b)
    (enough : val≤balance addr b) (solvent : total b≤s.loadSlot theoretical.slot) (fit : s.loadSlot theoretical.slot<R) :
    ∃ post,TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "burn") (callContext sender self) s [.word addr,.word val]=
        some (.returned post []) ∧ Books A post (setBalance addr (balance addr b-val) b) ∧
        post.loadSlot theoretical.slot=s.loadSlot theoretical.slot-val := by
  let c := callContext sender self
  let base := CheckedWordCall.initial c s
  let start := (enter base addr val).pushScope.pushScope.pushScope
  have bound := lt_of_le_of_lt (le_trans (le_trans enough (balanceLE addr b)) solvent) fit
  obtain ⟨out,evaluated,_,books,observed⟩ := burnEffects 49980 c start A b addr val rfl rfl valid nonzero seen sep
    (Books.ofStorageEq (s:=s) rfl book) enough solvent fit rfl rfl
  have run := wrapAuthorized 49995 c base addr val bound senderFit rfl authorized out evaluated
  exact ⟨_,dispatch _ _ _ _ _ _ run,Books.ofStorageEq (s:=out.state) rfl books,observed⟩

theorem publicBurnBoth (s : State) (A : Nat → Prop) (b : Balances) (sender self addr val : Nat)
    (senderFit : sender<R) (authorized : s.immutable? "zoltar"=some (.word sender))
    (valid : addr<2^160) (nonzero : addr≠0) (seen : A addr) (sep : SlotSeparation A) (book : Books A s b)
    (enough : val≤balance addr b) (solvent : total b≤s.loadSlot theoretical.slot) (fit : s.loadSlot theoretical.slot<R) :
    ∃ post,TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "burn") (callContext sender self) s [.word addr,.word val]=
        some (.returned post []) ∧ Books A post (setBalance addr (balance addr b-val) b) ∧
        post.loadSlot theoretical.slot=s.loadSlot theoretical.slot-val ∧
        post.loadSlot circulating.slot=s.loadSlot circulating.slot-val := by
  obtain ⟨post,run,books,theory⟩ := publicBurn s A b sender self addr val senderFit authorized valid nonzero seen sep book enough solvent fit
  refine ⟨post,run,books,theory,?_⟩
  rw [books.issued,Inv39.burn addr val b enough,←book.issued]

#print axioms publicBurnBoth
end Rep039.Burn
