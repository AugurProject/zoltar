import Rep039ApprovalSelector
open SolidCore.Solidity.Source Inv32Division
namespace Rep039.ApprovalSelector
open Inv39 Rep039.Allowance
private def initial (owner spender credit : Nat) :=
  (((((State.empty.storeSlot theoretical.slot 200).storeSlot circulating.slot 100).storeSlot (balanceSlot 1) 100).storeSlot (slot owner spender) credit).storeSlot 42 123).storeImmutable "zoltar" (.word 9)
private def observe (tag owner spender : Nat) (s : State) : List Nat :=
  [tag,s.loadSlot theoretical.slot,s.loadSlot circulating.slot,s.loadSlot (balanceSlot 1),s.loadSlot (slot owner spender),s.loadSlot 42,s.events.length]
private def fixture (owner spender amount credit sent : Nat) : Option (List Nat) := do
  let c := {Rep039.Burn.callContext owner 100 with value:=sent}
  let tree ← model.callTargetWithContextTree 50000 (.selector selector) c (initial owner spender credit) [.word spender,.word amount]
  match SolI.runWith [] tree with
  | .ok (.returned post [.word 1]) => some (observe 0 owner spender post)
  | .ok (.reverted post (.error "ERC20 approval owner must not be the zero address")) => some (observe 1 owner spender post)
  | .ok (.reverted post (.error "ERC20 approval spender must not be the zero address")) => some (observe 2 owner spender post)
  | .ok (.reverted post .empty) => some (observe 3 owner spender post)
  | _=>none

set_option maxHeartbeats 0 in
/-- Complete current public selectors replace allowances and preserve rollback at rejected boundaries. -/
theorem fixtures :
    [fixture 1 3 20 50 0,fixture 1 3 0 50 0,fixture 1 3 (R-1) 50 0,
      fixture 1 3 20 (R-1) 0,fixture 0 3 0 50 0,fixture 1 0 0 50 0,
      fixture 0 0 0 50 0,fixture 1 3 20 50 1,fixture 1 1 20 50 0]=
    [some [0,200,100,100,20,123,1],some [0,200,100,100,0,123,1],some [0,200,100,100,R-1,123,1],
      some [0,200,100,100,20,123,1],some [1,200,100,100,50,123,0],some [2,200,100,100,50,123,0],
      some [1,200,100,100,50,123,0],some [3,200,100,100,50,123,0],some [0,200,100,100,20,123,1]] := by native_decide
end Rep039.ApprovalSelector
