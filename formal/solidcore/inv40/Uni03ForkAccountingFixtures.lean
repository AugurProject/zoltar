import Uni03ForkAccountingCurrent
open SolidCore.Solidity.Source
namespace Uni03
private def fixture (supply threshold divisor : Nat) : Option (List Nat) := do
  let c := {model.core.context with sender:=7,blockEnv:={model.core.context.blockEnv with timestamp:=100}}
  let state := (State.empty.storeSlot 42 123).storeImmutable "forkBurnDivisor" (.word divisor)
  let r : Runtime := {state,locals:=[[ ("universeId",.word 9),("questionId",.word 11),
    ("theoreticalSupplyAttoRep",.word supply),("forkThresholdAttoRep",.word threshold) ]]}
  match SolI.runWith [] (Stmt.evalList 1 model.core.table c r tail) with
  | .ok (.normal post) =>
    let event ← post.state.events[0]?
    let values ← event.data.mapM fun v => match v with | .word n => some n | _ => none
    let some (.word localSupply) := post.lookupLocal? "theoreticalSupplyAttoRep" | none
    let some (.word localCredit) := post.lookupLocal? "migrationRepBalanceAttoRep" | none
    return [post.state.loadSlot (snapshotSlot 9),post.state.loadSlot (migrationSlot 7 9),
      post.state.loadSlot 42,localSupply,localCredit,post.state.events.length,event.topics.length,event.dataBytes.length] ++ values
  | _ => none

set_option maxHeartbeats 0 in
theorem fixtures :
    fixture 0 0 5=some [0,0,123,0,0,1,4,128,100,0,0,0] ∧
    fixture 100 20 5=some [96,16,123,80,16,1,4,128,100,20,16,80] ∧
    fixture 101 21 5=some [97,17,123,80,17,1,4,128,100,21,17,80] ∧
    fixture 4 4 5=some [4,4,123,0,4,1,4,128,100,4,4,0] ∧
    fixture 100 20 20=some [99,19,123,80,19,1,4,128,100,20,19,80] := by
  refine ⟨?_,?_,?_,?_,?_⟩ <;> native_decide
end Uni03
