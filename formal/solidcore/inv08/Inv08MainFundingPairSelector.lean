import Inv08MainFundingPair
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory

theorem fundingRuntimeState (c : Context) (r : Runtime) (kind amount : Nat) (previous : MainFunding.Record) :
    (MainFunding.afterCall c r kind amount previous).state=MainFunding.finalState r.state kind amount previous := by
  change MainFunding.finalState (MainClone.post c r).state kind amount previous=_
  rw [MainCloneAuthority.postState]

theorem fundingResultStorage (c : Context) (state : State) (kind amount : Nat) (previous : MainFunding.Record) :
    (MainFunding.returnedState c state kind amount previous).storage=
      (MainFunding.finalState (MainFunding.entryState c state) kind amount previous).storage := by
  change (MainFunding.afterCall c (MainFunding.baseRuntime c state) kind amount previous).state.storage=_
  rw [fundingRuntimeState]
  rfl

theorem PairRep.purchaseSelector (h : PairRep state p) (n : Nat) (c : Context) (amount : Nat)
    (trace : Current.PairReachable p hp pp hr pr) (endFit : p.through+p.purchase.duration<2^48)
    (positive : 0<amount) (cap : p.purchase.outstanding+amount<2^128)
    (sep : Separated ⟨Current.addStream p.purchase amount,p.resolution⟩)
    (fields : c.storageFields=Inv08.model.core.context.storageFields) (zeroValue : c.value=0)
    (clone : MainClone.Clone c {state:=state,locals:=[]}) (clock : MainFunding.clockWord c=p.through) :
    Inv08.model.callTargetWithContextTree (n+65) (.selector 2102794451) c state [.word 0,.word amount]=
      some (pure (.returned (MainFunding.returnedState c state 0 amount (expectedRecord p.purchase)) [])) ∧
    PairRep (MainFunding.returnedState c state 0 amount (expectedRecord p.purchase))
      ⟨Current.addStream p.purchase amount,p.resolution⟩ ∧
    Current.PairReachable ⟨Current.addStream p.purchase amount,p.resolution⟩
      (hp++[⟨Current.nextId p.purchase,⟨p.through,amount⟩⟩]) pp hr pr := by
  have entry : PairRep (MainFunding.entryState c state) p := h.storage rfl
  exact ⟨h.purchase.fundingCall (kind:=0) n c amount (by decide) (Current.pair_components trace).1
      endFit positive cap (sep.scalarOf 0 (by decide)) fields zeroValue clone clock,
    (entry.fundPurchase amount trace endFit positive cap sep).storage (fundingResultStorage c state 0 amount _),
    Current.PairReachable.fundPurchase trace clock endFit positive cap⟩

theorem PairRep.resolutionSelector (h : PairRep state p) (n : Nat) (c : Context) (amount : Nat)
    (trace : Current.PairReachable p hp pp hr pr) (endFit : p.through+p.resolution.duration<2^48)
    (positive : 0<amount) (cap : p.resolution.outstanding+amount<2^128)
    (sep : Separated ⟨p.purchase,Current.addStream p.resolution amount⟩)
    (fields : c.storageFields=Inv08.model.core.context.storageFields) (zeroValue : c.value=0)
    (clone : MainClone.Clone c {state:=state,locals:=[]}) (clock : MainFunding.clockWord c=p.through) :
    Inv08.model.callTargetWithContextTree (n+65) (.selector 2102794451) c state [.word 1,.word amount]=
      some (pure (.returned (MainFunding.returnedState c state 1 amount (expectedRecord p.resolution)) [])) ∧
    PairRep (MainFunding.returnedState c state 1 amount (expectedRecord p.resolution))
      ⟨p.purchase,Current.addStream p.resolution amount⟩ ∧
    Current.PairReachable ⟨p.purchase,Current.addStream p.resolution amount⟩ hp pp
      (hr++[⟨Current.nextId p.resolution,⟨p.through,amount⟩⟩]) pr := by
  obtain ⟨_,resolution,shared⟩ := Current.pair_components trace
  have endFit' : p.resolution.through+p.resolution.duration<2^48 := by rw [shared];exact endFit
  have entry : PairRep (MainFunding.entryState c state) p := h.storage rfl
  exact ⟨h.resolution.fundingCall (kind:=1) n c amount (by decide) resolution
      endFit' positive cap (sep.scalarOf 1 (by decide)) fields zeroValue clone (clock.trans shared.symm),
    (entry.fundResolution amount trace endFit positive cap sep).storage (fundingResultStorage c state 1 amount _),
    by simpa only [Current.Pair.through,shared] using Current.PairReachable.fundResolution trace clock endFit positive cap⟩

end Inv08.MainHistory
