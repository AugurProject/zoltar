import Rep039RecordAllowanceHistory
open SolidCore.Solidity.Source Inv32Division
namespace Rep039.AllowanceHistory
open Inv39
private def accounts (a : Nat) := a=1 ∨ a=2
private instance : DecidablePred accounts := fun a=>inferInstanceAs (Decidable (a=1 ∨ a=2))
private def pairs (owner spender : Nat) := owner=1 ∧ (spender=3 ∨ spender=0)
private instance : DecidableRel pairs := fun owner spender=>inferInstanceAs (Decidable (owner=1 ∧ (spender=3 ∨ spender=0)))
private def books : Balances := [(1,100)]
private def initial (zeroSpenderAllowance : Nat) :=
  let base := ((State.empty.storeSlot theoretical.slot 200).storeSlot circulating.slot 100).storeSlot (balanceSlot 1) 100
  ((base.storeSlot (Rep039.Allowance.slot 1 0) zeroSpenderAllowance).storeSlot 42 123).storeImmutable "zoltar" (.word 9)
private def observe (zeroSpenderAllowance : Nat) (inputs : List Input) : Option (List Nat) := do
  let run ← trace accounts pairs (initial zeroSpenderAllowance) books inputs
  return [run.state.loadSlot theoretical.slot,run.state.loadSlot circulating.slot,
    run.state.loadSlot (balanceSlot 1),run.state.loadSlot (balanceSlot 2),
    run.state.loadSlot (Rep039.Allowance.slot 1 3),run.state.loadSlot (Rep039.Allowance.slot 1 0),
    run.state.loadSlot 42,run.state.events.length,balance 1 run.balances,balance 2 run.balances]

set_option maxHeartbeats 0 in
/-- Actual mixed traces retain replacement, charged-prefix rollback and infinite-allowance semantics. -/
theorem fixtures :
    [observe 0 [.approve 1 3 50 100 0,.delegate 1 2 3 20 100 0],
      observe 0 [.approve 1 3 150 100 0,.delegate 1 2 3 101 100 0,.delegate 1 2 3 20 100 0],
      observe 0 [.approve 1 3 10 100 0,.delegate 1 2 3 20 100 0,.approve 1 3 25 100 0,.delegate 1 2 3 20 100 0],
      observe 0 [.approve 1 3 (R-1) 100 0,.delegate 1 2 3 20 100 0,.delegate 1 2 3 30 100 0],
      observe 0 [.approve 1 3 50 100 0,.delegate 1 2 3 20 100 0,.approve 1 3 7 100 0,.delegate 1 2 3 8 100 0],
      observe 0 [.approve 1 3 50 100 0,.approve 0 3 99 100 0,.approve 1 3 99 100 1,.delegate 1 2 3 20 100 0],
      observe 0 [.approve 1 3 0 100 0,.delegate 1 2 3 0 100 0],
      observe (R-1) [.delegate 1 2 0 20 100 0]]=
    [some [200,100,80,20,30,0,123,2,80,20],some [200,100,80,20,130,0,123,2,80,20],
      some [200,100,80,20,5,0,123,3,80,20],some [200,100,50,50,R-1,0,123,3,50,50],
      some [200,100,80,20,7,0,123,3,80,20],some [200,100,80,20,30,0,123,2,80,20],
      some [200,100,100,0,0,0,123,2,100,0],some [200,100,80,20,0,R-1,123,1,80,20]] := by native_decide
end Rep039.AllowanceHistory
