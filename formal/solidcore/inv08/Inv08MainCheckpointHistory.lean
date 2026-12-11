import Inv08MainCheckpointRepresentation
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory

theorem Separated.checkpoint (sep : Separated p) (tm : Nat) : Separated (p.checkpoint tm).1 := by
  unfold Current.Pair.checkpoint
  split
  · exact ⟨sep.scalar,sep.records⟩
  · exact sep

theorem reachableCheckpoint (trace : Current.PairReachable p hp pp hr pr) (fit : tm<2^48) :
    ∃ pp' pr',Current.PairReachable (p.checkpoint tm).1 hp pp' hr pr' := by
  unfold Current.Pair.checkpoint
  split
  · exact ⟨_,_,Current.PairReachable.pay trace (Nat.le_of_lt (by assumption)) (wallTime:=tm) le_rfl fit⟩
  · exact ⟨pp,pr,trace⟩

/-- Actual current selector calls, including both clone-authority executions on advancing calls. -/
inductive SelectorHistory (n : Nat) : Source.State → List Nat → Source.State → Nat → Prop
  | done : SelectorHistory n state [] state 0
  | step (c : Context)
      (fields : c.storageFields=Inv08.model.core.context.storageFields)
      (zeroValue : c.value=0) (clone : MainClone.Clone c {state:=state,locals:=[]})
      (fit : MainCheckpoint.clockWord c<2^48)
      (tail : SelectorHistory n (MainCheckpoint.returnedState c state) times final total) :
      SelectorHistory n state (MainCheckpoint.clockWord c::times) final
        (MainCheckpoint.resultAmount c state+total)

theorem SelectorHistory.refines (calls : SelectorHistory n state times final total)
    (h : PairRep state p) (sep : Separated p) (trace : Current.PairReachable p hp pp hr pr) :
    PairRep final (p.run times).1 ∧ total=(p.run times).2 := by
  induction calls generalizing p pp pr with
  | done => exact ⟨h,rfl⟩
  | step c fields zeroValue clone fit tail ih =>
    obtain ⟨pp',pr',next⟩ := reachableCheckpoint trace fit
    have after := h.checkpoint sep trace c fit
    obtain ⟨rep,amount⟩ := ih after (sep.checkpoint _) next
    refine ⟨rep,?_⟩
    change MainCheckpoint.resultAmount c _+_= (p.checkpoint (MainCheckpoint.clockWord c)).2+_
    rw [h.checkpointAmount sep trace c,amount]

/-- The trace records actual successful generated-selector evaluations, not a second release model. -/
inductive Executed (n : Nat) : Source.State → List Nat → Source.State → Nat → Prop
  | done : Executed n state [] state 0
  | step (c : Context) {middle : Source.State} {amount : Nat}
      (call : Inv08.model.callTargetWithContextTree (n+86) (.selector 3267675585) c state []=
        some (pure (.returned middle [.word amount])))
      (tail : Executed n middle times final total) :
      Executed n state (MainCheckpoint.clockWord c::times) final (amount+total)

theorem SelectorHistory.executed (calls : SelectorHistory n state times final total)
    (h : PairRep state p) (sep : Separated p) (trace : Current.PairReachable p hp pp hr pr) :
    Executed n state times final total := by
  induction calls generalizing p pp pr with
  | done => exact .done
  | step c fields zeroValue clone fit tail ih =>
    obtain ⟨pp',pr',next⟩ := reachableCheckpoint trace fit
    exact .step c (MainCheckpoint.selectorCallWithContext n c _ fields zeroValue clone
      (h.checkpointReady trace fit (sep.purchaseApart h)))
      (ih (h.checkpoint sep trace c fit) (sep.checkpoint _) next)

theorem SelectorHistory.frequency (calls : SelectorHistory n state times final total)
    (h : PairRep state p) (sep : Separated p) (trace : Current.PairReachable p hp pp hr pr)
    (schedule : Current.Schedule p.through times stop) : total=p.preview stop :=
  (calls.refines h sep trace).2.trans (Current.pairCheckpointFrequency trace schedule)

theorem SelectorHistory.subdivisions (a : SelectorHistory n state first finalA amountA)
    (b : SelectorHistory m state second finalB amountB) (h : PairRep state p) (sep : Separated p)
    (trace : Current.PairReachable p hp pp hr pr)
    (sa : Current.Schedule p.through first stop) (sb : Current.Schedule p.through second stop) :
    amountA=amountB := (a.frequency h sep trace sa).trans (b.frequency h sep trace sb).symm

theorem SelectorHistory.fullVesting (calls : SelectorHistory n state times final total)
    (h : PairRep state p) (sep : Separated p) (trace : Current.PairReachable p hp pp hr pr)
    (schedule : Current.Schedule p.through times stop)
    (purchaseExpiry : Current.ends p.purchase p.purchase.last≤stop)
    (resolutionExpiry : Current.ends p.resolution p.resolution.last≤stop) :
    pp+pr+total=Inv08.totalRate (Current.streams hp)+Inv08.totalRate (Current.streams hr) ∧
      MainRelease.outstandingAt final 1=0 ∧ MainRelease.outstandingAt final 5=0 := by
  obtain ⟨rep,amount⟩ := calls.refines h sep trace
  obtain ⟨paid,zeroP,zeroR⟩ := Current.pairFullVesting trace schedule purchaseExpiry resolutionExpiry
  exact ⟨by rw [amount];exact paid,rep.purchase.outstanding.trans zeroP,rep.resolution.outstanding.trans zeroR⟩

theorem SelectorHistory.verifiedFrequency (calls : SelectorHistory n state times final total)
    (h : PairRep state p) (sep : Separated p) (trace : Current.PairReachable p hp pp hr pr)
    (schedule : Current.Schedule p.through times stop) :
    Executed n state times final total ∧ total=p.preview stop :=
  ⟨calls.executed h sep trace,calls.frequency h sep trace schedule⟩

end Inv08.MainHistory
