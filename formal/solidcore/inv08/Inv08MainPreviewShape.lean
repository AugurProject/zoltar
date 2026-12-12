import Inv08MainSearchCall
import Inv08MainIntegralCall
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv08.MainPreview
open MainExpiry

def aliasRef (name source : String) : Pattern Stmt where
  value := .storageAliasFrom name source
  test | .storageAliasFrom n s => n==name && s==source | _ => false
  sound s h := by split at h <;> simp_all

def refField (name : String) : Pattern Expr where
  value := .storageRead .ref name []
  test | .storageRead .ref n [] => n==name | _ => false
  sound s h := by split at h <;> simp_all

def ge : Pattern BinaryOp := ⟨.ge,fun | .ge => true | _ => false,by intro v h;cases v <;> simp_all⟩
def forward := Stmt_requireStmt (Expr_binary ge (Expiry.w48 "until") (Expiry.clean48 (refField "releasedThrough")))
  (Option_some (lit "Fee time moved backwards"))
abbrev tmp := "_sol_hoist_0"
abbrev a0 := "_ic_arg_0"
abbrev a1 := "_ic_arg_1"
abbrev a2 := "_ic_arg_2"
abbrev er := "_ret__expired_0"
abbrev ie := "_ret__integral_0"
abbrev dur := "_sol_bin_div_rhs_553"
abbrev cursor := "_sol_bin_rhs"
abbrev out0 := "_sol_return_item_eval0"
abbrev out1 := "_sol_return_item_eval1"
def callCaptured (key : String) (targets args : List String) :=
  let ts := seq (targets.map lit)
  Stmt_captureReturn ts (Stmt_internalCall ts (lit key) (seq (args.map varP)))
def find := block [aliasRef a0 "schedule",Expiry.typed a1 (Expiry.w48 "until"),decl er Option_none,
  callCaptured MainExpiry.key [er] [a0,a1],assign tmp (varP er)]
def quote := clean (Expr_binary BinaryOp_div (Expr_binary BinaryOp_sub (varP ie) (varP cursor)) (varP dur))
def integral := block [aliasRef a0 "schedule",Expiry.typed a1 (Expiry.w48 "until"),Expiry.typed a2 (Expiry.w48 "expiredId"),
  decl ie Option_none,callCaptured MainIntegral.key [ie] [a0,a1,a2],assign out0 quote]
def amount := block [Expiry.typed dur (memberP 0),block [Expiry.typed cursor (memberP 4),integral]]
def output := block [decl out0 Option_none,amount,block [decl out1 Option_none,assign out1 (Expiry.w48 "expiredId"),
  Stmt_returnValues (seq [varP out0,varP out1])]]
def steps := [forward,decl tmp Option_none,find,assign "expiredId" (Expiry.w48 tmp),output]
def body := block [Stmt_skip,assign "until" (Expiry.w48 "until"),Stmt_skip,Stmt_skip,block steps]
abbrev key := "__internal__preview(?)#[SolidCore.Solidity.Ty.struct\n   { segments := [\"SecurityPoolCapitalFeeStreams\", \"Schedule\"] }\n   [SolidCore.Solidity.Ty.uint 48,\n    SolidCore.Solidity.Ty.uint 48,\n    SolidCore.Solidity.Ty.uint 48,\n    SolidCore.Solidity.Ty.uint 256,\n    SolidCore.Solidity.Ty.uint 256,\n    SolidCore.Solidity.Ty.mapping\n      (SolidCore.Solidity.Ty.uint 48)\n      (SolidCore.Solidity.Ty.struct\n        { segments := [\"SecurityPoolCapitalFeeStreams\", \"Expiry\"] }\n        [SolidCore.Solidity.Ty.uint 48, SolidCore.Solidity.Ty.uint 256, SolidCore.Solidity.Ty.uint 256])],\n SolidCore.Solidity.Ty.uint 48]"
def fn? := model.core.table.lookup? key
theorem present : fn?.isSome := by native_decide
def fn := fn?.get present
theorem source : fn.body=body.value := body.sound _ (by native_decide)
end Inv08.MainPreview
