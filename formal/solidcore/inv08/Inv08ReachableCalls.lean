import Inv08FundedStep
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.FundingHistory
/-- Checked call of the public function `name` with fuel `n` and context `c` from state `s`. -/
abbrev StateCall (n : Nat) (name : String) (c : Context) (s : State) (args : List Value) :=
  TypeCheck.CheckedContract.callTargetWithContext? n model (.name name) c s args

/-- Conditions on the deployer's `initialize(tm, d)` call into a fresh clone. -/
structure Deployer (c : Context) (tm d : Nat) : Prop where
  /-- The context uses the generated storage layout. -/
  fields : c.storageFields=model.core.context.storageFields
  /-- The context uses the generated immutable layout. -/
  imms : c.immutableFields=model.core.context.immutableFields
  /-- The call carries no value. -/
  free : c.value=0
  /-- The sender fits in a word. -/
  sender : c.sender<R
  /-- The initial timestamp fits in `uint48`. -/
  time : tm<Packed.B
  /-- The duration fits in `uint48`. -/
  duration : d<Packed.B
  /-- The duration is positive. -/
  positive : 0<d
  /-- The initial timestamp is not in the future. -/
  current : tm≤EnvWord.blockTimestamp.eval c
  /-- The clone code has the 65-byte bound-clone length. -/
  size : (Authority.bytes c (Release.baseRuntime c (Initialize.fresh c.sender))).length=65
  /-- The bound authority address is nonzero. -/
  binding : Authority.prefixWord (Authority.bytes c (Release.baseRuntime c (Initialize.fresh c.sender))) 20≠0

/-- Conditions for an authorized call by the capital ledger. -/
structure Authorized (c : Context) (s : State) : Prop where
  /-- The context uses the generated storage layout. -/
  fields : c.storageFields=model.core.context.storageFields
  /-- The call carries no value. -/
  free : c.value=0
  /-- The clone code binds the caller as its authority. -/
  clone : Authority.Clone c (Release.baseRuntime c s)

/-- Reachable-state invariant for funding history `fs` under duration `d`. -/
structure ValidState (s : State) (d : Nat) (fs : List Funding) : Prop where
  /-- The state accounts for `fs` with the units vested by `releasedThrough` paid. -/
  funded : Funded s d fs
  /-- Each asset's outstanding plus deferred balance is below `2^128`. -/
  budget : Budgeted s

theorem carryResult {s t : State} {x y : List Value} {r : Option CallResult}
    (run : r=some (.returned s x)) (observed : r=some (.returned t y)) (v : ValidState s d fs) :
    ValidState t d fs := by
  cases Option.some.inj (run.symm.trans observed)
  exact v

theorem initBudget (c : Context) (tm d : Nat) : Budgeted (Initialize.output c (Initialize.fresh c.sender) tm d) := by
  let s := Release.entryState c (Initialize.fresh c.sender)
  exact budgetTransport (initializeStorage s tm d) _ rfl (genesisBudget s tm d (Initialize.freshSlot c))

theorem onInitialize (n : Nat) (c : Context) (tm d : Nat) (dep : Deployer c tm d) (sep : Separated 0)
    (returned : StateCall (n+42) "initialize" c (Initialize.fresh c.sender) [.word tm,.word d]=some (.returned out [])) :
    ValidState out d [] := by
  have run := Initialize.generated n c tm d dep.free dep.fields dep.imms dep.sender dep.time dep.duration dep.positive dep.current dep.size dep.binding
  apply carryResult run returned
  exact ⟨fundedGenesis _ _ _ dep.time dep.duration dep.positive sep,
    initBudget c tm d⟩

theorem onRelease (n : Nat) (c : Context) (v : ValidState s d fs) (auth : Authorized c s) (tm : Nat)
    (tf : tm<Packed.B) (fwd : stored s .through≤tm) (current : tm≤EnvWord.blockTimestamp.eval c) (sep : Separated fs.length)
    (returned : StateCall (n+70) "release" c s [.word tm]=some (.returned out outputs)) :
    ValidState out d fs := by
  have ok := ready v.funded.accounts tm tf fwd
  have run := Release.release n c s tm auth.fields auth.free auth.clone ok current
  apply carryResult run returned
  exact ⟨fundedRelease v.funded c tm tf fwd sep,budgetTransport _ _ (Release.outputStorage c s tm) (releaseBudget s tm ok v.budget)⟩
end Inv08.FundingHistory
