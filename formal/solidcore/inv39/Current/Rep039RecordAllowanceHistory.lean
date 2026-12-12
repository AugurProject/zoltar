import Rep039AllowanceHistory
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Rep039.AllowanceHistory
open Inv39

inductive Input where
  | approve (sender spender amount self sent : Nat)
  | delegate (owner recipient caller amount self sent : Nat)

structure Recorded (A : Nat → Prop) (P : Nat → Nat → Prop) (s : State) (b : Balances) where
  state : State
  balances : Balances
  actual : Call A P s b state balances

def record (A : Nat → Prop) (P : Nat → Nat → Prop) [DecidablePred A] [DecidableRel P]
    (s : State) (b : Balances) : Input → Option (Recorded A P s b)
  | .approve sender spender amount self sent =>
    let target := CallTarget.name "approve"
    let c := if sent=0 then Rep039.Burn.callContext sender self else {Rep039.Burn.callContext sender self with value:=sent}
    let args := [Source.Value.word spender,.word amount]
    match actual : TypeCheck.CheckedContract.callTargetWithContext? 50000 Inv39.model target c s args with
    | some (.reverted post err) => some ⟨post,b,.reverted 50000 target c post args err actual⟩
    | some (.returned post out) =>
      if senderFit : sender<2^160 then
        if spenderFit : spender<2^160 then
          if amountFit : amount<R then
            if pair : P sender spender then
              if noValue : sent=0 then
                have sameContext : c=Rep039.Burn.callContext sender self := ite_eq_left noValue
                some ⟨post,b,.approve sender self spender amount post out senderFit spenderFit amountFit pair
                  (by simpa only [target,args,sameContext] using actual)⟩
              else none
            else none
          else none
        else none
      else none
    | none => none
  | .delegate owner recipient caller amount self sent =>
    let target := CallTarget.name "transferFrom"
    let c := if sent=0 then Rep039.Burn.callContext caller self else {Rep039.Burn.callContext caller self with value:=sent}
    let args := [Source.Value.word owner,.word recipient,.word amount]
    match actual : TypeCheck.CheckedContract.callTargetWithContext? 50000 Inv39.model target c s args with
    | some (.reverted post err) => some ⟨post,b,.reverted 50000 target c post args err actual⟩
    | some (.returned post out) =>
      if ownerFit : owner<2^160 then
        if recipientFit : recipient<2^160 then
          if callerFit : caller<2^160 then
            if amountFit : amount<R then
              if S : A owner then
                if D : A recipient then
                  if pair : P owner caller then
                    if noValue : sent=0 then
                      have sameContext : c=Rep039.Burn.callContext caller self := ite_eq_left noValue
                      some ⟨post,move owner recipient amount b,
                        .delegate owner recipient caller self amount post out ownerFit recipientFit callerFit amountFit S D pair
                          (by simpa only [target,args,sameContext] using actual)⟩
                    else none
                  else none
                else none
              else none
            else none
          else none
        else none
      else none
    | none => none

structure Trace (A : Nat → Prop) (P : Nat → Nat → Prop) (s : State) (b : Balances) where
  state : State
  balances : Balances
  execution : Execution A P s b state balances

def trace (A : Nat → Prop) (P : Nat → Nat → Prop) [DecidablePred A] [DecidableRel P]
    (s : State) (b : Balances) : List Input → Option (Trace A P s b)
  | [] => some ⟨s,b,.nil s b⟩
  | input::inputs => do
    let first ← record A P s b input
    let rest ← trace A P first.state first.balances inputs
    return ⟨rest.state,rest.balances,.cons first.actual rest.execution⟩

theorem Trace.ledger {A : Nat → Prop} {P : Nat → Nat → Prop} {s : State} {b : Balances} (run : Trace A P s b)
    (sep : SlotSeparation A) (apart : ∀ owner spender,P owner spender → Rep039.Allowance.Separate A owner spender)
    (book : Books A s b) (wf : StorageMap.WF s.storage) (fit : total b<R) :
    Books A run.state run.balances ∧ StorageMap.WF run.state.storage ∧ total run.balances=total b ∧
      run.state.loadSlot theoretical.slot=s.loadSlot theoretical.slot ∧ run.state.loadSlot circulating.slot=s.loadSlot circulating.slot ∧
      ∀ key,run.state.loadSlot key<R := run.execution.linked sep apart book wf fit
end Rep039.AllowanceHistory
