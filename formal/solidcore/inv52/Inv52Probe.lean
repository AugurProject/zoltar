import Inv52
import Inv52ProbeInput

namespace Inv52.Probe
open SolidCore.Solidity

private def call (c : TypeCheck.CheckedContract) (state : Source.State) (name : String)
    (args expected : List Nat) : IO Source.State :=
  match TypeCheck.CheckedContract.callFunctionWithContext 2000 c name c.core.context state
      (args.map Source.Value.word) with
  | .ok (.returned next results) => do
    unless results.mapM Source.Value.asWord? == some expected do
      throw (IO.userError s!"Wrong result for {name} {args}: {repr results}, expected {expected}")
    pure next
  | .ok (.reverted _ why) => throw (IO.userError s!"Revert in {name} {args}: {repr why}")
  | .error e => throw (IO.userError (reprStr e))

private def checkExecution : IO Unit := do
  let c ← match TypeCheck.CheckedInput.contract Inv52ProbeInput.importedSourceUnit "HistoryProbe" with
    | .ok c => pure c
    | .error e => throw (IO.userError (reprStr e))
  let .ok (.returned init _) := TypeCheck.CheckedContract.construct 2000 c Source.State.empty []
    | throw (IO.userError "Constructor failed")
  let mut state := init
  let mut model := empty
  -- Two leaves followed by two independent joins of the same pair, then a leaf
  -- on the first join. The second join uses a timestamp below the first join.
  for (head, stamp, val) in ([(0,10,101), (1,20,102), (2,30,103), (2,25,104), (3,35,105)] :
      List (Nat × Nat × Nat)) do
    let some updated := append model head stamp val
      | throw (IO.userError "Unexpected rejected fixture append")
    model := updated
    state ← call c state "put" [head, stamp, val] [model.lastId]
    for id in [:model.lastId + 1] do
      let node := model.nodes id
      let _ ← call c state "row" [id]
        [node.timestamp, node.size, node.left, node.right, node.next, node.value]
      for deadline in [0, 10, 11, 20, 21, 25, 26, 30, 31, 35, 36, 2^48 - 1] do
        let some result := ceiling model id deadline | throw (IO.userError "Lookup ran out of fuel")
        let _ ← call c state "get" [id, deadline] [result]
  IO.println "Checked execution matched node rows and ceiling results across sibling joins"

#eval checkExecution

end Inv52.Probe
