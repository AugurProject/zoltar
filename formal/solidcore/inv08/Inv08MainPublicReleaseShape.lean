import Inv08MainReleaseProved
import Inv08MainPublicPreviewBindings
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv08.MainPublicRelease
open MainExpiry MainPreview

abbrev a0 := "_ic_arg_0"
abbrev a1 := "_ic_arg_1"
abbrev rr := "_ret__release_0"
abbrev first := "_sol_hoist_0"
abbrev second := "_sol_hoist_1"
abbrev saved := "_sol_hoist_2"
def blockTime : Pattern Expr :=
  ⟨.env .blockTimestamp,fun | .env .blockTimestamp => true | _ => false,by intro x h;split at h <;> simp_all⟩
def validTime := Stmt_requireStmt (Expr_binary BinaryOp_le (wvar "until") (clean blockTime))
  (Option_some (lit "Future fee checkpoint"))
def phase (name : String) (index : Nat) := block [MainPublicPreview.aliasSchedule index,
  Expiry.typed a1 (Expiry.w48 "until"),decl rr Option_none,
  callCaptured MainRelease.key [rr] [a0,a1],assign name (varP rr)]
def total := MainIntegral.twice (Expr_binary BinaryOp_add (wvar second) (wvar saved))
def clock : Pattern LValue :=
  ⟨.storage "releasedThrough",fun | .storage "releasedThrough"=>true | _=>false,by intro x h;split at h <;> simp_all⟩
def setClock := Stmt_assign clock (Expiry.w48 "until")
def steps := [validTime,decl first Option_none,phase first 1,decl saved (Option_some (wvar first)),
  decl second Option_none,phase second 0,assign "ethAmount" total,setClock]
def captured := Stmt_captureReturn (seq [lit "ethAmount"]) (block steps)
def modifiers := block [MainCloneAuthority.callerGuard,captured]
def body := block [assign "until" (Expiry.w48 "until"),Stmt_skip,block [modifiers]]
abbrev key := "__internal_release(uint48)#[SolidCore.Solidity.Ty.uint 48]"
def fn? := model.core.table.lookup? key
theorem present : fn?.isSome := by native_decide
def fn := fn?.get present
theorem source : fn.body=body.value := body.sound _ (by native_decide)

def afterResolution (state : State) (tm : Nat) :=
  MainRelease.releaseState state 5 (payout state 5 tm) (q state 5 tm)
def afterPurchase (state : State) (tm : Nat) :=
  let middle := afterResolution state tm
  MainRelease.releaseState middle 1 (payout middle 1 tm) (q middle 1 tm)
def value (state : State) (tm : Nat) := payout (afterResolution state tm) 1 tm+payout state 5 tm
def finalState (state : State) (tm : Nat) := (afterPurchase state tm).storeFieldWord throughField tm

/-- Readiness in the actual generated resolution-then-purchase call order.
    Reachable funding correspondence must still establish these physical premises. -/
structure ExecutionReady (state : State) (tm : Nat) : Prop where
  resolution : MainRelease.Ready state 5 tm
  purchase : MainRelease.Ready (afterResolution state tm) 1 tm
  sum : value state tm<Inv32Division.R

end Inv08.MainPublicRelease
