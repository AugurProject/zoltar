import Rep039TransferSelector
open SolidCore.Solidity.Source Inv32Division
namespace Rep039.Transfer
open Inv39
private def initial (cap supply holder : Nat) :=
  ((((State.empty.storeSlot theoretical.slot cap).storeSlot circulating.slot supply).storeSlot (balanceSlot 1) holder).storeSlot 42 123)
    |>.storeImmutable "zoltar" (.word 9)
private def observe (tag : Nat) (s : State) : Option (List Nat) := do
  let payload ← match s.events.find? (fun event=>event.name=="Transfer") with
    | none => some []
    | some event => event.data.mapM fun value=>match value with | .word word=>some word | _=>none
  return [tag,s.loadSlot theoretical.slot,s.loadSlot circulating.slot,s.loadSlot (balanceSlot 1),s.loadSlot (balanceSlot 2),
    s.loadSlot (balanceSlot 0),s.loadSlot 42,s.events.length] ++ payload
private def fixture (sender sent cap supply holder recipient amount : Nat) : Option (List Nat) := do
  let c := {Rep039.Burn.callContext sender 100 with value:=sent}
  let tree ← model.callTargetWithContextTree 50000 (.selector selector) c (initial cap supply holder) [.word recipient,.word amount]
  match SolI.runWith [] tree with
  | .ok (.returned post [.word 1]) => observe 0 post
  | .ok (.reverted post (.error "ERC20 transfer sender must not be the zero address")) => observe 1 post
  | .ok (.reverted post (.error "ERC20 transfer receiver must not be the zero address")) => observe 2 post
  | .ok (.reverted post (.error "ERC20 transfer amount exceeds sender balance")) => observe 3 post
  | .ok (.reverted post .empty) => observe 4 post
  | _ => none

set_option maxHeartbeats 0 in
/-- Actual current transfer selectors, including a non-owner sender and an initially insolvent theory word. -/
theorem fixtures :
    [fixture 1 0 200 100 100 2 20,fixture 1 0 200 100 100 1 100,fixture 1 0 200 100 100 2 0,
      fixture 1 0 200 100 100 0 0,fixture 0 0 200 100 100 1 0,fixture 1 0 200 100 100 2 101,
      fixture 1 1 200 100 100 2 1,fixture 1 0 (R-1) (R-1) (R-1) 2 (R-1),
      fixture 1 0 0 100 100 2 20,fixture 1 0 200 100 100 2 100]=
    [some [0,200,100,80,20,0,123,1,20],some [0,200,100,100,0,0,123,1,100],some [0,200,100,100,0,0,123,1,0],
      some [2,200,100,100,0,0,123,0],some [1,200,100,100,0,0,123,0],some [3,200,100,100,0,0,123,0],
      some [4,200,100,100,0,0,123,0],some [0,R-1,R-1,0,R-1,0,123,1,R-1],
      some [0,0,100,80,20,0,123,1,20],some [0,200,100,0,100,0,123,1,100]] := by native_decide
end Rep039.Transfer
