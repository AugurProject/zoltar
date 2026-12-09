import Inv08Model
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Inv08
/-- The fee-stream clone at address 2: the 45-byte forwarder followed by one bound word,
    the capital ledger, here address 1, which is also the caller. -/
def ctx (t : Nat) : Source.Context :=
  let orig := model.core.context
  {orig with self := 2,sender := 1,accountCodes := [(2,List.replicate 76 0 ++ [1])],
             blockEnv := {orig.blockEnv with timestamp := t}}
def action (s : Source.State) (t : Nat) (name : String) (args : List Nat) :=
  TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name name) (ctx t) s (args.map Source.Value.word)
/-- Both schedules vest over seven seconds from time zero. -/
def initial : Option Source.State := do
  let .returned initialized [] ← action Source.State.empty 0 "initialize" [7,7] | none
  return initialized
def sampleReleases (times : List Nat) : Option Nat := do
  let .returned funded _ ← action (← initial) 0 "addStream" [0,11] | none
  let (_,eth) ← times.foldlM (fun (st,e) t => do
    let .returned next [.word a] ← action st t "release" [t] | none
    return (next,e+a)) (funded,0)
  return eth
theorem oneStream : sampleReleases [3,5,7] = some 11 ∧ sampleReleases [7] = some 11 := by
  native_decide
end Inv08
