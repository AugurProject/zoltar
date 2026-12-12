import Inv08MainPreviewProved
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv08.MainPublicPreview
open MainExpiry MainPreview

abbrev p0 := "_ret__preview_0"
abbrev p1 := "_ret__preview_1"
def fixedIndex (i : Nat) := Expr_ternary (num 1) (num i) (num i)
def aliasSchedule (i : Nat) : Pattern Stmt where
  value := .storageAliasPath a0 "schedules" [(fixedIndex i).value]
  test | .storageAliasPath "_ic_arg_0" "schedules" [expr] => (fixedIndex i).test expr | _ => false
  sound s h := by
    split at h
    next expr => rw [(fixedIndex i).sound _ h]
    next => contradiction

def phase (name : String) (i : Nat) := [decl name Option_none,aliasSchedule i,
  Expiry.typed a1 (Expiry.w48 "until"),decl p0 Option_none,decl p1 Option_none,
  callCaptured MainPreview.key [p0,p1] [a0,a1],assign name (varP p0)]
def total := MainIntegral.twice (Expr_binary BinaryOp_add (wvar "purchase") (wvar "resolution"))
def steps := phase "purchase" 0 ++ phase "resolution" 1 ++ [ret total]
def body := block [assign "until" (Expiry.w48 "until"),Stmt_skip,block steps]
abbrev key := "__internal_preview(uint48)#[SolidCore.Solidity.Ty.uint 48]"
def fn? := model.core.table.lookup? key
theorem present : fn?.isSome := by native_decide
def fn := fn?.get present
theorem source : fn.body=body.value := body.sound _ (by native_decide)

def value (state : State) (tm : Nat) := payout state 1 tm+payout state 5 tm
structure Ready (state : State) (tm : Nat) : Prop where
  purchase : MainPreview.Ready state 1 tm
  resolution : MainPreview.Ready state 5 tm
  sum : value state tm<Inv32Division.R

end Inv08.MainPublicPreview
