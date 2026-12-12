import Rep039DelegateSelector
open SolidCore.Solidity.Source Inv32Division
namespace Rep039.Allowance
open Inv39
private def initial (cap supply holder owner caller credit : Nat) :=
  let base := ((State.empty.storeSlot theoretical.slot cap).storeSlot circulating.slot supply).storeSlot (balanceSlot 1) holder
  ((base.storeSlot (slot owner caller) credit).storeSlot 42 123).storeImmutable "zoltar" (.word 9)
private def observe (tag owner caller : Nat) (s : State) : Option (List Nat) := do
  let payload ← match s.events.find? (fun event=>event.name=="Transfer") with
    | none=>some []
    | some event=>event.data.mapM fun value=>match value with | .word word=>some word | _=>none
  return [tag,s.loadSlot theoretical.slot,s.loadSlot circulating.slot,s.loadSlot (balanceSlot 1),s.loadSlot (balanceSlot 2),
    s.loadSlot (balanceSlot 0),s.loadSlot (slot owner caller),s.loadSlot 42,s.events.length] ++ payload
private def fixture (caller sent cap supply holder owner recipient amount credit : Nat) : Option (List Nat) := do
  let c := {Rep039.Burn.callContext caller 100 with value:=sent}
  let tree ← model.callTargetWithContextTree 50000 (.selector selector) c (initial cap supply holder owner caller credit)
    [.word owner,.word recipient,.word amount]
  match SolI.runWith [] tree with
  | .ok (.returned post [.word 1]) => observe 0 owner caller post
  | .ok (.reverted post (.error "ERC20 transfer amount exceeds spender allowance")) => observe 1 owner caller post
  | .ok (.reverted post (.error "ERC20 transfer amount exceeds sender balance")) => observe 2 owner caller post
  | .ok (.reverted post (.error "ERC20 approval owner must not be the zero address")) => observe 3 owner caller post
  | .ok (.reverted post (.error "ERC20 approval spender must not be the zero address")) => observe 4 owner caller post
  | .ok (.reverted post (.error "ERC20 transfer sender must not be the zero address")) => observe 5 owner caller post
  | .ok (.reverted post (.error "ERC20 transfer receiver must not be the zero address")) => observe 6 owner caller post
  | .ok (.reverted post .empty) => observe 7 owner caller post
  | _=>none

set_option maxHeartbeats 0 in
/-- Actual current delegated selectors retain finite/infinite semantics, error ordering and charged-prefix rollback. -/
theorem fixtures :
    [fixture 3 0 200 100 100 1 2 20 50,fixture 3 0 200 100 100 1 2 20 (R-1),
      fixture 3 0 200 100 100 1 2 20 19,fixture 3 0 200 100 100 1 2 101 150,
      fixture 3 0 200 100 100 1 1 40 50,fixture 3 0 200 100 100 1 2 0 0,
      fixture 3 0 200 100 100 0 2 0 0,fixture 0 0 200 100 100 1 2 0 0,
      fixture 0 0 200 100 100 1 2 20 (R-1),fixture 3 0 200 100 100 0 2 0 (R-1),
      fixture 3 0 200 100 100 1 0 20 50,fixture 3 1 200 100 100 1 2 20 50,
      fixture 3 0 (R-1) (R-1) (R-1) 1 2 (R-1) (R-1),fixture 3 0 0 100 100 1 2 20 50,
      fixture 3 0 (R-1) (R-1) (R-1) 1 2 (R-2) (R-2)]=
    [some [0,200,100,80,20,0,30,123,1,20],some [0,200,100,80,20,0,R-1,123,1,20],
      some [1,200,100,100,0,0,19,123,0],some [2,200,100,100,0,0,150,123,0],
      some [0,200,100,100,0,0,10,123,1,40],some [0,200,100,100,0,0,0,123,1,0],
      some [3,200,100,100,0,0,0,123,0],some [4,200,100,100,0,0,0,123,0],
      some [0,200,100,80,20,0,R-1,123,1,20],some [5,200,100,100,0,0,R-1,123,0],
      some [6,200,100,100,0,0,50,123,0],some [7,200,100,100,0,0,50,123,0],
      some [0,R-1,R-1,0,R-1,0,R-1,123,1,R-1],some [0,0,100,80,20,0,30,123,1,20],
      some [0,R-1,R-1,1,R-2,0,0,123,1,R-2]] := by native_decide
end Rep039.Allowance
