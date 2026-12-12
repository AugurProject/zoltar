import Uni03ForkAccountingCurrent
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Uni03

theorem orderedReadback (s : State) (owner uid supply threshold d : Nat) (S : supply<R) (enough : threshold≤supply)
    (separate : Shared.norm (snapshotSlot uid)≠Shared.norm (migrationSlot owner uid)) :
    let post := (s.storeSlot (snapshotSlot uid) (snapshot supply threshold d)).storeSlot (migrationSlot owner uid) (credit threshold d)
    post.loadSlot (snapshotSlot uid)=supply-haircut threshold d ∧
    post.loadSlot (migrationSlot owner uid)=credit threshold d := by
  have T : threshold<R := lt_of_le_of_lt enough S
  have snap : Shared.norm (snapshot supply threshold d)=snapshot supply threshold d := Nat.mod_eq_of_lt (snapshotFits supply threshold d S enough)
  have mig : Shared.norm (credit threshold d)=credit threshold d := Nat.mod_eq_of_lt (creditFits threshold d T)
  constructor
  · rw [Inv08.slotAfter,ite_eq_right (Ne.symm separate),Inv08.slotAfter,ite_eq_left rfl,snap]
    exact snapshotExact supply threshold d enough
  · rw [Inv08.slotAfter,ite_eq_left rfl,mig]

theorem orderedFrame (s : State) (owner uid supply threshold d key : Nat)
    (snapshotSeparate : Shared.norm (snapshotSlot uid)≠Shared.norm key)
    (migrationSeparate : Shared.norm (migrationSlot owner uid)≠Shared.norm key) :
    ((s.storeSlot (snapshotSlot uid) (snapshot supply threshold d)).storeSlot
      (migrationSlot owner uid) (credit threshold d)).loadSlot key=s.loadSlot key := by
  rw [Inv08.slotAfter,ite_eq_right migrationSeparate,Inv08.slotAfter,ite_eq_right snapshotSeparate]

theorem physicalAccounting (fuel : Nat) (c : Context) (r : Runtime) (uid question supply threshold d : Nat)
    (U : uid<2^248) (S : supply<R) (enough : threshold≤supply) (D : d<R) (minimum : 5≤d)
    (fields : c.storageFields=model.core.context.storageFields)
    (decls : c.eventDecls=model.core.context.eventDecls) (ownerFits : abiAddressFits c.sender)
    (uidLook : r.lookupLocal? "universeId"=some (.word uid))
    (questionLook : r.lookupLocal? "questionId"=some (.word question))
    (supplyLook : r.lookupLocal? "theoreticalSupplyAttoRep"=some (.word supply))
    (thresholdLook : r.lookupLocal? "forkThresholdAttoRep"=some (.word threshold))
    (stored : r.loadImmutableField c "forkBurnDivisor"=pure (.word d))
    (separate : Shared.norm (snapshotSlot uid)≠Shared.norm (migrationSlot c.sender uid)) :
    ∃ post, Stmt.evalList (fuel+1) model.core.table c r tail=pure (.normal post) ∧
      post.state.loadSlot (snapshotSlot uid)=supply-haircut threshold d ∧
      post.state.loadSlot (migrationSlot c.sender uid)=credit threshold d ∧
      (∀ key, Shared.norm (snapshotSlot uid)≠Shared.norm key → Shared.norm (migrationSlot c.sender uid)≠Shared.norm key →
        post.state.loadSlot key=r.state.loadSlot key) ∧
      4*threshold≤5*credit threshold d := by
  obtain ⟨post,run,storage,_,_,_,ratio⟩ := accountingSuffix fuel c r uid question supply threshold d U S enough D minimum
    (currentLayout c fields) (currentEvent c decls) ownerFits uidLook questionLook supplyLook thresholdLook stored
  have reads (key : Nat) : post.state.loadSlot key=
      ((r.state.storeSlot (snapshotSlot uid) (snapshot supply threshold d)).storeSlot
        (migrationSlot c.sender uid) (credit threshold d)).loadSlot key := by
    simp only [State.loadSlot,storage]
  obtain ⟨snapshotRead,migrationRead⟩ := orderedReadback r.state c.sender uid supply threshold d S enough separate
  refine ⟨post,run,(reads _).trans snapshotRead,(reads _).trans migrationRead,?_,ratio⟩
  intro key snapshotSeparate migrationSeparate
  exact (reads key).trans (orderedFrame r.state c.sender uid supply threshold d key snapshotSeparate migrationSeparate)

#print axioms orderedReadback
#print axioms physicalAccounting
end Uni03
