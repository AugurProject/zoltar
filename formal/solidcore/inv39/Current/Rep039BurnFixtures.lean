import Rep039BurnSelector
open SolidCore.Solidity.Source Inv32Division
namespace Rep039.Burn
open Inv39
private def fixtureState (cap supply holder : Nat) :=
  ((((State.empty.storeSlot theoretical.slot cap).storeSlot circulating.slot supply).storeSlot (balanceSlot 1) holder).storeSlot 42 123)
    |>.storeImmutable "zoltar" (.word 9)
private def observe (tag code : Nat) (s : State) : Option (List Nat) := do
  let payload ← match s.events.find? (fun event => event.name=="Burn") with
    | none => some []
    | some event => event.data.mapM fun value => match value with | .word word => some word | _ => none
  return [tag,code,s.loadSlot theoretical.slot,s.loadSlot circulating.slot,s.loadSlot (balanceSlot 1),s.loadSlot (balanceSlot 0),
    s.loadSlot 42,s.events.length] ++ payload
private def fixture (sender sent cap supply holder account val : Nat) : Option (List Nat) := do
  let c := {callContext sender 100 with value:=sent}
  let tree ← model.callTargetWithContextTree 50000 (.selector selector) c (fixtureState cap supply holder) [.word account,.word val]
  match SolI.runWith [] tree with
  | .ok (.returned s []) => observe 0 0 s
  | .ok (.reverted s (.error "ReputationToken caller must be the Zoltar contract")) => observe 1 0 s
  | .ok (.reverted s (.error "ERC20 burn account must not be the zero address")) => observe 2 0 s
  | .ok (.reverted s (.error "ERC20 transfer amount exceeds sender balance")) => observe 3 0 s
  | .ok (.reverted s (.panic code)) => observe 4 code s
  | .ok (.reverted s .empty) => observe 5 0 s
  | _ => none

set_option maxHeartbeats 0 in
/-- Actual current public selectors, including original-state rollback outside the success theorem's domain. -/
theorem fixtures :
    [fixture 9 0 200 100 100 1 20,fixture 9 0 200 100 100 1 0,fixture 9 0 100 100 100 1 100,
      fixture 10 0 200 100 100 1 20,fixture 9 0 200 100 100 0 0,fixture 9 0 200 100 100 1 101,
      fixture 9 0 50 100 100 1 75,fixture 9 1 200 100 100 1 20,
      fixture 9 0 (R-1) (R-1) (R-1) 1 (R-1),fixture 9 0 0 0 0 1 0]=
    [some [0,0,180,80,80,0,123,2,20,180],some [0,0,200,100,100,0,123,2,0,200],
      some [0,0,0,0,0,0,123,2,100,0],some [1,0,200,100,100,0,123,0],
      some [2,0,200,100,100,0,123,0],some [3,0,200,100,100,0,123,0],
      some [4,17,50,100,100,0,123,0],some [5,0,200,100,100,0,123,0],
      some [0,0,0,0,0,0,123,2,R-1,0],some [0,0,0,0,0,0,123,2,0,0]] := by native_decide
end Rep039.Burn
