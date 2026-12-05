import QuoteReadGenerated

namespace Inv54.QuoteRead

open SolidCore.Solidity SolidCore.Solidity.Source

def checked :=
  TypeCheck.CheckedInput.contract QuoteReadGenerated.importedSourceUnit
    "SecurityPoolUniformPriceRepairAuction"

def selector := ABI.selectorFromSignature "earlyRefundAttoEth(uint256)"

def calldata (key : Nat) := ABI.encodeSelector selector ++ ABI.encodeWord key

def invoke (fuel : Nat) (state : State) (key : Nat) :=
  checked.toOption.bind fun model => model.callCalldata? fuel state (calldata key)

def observed (fuel : Nat) (state : State) (key : Nat) : Option (List Source.Byte) := do
  let result ← invoke fuel state key
  if result.success then some result.output else none

private def prefixKey : String :=
  "__internal__bidPrefix(uint256)#[SolidCore.Solidity.Ty.uint 256]"

/-- Invoke the internal function in the checked table with the same packed
    storage and full key, through SolidCore's ordinary internal-call arm. -/
def observedPrefix (fuel : Nat) (state : State) (key : Nat) : Option Nat := do
  let model ← checked.toOption
  let runtime := (Runtime.ofState state).withFrame [("ahead", .word 0)]
  let call := Source.Stmt.internalCall ["ahead"] prefixKey [.word key]
  let .normal after ← (Source.Stmt.eval fuel model.core.table model.core.context runtime call).runWith []
    |>.toOption | none
  let value ← after.lookupLocal? "ahead"
  value.expectWord.toOption

/-- SolidCore's OR branch leaves the runtime from the true left operand
    unchanged and imposes no evaluation premise on the right operand. -/
theorem boolOr_short_circuit (fuel : Nat) (context : Context) (before after : Runtime)
    (left right : Source.Expr)
    (evaluated : Source.Expr.evalFuel fuel context before left = pure (.word 1, after)) :
    Source.Expr.evalFuel (fuel + 1) context before (.binary .boolOr left right) =
      pure (.word 1, after) := by
  rw [Source.Expr.evalFuel]
  simp only [evaluated]
  rfl

end Inv54.QuoteRead

#print axioms Inv54.QuoteRead.boolOr_short_circuit
