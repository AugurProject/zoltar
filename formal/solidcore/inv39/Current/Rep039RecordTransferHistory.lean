import Rep039TransferHistory
import Rep039RecordHistory
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Rep039.TransferHistory
open Inv39

inductive Input where
  | prior (input : Rep039.History.Input)
  | transfer (sender recipient amount self sent : Nat)

structure Recorded (A : Nat → Prop) (s : State) (b : Balances) where
  change : Change
  state : State
  balances : Balances
  actual : Call A s b change state balances

def record (A : Nat → Prop) [DecidablePred A] (s : State) (b : Balances) : Input → Option (Recorded A s b)
  | .prior input => do
    let run ← Rep039.History.record A s b input
    return ⟨run.change,run.state,run.balances,.prior run.actual⟩
  | .transfer sender recipient amount self sent =>
    let target := CallTarget.name "transfer"
    let c := if sent=0 then Rep039.Burn.callContext sender self else {Rep039.Burn.callContext sender self with value:=sent}
    let args := [Source.Value.word recipient,.word amount]
    match actual : TypeCheck.CheckedContract.callTargetWithContext? 50000 model target c s args with
    | some (.reverted post err) => some ⟨.unchanged,post,b,.prior (.reverted 50000 target c args post err actual)⟩
    | some (.returned post out) =>
      if sv : sender<2^160 then
        if dv : recipient<2^160 then
          if amountFit : amount<R then
            if S : A sender then
              if D : A recipient then
                if noValue : sent=0 then
                  have sameContext : c=Rep039.Burn.callContext sender self := ite_eq_left noValue
                  some ⟨.unchanged,post,move sender recipient amount b,
                    .transfer sender recipient amount self post out sv dv amountFit S D
                      (by simpa only [target,args,sameContext] using actual)⟩
                else none
              else none
            else none
          else none
        else none
      else none
    | none => none

structure Trace (A : Nat → Prop) (s : State) (b : Balances) where
  changes : List Change
  state : State
  balances : Balances
  execution : Execution A s b changes state balances

def trace (A : Nat → Prop) [DecidablePred A] (s : State) (b : Balances) : List Input → Option (Trace A s b)
  | [] => some ⟨[],s,b,.nil s b⟩
  | input::inputs => do
    let first ← record A s b input
    let rest ← trace A first.state first.balances inputs
    return ⟨first.change::rest.changes,rest.state,rest.balances,.cons first.actual rest.execution⟩

theorem Trace.ledger {A : Nat → Prop} {s : State} {b : Balances} (run : Trace A s b)
    (sep : SlotSeparation A) (book : Books A s b) (solvent : total b≤s.loadSlot theoretical.slot) (fit : s.loadSlot theoretical.slot<R) :
    Books A run.state run.balances ∧ total run.balances≤run.state.loadSlot theoretical.slot ∧ run.state.loadSlot theoretical.slot<R := by
  obtain ⟨books,bound,word,_⟩ := run.execution.linked sep book solvent fit
  exact ⟨books,bound,word⟩

theorem Trace.budget {A : Nat → Prop} {s : State} {b : Balances} (run : Trace A s b)
    (sep : SlotSeparation A) (book : Books A s b) (solvent : total b≤s.loadSlot theoretical.slot) (fit : s.loadSlot theoretical.slot<R) :
    run.state.loadSlot theoretical.slot-run.state.loadSlot circulating.slot=
        (s.loadSlot theoretical.slot-s.loadSlot circulating.slot)-(run.changes.map Change.minted).sum ∧
      (run.changes.map Change.minted).sum≤s.loadSlot theoretical.slot-s.loadSlot circulating.slot :=
  mintBudget run.execution sep book solvent fit
end Rep039.TransferHistory
