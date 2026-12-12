import Uni03GenesisForkRefusal
open SolidCore.Solidity.Source Inv32Division
namespace Uni03.Genesis
private def initial (time frozen burned : Nat) :=
  (((State.empty.storeSlot 2 frozen).storeSlot 6 burned).storeSlot (Uni02.universeSlot 0) time).storeSlot 42 123
private def frameCorrect (r : Runtime) (amount : Nat) : Bool :=
  match r.lookupLocal? "amountAttoRep" with
  | some (.word value) => value==amount && (r.lookupLocal? "#read3485").isNone
  | _ => false
private def observe (post : Runtime) (amount tag code : Nat) : Option (List Nat) :=
  if frameCorrect post amount then
    some [tag,code,post.state.loadSlot 2,post.state.loadSlot 6,post.state.loadSlot (Uni02.universeSlot 0),
      post.state.loadSlot 42,amount,post.state.events.length]
  else none
private def fixture (time frozen burned amount : Nat) : Option (List Nat) :=
  let r := entry (initial time frozen burned) amount
  match SolI.runWith [] (Stmt.eval 3 model.core.table model.core.context r after) with
  | .ok (.normal post) => observe post amount 0 0
  | .ok (.reverted post (.panic code)) => observe post amount 1 code
  | _ => none

private def drive (s : State) (amounts : List Nat) (committed rejected successful : Nat) : Option (List Nat) :=
  match amounts with
  | [] => some [s.loadSlot 2,s.loadSlot 6,s.loadSlot (Uni02.universeSlot 0),s.loadSlot 42,
      committed,rejected,successful,s.events.length]
  | amount::rest =>
    match SolI.runWith [] (Stmt.eval 3 model.core.table model.core.context (entry s amount) after) with
    | .ok (.normal post) =>
      if frameCorrect post amount then drive post.state rest (committed+amount) rejected (successful+1) else none
    | .ok (.reverted post (.panic 17)) =>
      if frameCorrect post amount then drive post.state rest committed (rejected+1) successful else none
    | _ => none
private def historyFixture (time frozen burned : Nat) (amounts : List Nat) := drive (initial time frozen burned) amounts 0 0 0

private def fragmentThenFork (sent : Nat) : Option (List Nat) := do
  let r := entry (initial 1 100 7) 20
  let post ← match SolI.runWith [] (Stmt.eval 3 model.core.table model.core.context r after) with
    | .ok (.normal post) => some post
    | _ => none
  let c := {model.core.context with value:=sent}
  let tree ← model.callTargetWithContextTree 5000 (.selector Uni02.selector) c post.state [.word 0,.word 11,.word (R-1)]
  match SolI.runWith [] tree with
  | .ok (.reverted state (.error "Universe already forked")) =>
    return [1,state.loadSlot 2,state.loadSlot 6,state.loadSlot (Uni02.universeSlot 0),state.loadSlot 42]
  | .ok (.reverted state .empty) =>
    return [2,state.loadSlot 2,state.loadSlot 6,state.loadSlot (Uni02.universeSlot 0),state.loadSlot 42]
  | _ => none

set_option maxHeartbeats 0 in
/-- Actual generated post-transfer blocks, not complete public REP transfers or fork calls. -/
theorem fixtures :
    [fixture 0 999 7 5,fixture 1 100 7 20,fixture 77 20 0 20,fixture 1 0 7 1,
      fixture 0 999 (R-1) 1,fixture 0 999 (R-2) 1,fixture 1 (R-1) 7 (R-1),
      fixture 0 999 0 (R-1),fixture 1 0 0 0,fixture 0 999 7 0,fixture (R-1) 100 7 1,
      historyFixture 0 999 0 [2,3,R-1],historyFixture 1 10 4 [3,20,7,1,0],
      historyFixture 1 (R-1) 0 [R-1,1,0],historyFixture 0 999 (R-2) [1,1,0],
      fragmentThenFork 0,fragmentThenFork 1]=
    [some [0,0,999,12,0,123,5,0],some [0,0,80,7,1,123,20,0],some [0,0,0,0,77,123,20,0],
      some [1,17,0,7,1,123,1,0],some [1,17,999,R-1,0,123,1,0],some [0,0,999,R-1,0,123,1,0],
      some [0,0,0,7,1,123,R-1,0],some [0,0,999,R-1,0,123,R-1,0],some [0,0,0,0,1,123,0,0],
      some [0,0,999,7,0,123,0,0],some [0,0,99,7,R-1,123,1,0],
      some [999,5,0,123,5,1,2,0],some [0,4,1,123,10,2,3,0],
      some [0,0,1,123,R-1,1,2,0],some [999,R-1,0,123,1,1,2,0],
      some [1,80,7,1,123],some [2,80,7,1,123]] := by native_decide
end Uni03.Genesis
