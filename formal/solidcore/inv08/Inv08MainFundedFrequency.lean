import Inv08MainFundedCalls
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory

/-- Current INV-08: actual initialized funding histories and any two admissible fixed-funding subdivisions. -/
theorem checkpointFrequency (history : FundedHistory n initial state p hp pp hr pr) (sep : Separated p)
    (a : SelectorHistory m state first finalA amountA) (b : SelectorHistory k state second finalB amountB)
    (sa : Current.Schedule p.through first stop) (sb : Current.Schedule p.through second stop) :
    ActualCalls initial state (pp+pr) ∧ Executed m state first finalA amountA ∧
    Executed k state second finalB amountB ∧ amountA=amountB ∧
    MainRelease.outstandingAt finalA 1=MainRelease.outstandingAt finalB 1 ∧
    MainRelease.outstandingAt finalA 5=MainRelease.outstandingAt finalB 5 ∧
    MainPreview.cursorAt finalA 1=MainPreview.cursorAt finalB 1 ∧
    MainPreview.cursorAt finalA 5=MainPreview.cursorAt finalB 5 := by
  obtain ⟨rep,trace⟩ := history.represented sep
  exact ⟨history.executed sep,a.executed rep sep trace,b.executed rep sep trace,
    a.subdivisions b rep sep trace sa sb,a.balances b rep sep trace sa sb⟩

/-- All individually successful deposits have vested after both final expiries, including prior returned payments. -/
theorem fullVesting (history : FundedHistory n initial state p hp pp hr pr) (sep : Separated p)
    (calls : SelectorHistory m state times final amount) (schedule : Current.Schedule p.through times stop)
    (purchaseExpiry : Current.ends p.purchase p.purchase.last≤stop)
    (resolutionExpiry : Current.ends p.resolution p.resolution.last≤stop) :
    ActualCalls initial state (pp+pr) ∧ Executed m state times final amount ∧
    pp+pr+amount=Inv08.totalRate (Current.streams hp)+Inv08.totalRate (Current.streams hr) ∧
    MainRelease.outstandingAt final 1=0 ∧ MainRelease.outstandingAt final 5=0 := by
  obtain ⟨rep,trace⟩ := history.represented sep
  exact ⟨history.executed sep,calls.executed rep sep trace,
    calls.fullVesting rep sep trace schedule purchaseExpiry resolutionExpiry⟩

/-- An advancing actual checkpoint leaves each schedule's fractional numerator in its physical cursor. -/
theorem retainedRemainder (history : FundedHistory n initial state p hp pp hr pr) (sep : Separated p)
    (c : Context) (fields : c.storageFields=Inv08.model.core.context.storageFields) (zeroValue : c.value=0)
    (clone : MainClone.Clone c {state:=state,locals:=[]}) (fit : MainCheckpoint.clockWord c<2^48)
    (advance : p.through<MainCheckpoint.clockWord c) :
    Inv08.model.callTargetWithContextTree (n+86) (.selector 3267675585) c state []=
      some (pure (.returned (MainCheckpoint.returnedState c state) [.word (MainCheckpoint.resultAmount c state)])) ∧
    (Inv08.integral p.purchase.duration (MainCheckpoint.clockWord c) (Current.streams hp)-
      MainPreview.cursorAt (MainCheckpoint.returnedState c state) 1=
      (Inv08.integral p.purchase.duration (MainCheckpoint.clockWord c) (Current.streams hp)-
        MainPreview.cursorAt state 1)%p.purchase.duration) ∧
    (Inv08.integral p.resolution.duration (MainCheckpoint.clockWord c) (Current.streams hr)-
      MainPreview.cursorAt (MainCheckpoint.returnedState c state) 5=
      (Inv08.integral p.resolution.duration (MainCheckpoint.clockWord c) (Current.streams hr)-
        MainPreview.cursorAt state 5)%p.resolution.duration) := by
  obtain ⟨rep,trace⟩ := history.represented sep
  have after := rep.checkpoint sep trace c fit
  rw [Current.Pair.checkpoint,ite_eq_left advance] at after
  have remainder := Current.pairRetainedRemainder trace (Nat.le_of_lt advance)
  refine ⟨MainCheckpoint.selectorCallWithContext n c state fields zeroValue clone
    (rep.checkpointReady trace fit (sep.purchaseApart rep)),?_,?_⟩
  · rw [after.purchase.cursor,rep.purchase.cursor]
    exact remainder.1
  · rw [after.resolution.cursor,rep.resolution.cursor]
    exact remainder.2

end Inv08.MainHistory
