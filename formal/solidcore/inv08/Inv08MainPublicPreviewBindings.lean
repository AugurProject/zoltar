import Inv08MainPublicPreviewShape
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainPublicPreview
open MainExpiry MainPreview
private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl

theorem bindSchedule (c : Context) (r : Runtime) (i : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (inside : i<2) :
    r.bindStorageRef c (.field "schedules") [.word i]=.ok (scheduleRef (memberSlot 1 (i*4))) := by
  have fit : i<R := lt_trans inside (by decide)
  have norm : Shared.norm i=i := Nat.mod_eq_of_lt fit
  have lookup : c.storageField? "schedules"=some schedulesField := by
    change c.storageFields.find? _=_
    rw [fields]
    exact schedulesRegistered
  have element : fixedArrayLayoutStorageSlotAndLayout? 1 i scheduleLayout=
      some (memberSlot 1 (i*4),scheduleLayout) := by
    unfold fixedArrayLayoutStorageSlotAndLayout?
    rw [norm]
    change some (normWord (Shared.norm 1+i*scheduleLayout.slotSpan),scheduleLayout)=_
    rw [scheduleSpan]
    rfl
  have path : r.resolveStorageBasePath c (.field "schedules") [.word i]=
      .ok (memberSlot 1 (i*4),scheduleLayout) := by
    norm_num [Runtime.resolveStorageBasePath,Runtime.storageBaseAnchor,lookup,schedulesField,
      State.resolveStoragePathSlot,Value.expectWord,norm,Nat.not_le_of_gt inside,element,Bind.bind,Except.bind]
    change r.state.resolveStoragePathSlot 1 (.fixedArray 2 scheduleLayout) [.word i]=_
    simp [State.resolveStoragePathSlot,Value.expectWord,norm,Nat.not_le_of_gt inside,element,Bind.bind,Except.bind]
  simp only [Runtime.bindStorageRef,path,Bind.bind,Except.bind,scheduleRef]

theorem fixedIndexRead (c : Context) (r : Runtime) (i : Nat) (fit : i<R) :
    Inv40.Reads c r (fixedIndex i).value i := by
  intro fuel enough
  change 4≤fuel at enough
  obtain ⟨n,rfl⟩ := Nat.exists_eq_add_of_le enough
  rw [Nat.add_comm]
  change Expr.evalFuel (n+4) c r (.ternary (.word 1) (.word i) (.word i))=_
  rw [Expr.evalFuel,Expr.evalFuel]
  simp only [pb]
  change Expr.evalFuel (n+3) c r (.word i)=_
  rw [Expr.evalFuel,show normWord i=i from Nat.mod_eq_of_lt fit]

theorem aliasEval (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (i : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (inside : i<2) :
    (aliasSchedule i).value.eval (n+1) t c r=
      pure (.normal (r.declareLocal a0 (scheduleRef (memberSlot 1 (i*4))))) := by
  have args : Expr.evalList c r [(fixedIndex i).value]=pure ([.word i],r) := by
    change Expr.evalListFuel (4+1+1) c r [(fixedIndex i).value]=_
    rw [Expr.evalListFuel,fixedIndexRead c r i (lt_trans inside (by decide)) _ (by change 4≤5;decide)]
    simp only [pb,Expr.evalListFuel]
  change Stmt.eval _ _ _ _ (.storageAliasPath a0 "schedules" [(fixedIndex i).value])=_
  rw [Stmt.eval]
  dsimp only
  rw [args]
  change (match r.bindStorageRef c (.field "schedules") [.word i] with
    | .ok ref => (pure (.normal (r.declareLocal a0 ref)) : SolI Result)
    | .error err => pure (.reverted r err))=_
  rw [bindSchedule c r i fields inside]

#print axioms bindSchedule
end Inv08.MainPublicPreview
