import Inv08MainReleasePair
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory
open MainExpiry MainPreview

theorem Rep.storage (h : Rep before base p) (same : after.storage=before.storage) : Rep after base p := by
  have view := MainPublicRelease.viewStorage before after same base
  exact ⟨h.toFields.ofView view,view.through.trans h.through⟩

theorem PairRep.storage (h : PairRep before p) (same : after.storage=before.storage) : PairRep after p :=
  ⟨h.purchase.storage same,h.resolution.storage same⟩

theorem PairRep.value (h : PairRep state p) (sep : Separated p)
    (trace : Current.PairReachable p hp pp hr pr) (forward : p.through≤tm) :
    MainPublicRelease.value state tm=p.preview tm := by
  obtain ⟨purchase,resolution,clock⟩ := Current.pair_components trace
  have rf : p.resolution.through≤tm := by rw [clock];exact forward
  have middle := h.purchaseAfterResolution sep tm
  unfold MainPublicRelease.value Current.Pair.preview
  rw [middle.payout (Current.reachable_represents purchase) forward,
    h.resolution.payout (Current.reachable_represents resolution) rf]

theorem PairRep.checkpointAmount (h : PairRep state p) (sep : Separated p)
    (trace : Current.PairReachable p hp pp hr pr) (c : Context) :
    MainCheckpoint.resultAmount c state=(p.checkpoint (MainCheckpoint.clockWord c)).2 := by
  have clock : throughAt state=p.through := h.purchase.through
  unfold MainCheckpoint.resultAmount
  rw [clock]
  by_cases higher : p.through<MainCheckpoint.clockWord c
  · simp only [Current.Pair.checkpoint,higher,ite_true]
    exact h.value sep trace (Nat.le_of_lt higher)
  · simp only [Current.Pair.checkpoint,higher,ite_false]


theorem publicReleaseState (c : Context) (r : Runtime) (tm : Nat) :
    (MainPublicRelease.afterCall c r tm).state=MainPublicRelease.finalState r.state tm := rfl

theorem checkpointRuntimeState (c : Context) (r : Runtime) :
    (MainCheckpoint.afterCall c r).state=
      if throughAt r.state<MainCheckpoint.clockWord c then
        MainPublicRelease.finalState r.state (MainCheckpoint.clockWord c) else r.state := by
  unfold MainCheckpoint.afterCall
  split <;> simp only [publicReleaseState,MainCloneAuthority.postState]

theorem checkpointStorage (c : Context) (state : State) :
    (MainCheckpoint.returnedState c state).storage=
      (if throughAt state<MainCheckpoint.clockWord c then
        MainPublicRelease.finalState (MainCheckpoint.entryState c state) (MainCheckpoint.clockWord c)
      else MainCheckpoint.entryState c state).storage := by
  change (MainCheckpoint.afterCall c (MainCheckpoint.baseRuntime c state)).state.storage=_
  rw [checkpointRuntimeState]
  rfl

theorem PairRep.checkpoint (h : PairRep state p) (sep : Separated p)
    (trace : Current.PairReachable p hp pp hr pr) (c : Context) (fit : MainCheckpoint.clockWord c<2^48) :
    PairRep (MainCheckpoint.returnedState c state) (p.checkpoint (MainCheckpoint.clockWord c)).1 := by
  have entry : PairRep (MainCheckpoint.entryState c state) p := h.storage rfl
  have storage := checkpointStorage c state
  have clock : throughAt state=p.through := h.purchase.through
  rw [clock] at storage
  by_cases higher : p.through<MainCheckpoint.clockWord c
  · rw [ite_eq_left higher] at storage
    simp only [Current.Pair.checkpoint,ite_eq_left higher]
    exact (entry.release sep trace (Nat.le_of_lt higher) fit).storage storage
  · rw [ite_eq_right higher] at storage
    simp only [Current.Pair.checkpoint,ite_eq_right higher]
    exact entry.storage storage

end Inv08.MainHistory
