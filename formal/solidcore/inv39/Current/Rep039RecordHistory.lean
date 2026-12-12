import Rep039CallHistory
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Rep039.History
open Inv39

inductive Kind where
  | mint
  | burn
  deriving DecidableEq,BEq

def Kind.name : Kind → String | .mint => "mint" | .burn => "burn"

structure Input where
  kind : Kind
  account : Nat
  amount : Nat
  sender : Nat := 9
  self : Nat := 100
  sent : Nat := 0

structure Recorded (A : Nat → Prop) (s : State) (b : Balances) where
  change : Change
  state : State
  balances : Balances
  actual : Call A s b change state balances

/-- The recorder checks ABI/owner-domain facts, never balances, solvency or the cap condition. -/
def record (A : Nat → Prop) [DecidablePred A] (s : State) (b : Balances) (input : Input) : Option (Recorded A s b) :=
  let target := CallTarget.name input.kind.name
  let c := if input.sent=0 then Rep039.Burn.callContext input.sender input.self else {Rep039.Burn.callContext input.sender input.self with value:=input.sent}
  let args := [Source.Value.word input.account,.word input.amount]
  match actual : TypeCheck.CheckedContract.callTargetWithContext? 50000 model target c s args with
  | some (.reverted post err) => some ⟨.unchanged,post,b,.reverted 50000 target c args post err actual⟩
  | some (.returned post out) =>
    if senderFit : input.sender<R then
      if valid : input.account<2^160 then
        if amountFit : input.amount<R then
          if seen : A input.account then
            if noValue : input.sent=0 then
              have sameContext : c=Rep039.Burn.callContext input.sender input.self := ite_eq_left noValue
              match owned : s.immutable? "zoltar" with
              | some (.word owner) =>
                if auth : owner=input.sender then
                  have authorized : s.immutable? "zoltar"=some (.word input.sender) := by simpa only [auth] using owned
                  match kind : input.kind with
                  | .mint => some ⟨.mint input.amount,post,setBalance input.account (balance input.account b+input.amount) b,
                      .mint input.sender input.self input.account input.amount post out senderFit authorized valid seen amountFit
                        (by
                          have sameCallContext : Rep039.Burn.callContext input.sender input.self=Rep039.Mint.callContext input.sender input.self := rfl
                          simpa only [target,args,sameContext,kind,Kind.name,sameCallContext] using actual)⟩
                  | .burn => some ⟨.burn input.amount,post,setBalance input.account (balance input.account b-input.amount) b,
                      .burn input.sender input.self input.account input.amount post out senderFit authorized valid seen amountFit
                        (by simpa only [target,args,sameContext,kind,Kind.name] using actual)⟩
                else none
              | _ => none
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
end Rep039.History
