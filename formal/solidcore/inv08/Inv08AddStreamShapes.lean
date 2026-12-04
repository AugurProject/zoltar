import Inv08AddStreamState
import Inv08FundingRecord
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv08.AddStream
/-- Function-table key of the generated `_addStream(uint256,uint256)`. -/
def rawKey := "__internal__addStream(uint256,uint256)#[SolidCore.Solidity.Ty.uint 256, SolidCore.Solidity.Ty.uint 256]"
/-- Function-table key of the generated `_requireBudget()`. -/
def budgetKey := "__internal__requireBudget()#[]"
/-- Pattern of `block.timestamp`. -/
def timeExpr : Pattern Expr := ⟨.env .blockTimestamp,fun | .env .blockTimestamp=>true | _=>false,
  by intro x h; dsimp only at h; split at h <;> simp_all⟩
/-- Pattern of a cleaned 256-bit read of storage field `k`. -/
def fieldWord (k : Field) := clean (Expiry.refField k.name)
/-- Pattern of a 48-bit cleaned read of storage field `k`. -/
def field48 (k : Field) := Expiry.clean48 (Expiry.refField k.name)
/-- Pattern of the literal `k` cast to `uint256`. -/
def constant (k : Nat) := clean (Authority.convert 256 (num k))
/-- Pattern of the generated constant `type(uintN).max` for `N = bits`. -/
def maximum (bits : Nat) := Expr_ternary (num 1) (constant (2^bits-1)) (constant (2^bits-1))
/-- Pattern of `a + b` under two cleanups. -/
def sum (a b : Pattern Expr) := Authority.dclean (Expr_binary BinaryOp_add a b)
/-- Pattern of `require(releasedThrough == block.timestamp, ...)`. -/
def timeGuard := Authority.guard (Expr_binary BinaryOp_eq (fieldWord .through) (clean timeExpr)) "Checkpoint fees before funding"
/-- Pattern of `require(uint256(releasedThrough) + rewardDuration <= MAX_TIMESTAMP, ...)`. -/
def endGuard := Authority.guard (Expr_binary BinaryOp_le (sum (clean (Authority.convert 256 (Expiry.refField "releasedThrough")))
  (fieldWord .duration)) (maximum 48)) "Invalid fee duration"
/-- Pattern of `s != 0` for the local `s`. -/
def nonzero (s : String) := Expr_binary Authority.neOp (wvar s) (num 0)
/-- Pattern of `require(ethAmount != 0 || repAmount != 0, ...)`. -/
def amountGuard := Authority.guard (Expr_binary BinaryOp_boolOr (nonzero "ethAmount") (nonzero "repAmount")) "Empty fee stream"
/-- Pattern of the asset's `outstanding += amount` update. -/
def outstanding (eth : Bool) := ReleaseWrites.update BinaryOp_add (outstandingField eth).name (varP (amountLocal eth))
/-- Name of the asset's deferred balance. -/
def deferredName (eth : Bool) := if eth then "deferredEth" else "deferredRep"
/-- Pattern of the asset's `outstanding + deferred <= MAX_OUTSTANDING` test. -/
def budgetTest (eth : Bool) := Expr_binary BinaryOp_le (sum (fieldWord (outstandingField eth)) (clean (Expiry.refField (deferredName eth)))) (maximum 128)
/-- Pattern of the generated `_requireBudget` body. -/
def budgetBody := block [block [Authority.guard (Authority.both (budgetTest true) (budgetTest false)) "Fee budget exceeds token domain"]]
/-- Pattern of a call to the internal function `key` with no return values. -/
def callVoid (key : String) (args : List (Pattern Expr)) := Stmt_captureReturn (seq []) (Stmt_internalCall (seq []) (lit key) (seq args))
/-- Pattern of the `_requireBudget()` call statement. -/
def budget := block [callVoid budgetKey []]
/-- Pattern of the asset's rate-numerator local, initialized from the funded amount. -/
def rate (eth : Bool) := Expiry.typed (FundingRecord.amountName eth) (wvar (amountLocal eth))
/-- Pattern of `uint48 end = releasedThrough + rewardDuration`. -/
def ending := Expiry.typed "end" (Expiry.twice (Expr_binary BinaryOp_add (field48 .through) (field48 .duration)))
/-- Memory tuple type of an `Expiry` value. -/
def tupleTy := Ty.tuple [.uint256,.uint256,.uint256,.uint256,.uint256]
/-- Pattern of `Expiry memory previous = expiries[lastExpiryId]`. -/
def previous : Pattern Stmt where
  value := .memoryVarDecl tupleTy "previous" (some (.storageRead .element "expiries" [(field48 .latest).value]))
  test | .memoryVarDecl (.tuple [.uint256,.uint256,.uint256,.uint256,.uint256]) "previous" (some (.storageRead .element "expiries" [i])) =>
          (field48 .latest).test i
       | _ => false
  sound v h := by
    split at h
    next i => rw [(field48 .latest).sound _ h]; rfl
    next => contradiction
