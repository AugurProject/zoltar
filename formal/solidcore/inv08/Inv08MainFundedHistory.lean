import Inv08MainFundingPairSelector
import Inv08MainInitializeRepresentation
import Inv08MainHistoryBalances
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory

def purchasePaid (p : Current.Pair) (paid tm : Nat) :=
  if p.through<tm then paid+Current.preview p.purchase tm else paid

def resolutionPaid (p : Current.Pair) (paid tm : Nat) :=
  if p.through<tm then paid+Current.preview p.resolution tm else paid

theorem checkpointTrace (trace : Current.PairReachable p hp pp hr pr) (fit : tm<2^48) :
    Current.PairReachable (p.checkpoint tm).1 hp (purchasePaid p pp tm) hr (resolutionPaid p pr tm) := by
  unfold Current.Pair.checkpoint purchasePaid resolutionPaid
  split
  · exact Current.PairReachable.pay trace (Nat.le_of_lt (by assumption)) (wallTime:=tm) le_rfl fit
  · exact trace

theorem Separated.mono (sep : Separated after)
    (bounds : ∀ kind,kind<2 → lastOf before kind≤lastOf after kind) : Separated before := by
  refine ⟨?_,?_⟩
  · intro kind valid id bound field small slot slotBound
    exact sep.scalar kind valid id (bound.trans (bounds kind valid)) field small slot slotBound
  · intro kind valid id bound field small other otherValid j hj offset off different
    exact sep.records kind valid id (bound.trans (bounds kind valid)) field small
      other otherValid j (hj.trans (bounds other otherValid)) offset off different

theorem Separated.beforePurchase (sep : Separated ⟨Current.addStream p.purchase amount,p.resolution⟩) :
    Separated p := by
  apply sep.mono
  intro kind _valid
  by_cases zero : kind=0
  · subst kind
    exact nextMonotone p.purchase
  · simp only [lastOf,ite_eq_right zero]
    exact le_rfl

theorem Separated.beforeResolution (sep : Separated ⟨p.purchase,Current.addStream p.resolution amount⟩) :
    Separated p := by
  apply sep.mono
  intro kind _valid
  by_cases zero : kind=0
  · subst kind
    exact le_rfl
  · simp only [lastOf,ite_eq_right zero]
    exact nextMonotone p.resolution

theorem Separated.beforeCheckpoint (sep : Separated (p.checkpoint tm).1) : Separated p := by
  unfold Current.Pair.checkpoint at sep
  split at sep
  · exact ⟨sep.scalar,sep.records⟩
  · exact sep

/-- Canonically initialized current selector histories. Funding may reuse budget after checkpoints.
    Separation is finite for each stored prefix; it never asserts global hash injectivity. -/
inductive FundedHistory (n : Nat) (initial : Source.State) :
    Source.State → Current.Pair → List Current.Deposit → Nat → List Current.Deposit → Nat → Prop
  | start (c : Context) (dp dr : Nat) (zero : ZeroStorage initial)
      (fields : c.storageFields=Inv08.model.core.context.storageFields) (zeroValue : c.value=0)
      (clone : MainClone.Clone c {state:=initial,locals:=[]})
      (pf : dp<2^48) (rf : dr<2^48) (purchasePositive : 0<dp) (resolutionPositive : 0<dr)
      (fit : MainInitialize.clockWord c<2^48) :
      FundedHistory n initial (MainInitialize.returnedState c initial dp dr)
        (Current.Pair.genesis dp dr (MainInitialize.clockWord c)) [] 0 [] 0
  | purchase (prior : FundedHistory n initial state p hp pp hr pr) (c : Context) (amount : Nat)
      (fields : c.storageFields=Inv08.model.core.context.storageFields) (zeroValue : c.value=0)
      (clone : MainClone.Clone c {state:=state,locals:=[]}) (clock : MainFunding.clockWord c=p.through)
      (endFit : p.through+p.purchase.duration<2^48) (positive : 0<amount)
      (cap : p.purchase.outstanding+amount<2^128) :
      FundedHistory n initial (MainFunding.returnedState c state 0 amount (expectedRecord p.purchase))
        ⟨Current.addStream p.purchase amount,p.resolution⟩
        (hp++[⟨Current.nextId p.purchase,⟨p.through,amount⟩⟩]) pp hr pr
  | resolution (prior : FundedHistory n initial state p hp pp hr pr) (c : Context) (amount : Nat)
      (fields : c.storageFields=Inv08.model.core.context.storageFields) (zeroValue : c.value=0)
      (clone : MainClone.Clone c {state:=state,locals:=[]}) (clock : MainFunding.clockWord c=p.through)
      (endFit : p.through+p.resolution.duration<2^48) (positive : 0<amount)
      (cap : p.resolution.outstanding+amount<2^128) :
      FundedHistory n initial (MainFunding.returnedState c state 1 amount (expectedRecord p.resolution))
        ⟨p.purchase,Current.addStream p.resolution amount⟩ hp pp
        (hr++[⟨Current.nextId p.resolution,⟨p.through,amount⟩⟩]) pr
  | checkpoint (prior : FundedHistory n initial state p hp pp hr pr) (c : Context)
      (fields : c.storageFields=Inv08.model.core.context.storageFields) (zeroValue : c.value=0)
      (clone : MainClone.Clone c {state:=state,locals:=[]}) (fit : MainCheckpoint.clockWord c<2^48) :
      FundedHistory n initial (MainCheckpoint.returnedState c state) (p.checkpoint (MainCheckpoint.clockWord c)).1
        hp (purchasePaid p pp (MainCheckpoint.clockWord c)) hr (resolutionPaid p pr (MainCheckpoint.clockWord c))

theorem FundedHistory.represented (history : FundedHistory n initial state p hp pp hr pr) (sep : Separated p) :
    PairRep state p ∧ Current.PairReachable p hp pp hr pr := by
  induction history with
  | start c dp dr zero fields zeroValue clone pf rf purchasePositive resolutionPositive fit =>
    have result := initializeSelector n c _ dp dr zero fields zeroValue clone pf rf purchasePositive resolutionPositive fit sep
    exact result.2
  | purchase prior c amount fields zeroValue clone clock endFit positive cap ih =>
    have before := ih sep.beforePurchase
    have result := before.1.purchaseSelector n c amount before.2 endFit positive cap sep fields zeroValue clone clock
    exact result.2
  | resolution prior c amount fields zeroValue clone clock endFit positive cap ih =>
    have before := ih sep.beforeResolution
    have result := before.1.resolutionSelector n c amount before.2 endFit positive cap sep fields zeroValue clone clock
    exact result.2
  | checkpoint prior c fields zeroValue clone fit ih =>
    have beforeSep := sep.beforeCheckpoint
    have before := ih beforeSep
    exact ⟨before.1.checkpoint beforeSep before.2 c fit,checkpointTrace before.2 fit⟩

end Inv08.MainHistory
