import Rep039RecordHistory
open SolidCore.Solidity.Source Inv32Division
namespace Rep039.History
open Inv39
private def footprint (account : Nat) := account=1 ∨ account=2
private instance : DecidablePred footprint := fun account=>inferInstanceAs (Decidable (account=1 ∨ account=2))
private def initial (cap supply holder : Nat) :=
  ((((State.empty.storeSlot theoretical.slot cap).storeSlot circulating.slot supply).storeSlot (balanceSlot 1) holder).storeSlot 42 123)
    |>.storeImmutable "zoltar" (.word 9)
private def inMint (account amount : Nat) : Input := ⟨.mint,account,amount,9,100,0⟩
private def inBurn (account amount : Nat) : Input := ⟨.burn,account,amount,9,100,0⟩
private def burned : Change → Nat | .burn amount => amount | _ => 0
private def fixture (cap supply holder : Nat) (inputs : List Input) : Option (List Nat) := do
  let run ← trace footprint (initial cap supply holder) [(1,holder)] inputs
  return [run.state.loadSlot theoretical.slot,run.state.loadSlot circulating.slot,
    run.state.loadSlot (balanceSlot 1),run.state.loadSlot (balanceSlot 2),run.state.loadSlot 42,
    run.state.events.length,(run.changes.map Change.minted).sum,(run.changes.map burned).sum,run.changes.length]

set_option maxHeartbeats 0 in
/-- Actual proof-carrying traces; the sixth observation deliberately lies outside initial solvency. -/
theorem fixtures :
    [fixture 200 100 100 [inMint 2 20,inBurn 1 30,inMint 1 80],
      fixture 200 100 100 [inMint 2 20,inBurn 1 101,inMint 1 81,inBurn 1 30,inMint 1 80],
      fixture 200 100 100 [⟨.mint,2,20,10,100,0⟩,inMint 2 0,inBurn 1 0,⟨.burn,1,1,9,100,1⟩],
      fixture (R-1) 0 0 [inMint 1 (R-1),inMint 2 1,inBurn 1 (R-1),inMint 2 0],
      fixture 0 0 0 [inMint 1 0,inBurn 1 0,inMint 1 1,inBurn 1 1],
      fixture 50 100 100 [inBurn 1 75,inMint 2 0,inBurn 1 20],
      fixture 200 100 100 [inMint 0 0,inBurn 0 0]]=
    [some [170,170,150,20,123,4,100,30,3],some [170,170,150,20,123,4,100,30,5],
      some [200,100,100,0,123,3,0,0,4],some [0,0,0,0,123,4,R-1,R-1,4],
      some [0,0,0,0,123,3,0,0,4],some [30,80,80,0,123,2,0,20,3],
      some [200,100,100,0,123,0,0,0,2]] := by native_decide
end Rep039.History
