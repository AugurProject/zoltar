import PrefixLoop

set_option autoImplicit false
set_option maxRecDepth 4096

namespace Inv54.PrefixExecution

open SolidCore.Solidity hiding Word Expr
open SolidCore.Solidity.Source hiding Word
open Inv54.BidPrefix Inv54.QuoteRead Inv51.Storage

def clean (expr : Expr) : Expr := .castOp .uintCleanup 256 expr

def cursorTest : Expr := .binary .ne (clean (.var "id")) (clean (.var "target"))

theorem cursor_small (id : Id) : id.toNat < 2^256 :=
  Nat.lt_trans id.isLt (by decide)

theorem cleanup_word (checked : Bool) {value : Nat} (fits : value < 2^256) :
    uintCleanup? checked 256 (.word value) = .ok (.word value) := by
  have norm : Shared.norm value = value := Nat.mod_eq_of_lt fits
  change (if checked && !(Shared.norm (Shared.norm value) < 2^256) then Except.error RevertData.overflow else
    Except.ok (Value.word (Shared.norm (Shared.norm value) % 2^256))) = _
  simp only [norm, Nat.mod_eq_of_lt fits]
  have comparison : decide (value < 2^256) = true := decide_eq_true fits
  rw [comparison]
  cases checked <;> rfl

theorem eval_cursorTest (context : Context) (state : State) (target cursor : Id) (lots : Nat) :
    Expr.eval context (cursorFrame state target cursor lots) cursorTest =
      pure (.word (boolWord (cursor != target)), cursorFrame state target cursor lots) := by
  let runtime := cursorFrame state target cursor lots
  have cleaned (fuel : Nat) (name : String) (value : Nat)
      (read : Expr.evalFuel (fuel+1) context runtime (.var name) = pure (.word value, runtime))
      (fits : value < 2^256) :
      Expr.evalFuel (fuel+2) context runtime (clean (.var name)) = pure (.word value, runtime) := by
    rw [clean, Expr.evalFuel, read]
    change (do let v ← uintCleanup? context.checked 256 (.word value)
               pure (v, runtime) : SolI (Value × Runtime)) = _
    rw [cleanup_word _ fits]
    rfl
  change Expr.evalFuel (cursorTest.orderFuel+1) context runtime cursorTest = _
  unfold cursorTest
  rw [Expr.evalFuel] <;> try (intro equality; cases equality)
  simp only [Expr.orderFuel, clean] at cleaned ⊢
  rw [cleaned 3 "target" target.toNat rfl (cursor_small target)]
  change (do
    let (a, after) ← Expr.evalFuel 5 context runtime (.castOp .uintCleanup 256 (.var "id"))
    let v ← BinaryOp.apply context.checked .ne a (.word target.toNat)
    pure (v, after) : SolI (Value × Runtime)) = _
  rw [
    cleaned 3 "id" cursor.toNat rfl (cursor_small cursor)]
  change (pure (f := SolI) (Value.word (boolWord (!(Shared.norm cursor.toNat ==
      Shared.norm target.toNat))), runtime)) = _
  rw [show Shared.norm cursor.toNat = cursor.toNat from Nat.mod_eq_of_lt (cursor_small cursor),
    show Shared.norm target.toNat = target.toNat from Nat.mod_eq_of_lt (cursor_small target)]
  by_cases same : cursor = target
  · subst cursor
    simp [runtime]
  · have notNat : cursor.toNat ≠ target.toNat := fun h => same (BitVec.toNat_inj.mp h)
    rw [show (cursor.toNat == target.toNat) = false from beq_eq_false_iff_ne.mpr notNat,
      show (cursor != target) = true by simpa using same]
    rfl

theorem add_checked {a b sum : Nat} (h : add256 a b = some sum) :
    checkedAdd true a b = .ok sum := by
  unfold add256 at h
  split at h
  · rename_i fits
    obtain rfl := Option.some.inj h
    have aBound : a < 2^256 := by omega
    have bBound : b < 2^256 := by omega
    unfold checkedAdd
    rw [show Shared.norm a = a from Nat.mod_eq_of_lt aBound,
      show Shared.norm b = b from Nat.mod_eq_of_lt bBound]
    simp only [wordModulus, Shared.wordModulus, Bool.true_and]
    -- Lean 4.36 keeps the condition as `decide (_ ≤ _) = true`; case on it directly.
    split
    · rename_i over
      exact absurd (of_decide_eq_true over) (show ¬ EvmYul.UInt256.size ≤ a + b from Nat.not_le.mpr fits)
    have val (x : Nat) (bound : x < 2^256) : (Shared.toEvmWord x).val.val = x := by
      change (x % 2^256) % 2^256 = x
      rw [Nat.mod_eq_of_lt bound, Nat.mod_eq_of_lt bound]
    change Except.ok ((((Shared.toEvmWord a).val.val + (Shared.toEvmWord b).val.val)
      % 2^256) % 2^256) = _
    rw [val _ aBound, val _ bBound, Nat.mod_eq_of_lt fits, Nat.mod_eq_of_lt fits]
  · contradiction

end Inv54.PrefixExecution

#print axioms Inv54.PrefixExecution.eval_cursorTest
#print axioms Inv54.PrefixExecution.add_checked
