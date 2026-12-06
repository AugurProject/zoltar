import PrefixCode

set_option autoImplicit false
set_option maxRecDepth 8192
set_option maxHeartbeats 600000

namespace Inv54.PrefixExecution

open SolidCore.Solidity hiding Word Expr Stmt BinaryOp
open SolidCore.Solidity.Source hiding Word
open Inv54.BidPrefix Inv54.QuoteRead Inv51.Storage

theorem eval_clean_word (fuel : Nat) (context : Context) (runtime : Runtime) (expr : Expr)
    (value : Nat) (evaluated : Expr.evalFuel fuel context runtime expr = pure (.word value, runtime))
    (fits : value < 2^256) :
    Expr.evalFuel (fuel+1) context runtime (clean expr) = pure (.word value, runtime) := by
  rw [clean, Expr.evalFuel, evaluated]
  change (do let v ← uintCleanup? context.checked 256 (.word value)
             pure (v, runtime) : SolI (Value × Runtime)) = _
  rw [cleanup_word _ fits]
  rfl

theorem eval_member (fuel : Nat) (context : Context) (runtime : Runtime) (name : String)
    (key : Expr) (index : Nat) (id : Id) (value : Nat)
    (evaluated : Expr.evalFuel fuel context runtime key = pure (.word id.toNat, runtime))
    (read : runtime.loadStoragePath context name [.word id.toNat, .word (SolidCore.Solidity.Shared.norm index)] =
      .ok (.word value)) :
    Expr.evalFuel (fuel+2) context runtime (memberRead name key index) =
      pure (.word value, runtime) := by
  rw [memberRead, Expr.evalFuel.eq_def]
  have resolved : Expr.resolveLValueFuel (fuel+1) context runtime (.storageRead .element name [key]) =
      pure (.storageIndex name (.word id.toNat), runtime) := by
    change Expr.resolveLValueFuel (fuel+1) context runtime (.storageIndex name key) = _
    rw [Expr.resolveLValueFuel.eq_def]
    simp only [evaluated]
    rfl
  change (do
    let (path, after) ← Expr.resolveLValueFuel (fuel+1) context runtime (.storageRead .element name [key])
    match path.asStoragePath? with
    | some (base, indexes) => do
      let (idx, final) ← Expr.evalFuel (fuel+1) context after (.word index)
      let value ← final.loadStorageBasePath context base (indexes ++ [idx])
      pure (value, final)
    | none => throw (.revert .typeMismatch) : SolI (Value × Runtime)) = _
  rw [resolved]
  change (do
    let value ← runtime.loadStoragePath context name [.word id.toNat, .word (Shared.norm index)]
    pure (value, runtime) : SolI (Value × Runtime)) = _
  rw [read]
  rfl

theorem eval_prefixReturn (fuel : Nat) (table : FunctionTable) (context : Context)
    (state : State) (target : Id) (lots ahead : Nat)
    (checkedContext : context.checked = true)
    (metadata : context.storageField? "nodes" = some nodesMetadata)
    (sum : add256 lots (rawLots mappingBase (stateMemory state)
      (leftId mappingBase (stateMemory state) target)) = some ahead) :
    Stmt.eval (fuel+1) table context (cursorFrame state target target lots) prefixReturn =
      pure (.returned (cursorFrame state target target lots) [.word ahead]) := by
  let runtime := cursorFrame state target target lots
  let left := leftId mappingBase (stateMemory state) target
  let extra := rawLots mappingBase (stateMemory state) left
  have leftRead (n : Nat) :
      Expr.evalFuel (n+3) context runtime (memberRead "nodes" (.var "id") 0) =
        pure (.word left.toNat, runtime) :=
    eval_member (n+1) context runtime "nodes" (.var "id") 0 target left.toNat rfl
      (load_left context runtime target metadata)
  have extraRead (n : Nat) :
      Expr.evalFuel (n+5) context runtime
        (memberRead "nodes" (memberRead "nodes" (.var "id") 0) 3) =
        pure (.word extra, runtime) :=
    eval_member (n+3) context runtime "nodes" _ 3 left extra (leftRead n)
      (load_subtree_lots context runtime left metadata)
  have hAdd := add_checked sum
  have bounds : lots < 2^256 ∧ extra < 2^256 ∧ ahead < 2^256 := by
    change add256 lots extra = some ahead at sum
    unfold add256 at sum
    split at sum
    · have eq := Option.some.inj sum
      omega
    · contradiction
  have arithmetic (n : Nat) :
      Expr.evalFuel (n+7) context runtime
        (.binary .add (clean (.var "lots")) (clean (memberRead "nodes" (memberRead "nodes" (.var "id") 0) 3))) =
        pure (.word ahead, runtime) := by
    rw [Expr.evalFuel] <;> try (intro equality; cases equality)
    rw [eval_clean_word _ _ _ _ _ (extraRead n) bounds.2.1]
    have locals : Expr.evalFuel (n+5) context runtime (.var "lots") = pure (.word lots, runtime) := rfl
    change (do
      let (value, after) ← Expr.evalFuel (n+6) context runtime (clean (.var "lots"))
      let result ← BinaryOp.apply context.checked .add value (.word extra)
      pure (result, after) : SolI (Value × Runtime)) = _
    rw [eval_clean_word _ _ _ _ _ locals bounds.1]
    have applyAdd : BinaryOp.apply context.checked .add (.word lots) (.word extra) =
        .ok (.word ahead) := by
      unfold BinaryOp.apply
      simp only [Value.forceAbiLazy, Bind.bind, Except.bind, BinaryOp.applyWord,
        BinaryOp.preservesFixedBytesWidth, Bool.false_eq_true, ite_false]
      rw [checkedContext, hAdd]
      rfl
    change (do let result ← BinaryOp.apply context.checked .add (.word lots) (.word extra)
               pure (result, runtime) : SolI (Value × Runtime)) = _
    rw [applyAdd]
    rfl
  have returned (n : Nat) := eval_clean_word (n+8) context runtime _ ahead
    (eval_clean_word (n+7) context runtime _ ahead (arithmetic n) bounds.2.2) bounds.2.2
  let expr := clean (clean (.binary .add (clean (.var "lots"))
    (clean (memberRead "nodes" (memberRead "nodes" (.var "id") 0) 3))))
  have readReturn : Expr.evalReturnValue context runtime expr =
      pure (.word ahead, runtime) := by
    change Expr.evalFuel (expr.orderFuel+1) context runtime expr = _
    exact returned 6
  change Stmt.eval (fuel+1) table context runtime (.returnValues [expr]) = _
  rw [Stmt.eval]
  simp only [Expr.evalReturnList, Expr.evalReturnListFuel, Expr.listEvalFuel]
  rw [readReturn]
  rfl

end Inv54.PrefixExecution

#print axioms Inv54.PrefixExecution.eval_member
#print axioms Inv54.PrefixExecution.eval_prefixReturn
