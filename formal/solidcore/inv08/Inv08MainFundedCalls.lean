import Inv08MainFundedHistory
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory

theorem checkpointAccounting (p : Current.Pair) (pp pr tm : Nat) :
    purchasePaid p pp tm+resolutionPaid p pr tm=pp+pr+(p.checkpoint tm).2 := by
  unfold purchasePaid resolutionPaid Current.Pair.checkpoint
  split
  · change pp+Current.preview p.purchase tm+(pr+Current.preview p.resolution tm)=
      pp+pr+(Current.preview p.purchase tm+Current.preview p.resolution tm)
    omega
  · omega

theorem PairRep.checkpointAccounting (h : PairRep state p) (trace : Current.PairReachable p hp pp hr pr)
    (sep : Separated p) (c : Context) :
    purchasePaid p pp (MainCheckpoint.clockWord c)+resolutionPaid p pr (MainCheckpoint.clockWord c)=
      pp+pr+MainCheckpoint.resultAmount c state := by
  rw [h.checkpointAmount sep trace c]
  exact Inv08.MainHistory.checkpointAccounting p pp pr _

/-- Actual successful calls, with cumulative amounts returned by payment selectors. -/
inductive ActualCalls (initial : Source.State) : Source.State → Nat → Prop
  | done : ActualCalls initial initial 0
  | silent {before after : Source.State} {paid : Nat} (prior : ActualCalls initial before paid) (c : Context)
      (fuel selector : Nat) (args : List Source.Value)
      (call : Inv08.model.callTargetWithContextTree fuel (.selector selector) c before args=
        some (pure (.returned after []))) : ActualCalls initial after paid
  | payment {before after : Source.State} {paid : Nat} (prior : ActualCalls initial before paid) (c : Context)
      (fuel selector : Nat) (args : List Source.Value) (amount : Nat)
      (call : Inv08.model.callTargetWithContextTree fuel (.selector selector) c before args=
        some (pure (.returned after [.word amount]))) : ActualCalls initial after (paid+amount)

theorem FundedHistory.executed (history : FundedHistory n initial state p hp pp hr pr) (sep : Separated p) :
    ActualCalls initial state (pp+pr) := by
  induction history with
  | start c dp dr zero fields zeroValue clone pf rf purchasePositive resolutionPositive fit =>
    exact .silent .done c (n+65) 3214721827 [.word dp,.word dr]
      (initializeSelector n c _ dp dr zero fields zeroValue clone pf rf purchasePositive resolutionPositive fit sep).1
  | purchase prior c amount fields zeroValue clone clock endFit positive cap ih =>
    have before := prior.represented sep.beforePurchase
    exact .silent (ih sep.beforePurchase) c (n+65) 2102794451 [.word 0,.word amount]
      (before.1.purchaseSelector n c amount before.2 endFit positive cap sep fields zeroValue clone clock).1
  | resolution prior c amount fields zeroValue clone clock endFit positive cap ih =>
    have before := prior.represented sep.beforeResolution
    exact .silent (ih sep.beforeResolution) c (n+65) 2102794451 [.word 1,.word amount]
      (before.1.resolutionSelector n c amount before.2 endFit positive cap sep fields zeroValue clone clock).1
  | checkpoint prior c fields zeroValue clone fit ih =>
    have beforeSep := sep.beforeCheckpoint
    have before := prior.represented beforeSep
    rw [before.1.checkpointAccounting before.2 beforeSep c]
    exact .payment (ih beforeSep) c (n+86) 3267675585 [] (MainCheckpoint.resultAmount c _)
      (MainCheckpoint.selectorCallWithContext n c _ fields zeroValue clone
        (before.1.checkpointReady before.2 fit (beforeSep.purchaseApart before.1)))

end Inv08.MainHistory
