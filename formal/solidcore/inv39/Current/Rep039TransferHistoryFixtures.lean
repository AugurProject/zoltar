import Rep039RecordTransferHistory
open SolidCore.Solidity.Source Inv32Division
namespace Rep039.TransferHistory
open Inv39
private def footprint (account : Nat) := account=1 ∨ account=2
private instance : DecidablePred footprint := fun account=>inferInstanceAs (Decidable (account=1 ∨ account=2))
private def initial (cap supply holder : Nat) :=
  ((((State.empty.storeSlot theoretical.slot cap).storeSlot circulating.slot supply).storeSlot (balanceSlot 1) holder).storeSlot 42 123)
    |>.storeImmutable "zoltar" (.word 9)
private def inMint (account amount : Nat) : Input := .prior ⟨.mint,account,amount,9,100,0⟩
private def inBurn (account amount : Nat) : Input := .prior ⟨.burn,account,amount,9,100,0⟩
private def transfer (sender recipient amount : Nat) : Input := .transfer sender recipient amount 100 0
private def burned : Change → Nat | .burn amount=>amount | _=>0
private def fixture (cap supply holder : Nat) (inputs : List Input) : Option (List Nat) := do
  let run ← trace footprint (initial cap supply holder) [(1,holder)] inputs
  return [run.state.loadSlot theoretical.slot,run.state.loadSlot circulating.slot,
    run.state.loadSlot (balanceSlot 1),run.state.loadSlot (balanceSlot 2),run.state.loadSlot 42,
    run.state.events.length,(run.changes.map Change.minted).sum,(run.changes.map burned).sum,run.changes.length]

set_option maxHeartbeats 0 in
/-- Actual transfer/mint/burn traces; the last observation is outside initial solvency. -/
theorem fixtures :
    [fixture 200 100 100 [inMint 2 20,transfer 2 1 10,inBurn 1 30,transfer 1 2 80,inMint 1 80],
      fixture 200 100 100 [transfer 1 1 100,transfer 1 1 101,transfer 1 2 37,inBurn 2 37,inMint 2 100],
      fixture 200 100 100 [transfer 1 0 0,transfer 0 1 0,.transfer 1 2 1 100 1,transfer 1 2 0],
      fixture (R-1) (R-1) (R-1) [transfer 1 2 (R-1),transfer 2 2 (R-1),inBurn 2 (R-1),inMint 1 0,transfer 1 2 0],
      fixture 0 0 0 [transfer 1 2 0,inMint 1 1,transfer 2 1 1,inBurn 1 1,inMint 2 0],
      fixture 0 100 100 [transfer 1 2 20,inBurn 2 20,transfer 2 1 20,inMint 1 0]]=
    [some [170,170,80,90,123,6,100,30,5],some [163,163,63,100,123,5,100,37,5],
      some [200,100,100,0,123,1,0,0,4],some [0,0,0,0,123,6,0,R-1,5],
      some [0,0,0,0,123,2,0,0,5],some [0,100,100,0,123,2,0,0,4]] := by native_decide
end Rep039.TransferHistory