/-- Pattern of `++lastExpiryId`. -/
def increment : Pattern Stmt where
  value := .exprStmt (.incDec .add false (some (.uint 48)) (.storageRead .header "lastExpiryId" []))
  test | .exprStmt (.incDec .add false (some (.uint 48)) (.storageRead .header "lastExpiryId" [])) => true | _=>false
  sound v h := by split at h <;> simp_all
/-- Pattern of `previous.end != end`. -/
def different := Expr_binary Authority.neOp (Expiry.clean48 (Integral.member "previous" 0)) (Expiry.w48 "end")
/-- Pattern of `if (previous.end != end) ++lastExpiryId`. -/
def appendId := Stmt_ifElse different increment Stmt_skip
/-- Pattern of the store of the updated record at `expiries[lastExpiryId]`. -/
def store : Pattern Stmt where
  value := .assign (.storageIndex "expiries" (field48 .latest).value) (.tuple FundingRecord.expected.value)
  test | .assign (.storageIndex "expiries" i) (.tuple items) => (field48 .latest).test i && FundingRecord.expected.test items
       | _ => false
  sound v h := by
    split at h
    next i items =>
      simp only [Bool.and_eq_true] at h
      rw [(field48 .latest).sound _ h.1,FundingRecord.expected.sound _ h.2]
    next => contradiction
/-- Pattern of the asset's rate numerator times `releasedThrough`. -/
def scale (eth : Bool) := Authority.dclean (Expr_binary BinaryOp_mul (wvar (FundingRecord.amountName eth)) (fieldWord .through))
/-- Pattern of the asset's integral cursor update `+= rateNumerator * releasedThrough`. -/
def cursor (eth : Bool) := ReleaseWrites.update BinaryOp_add (cursorField eth).name (scale eth)
/-- Statements of the `_addStream` body, in source order. -/
def actions := [timeGuard,endGuard,amountGuard,outstanding true,outstanding false,budget,rate true,rate false,
  ending,previous,appendId,store,cursor true,cursor false]
/-- Pattern of the generated `_addStream` body. -/
def body := block [param "ethAmount",param "repAmount",block actions]
/-- Pattern of the public entry's argument staging and `_addStream` call. -/
def forwardCall := block [Expiry.typed "_ic_arg_0" (wvar "ethAmount"),Expiry.typed "_ic_arg_1" (wvar "repAmount"),
  callVoid rawKey [varP "_ic_arg_0",varP "_ic_arg_1"]]
/-- Pattern of the generated public `addStream` body: the `onlyCapitalLedger` guards, then the forwarded call. -/
def publicBody := block [param "ethAmount",param "repAmount",block [block [
  Authority.callerGuard,Authority.initializedGuard,Stmt_captureReturn (seq []) (block [forwardCall])]]]
theorem rawLink : Inv32Library.LinkAt model.core.table rawKey [.word "ethAmount",.word "repAmount"] [] body.value :=
  Inv32Library.linkAt _ _ _ _ _ (by native_decide) ((Option_some body).sound _ (by native_decide))
theorem budgetLink : Inv32Library.LinkAt model.core.table budgetKey [] [] budgetBody.value :=
  Inv32Library.linkAt _ _ _ _ _ (by native_decide) ((Option_some budgetBody).sound _ (by native_decide))
end Inv08.AddStream
