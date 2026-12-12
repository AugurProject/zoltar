import Inv08Scenario
open SolidCore.Solidity.Source
namespace Inv08
def checkpointAmounts (st : State) (times : List Nat) : Option (State × Nat) :=
  times.foldlM (fun (s,e) t => do
    let .returned next [.word a] ← action s t "release" [t] | none
    return (next,e+a)) (st,0)
/-- A purchase stream funded at time zero, then purchase and resolution streams funded at
    time two after a checkpoint. Every stream vests in full by time nine. -/
def staggered (times : List Nat) : Option Nat := do
  let .returned first _ ← action (← initial) 0 "addStream" [0,11] | none
  let (middle,eth) ← checkpointAmounts first [2]
  let .returned next _ ← action middle 2 "addStream" [0,5] | none
  let .returned both _ ← action next 2 "addStream" [1,3] | none
  let (_,later) ← checkpointAmounts both times
  return eth+later
theorem splitExample : staggered [3,6,7,8,9] = some 19 ∧ staggered [9] = some 19 := by native_decide
end Inv08
