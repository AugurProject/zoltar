import PrefixReturn

set_option autoImplicit false
set_option maxHeartbeats 600000
set_option maxRecDepth 8192

namespace Inv54.PrefixExecution

open SolidCore.Solidity hiding Word Expr Stmt BinaryOp
open SolidCore.Solidity.Source hiding Word
open Inv54.BidPrefix Inv54.QuoteRead Inv51.Storage

private theorem toEvmWord_exact (word : Nat) (fits : word < 2 ^ 256) :
    (Shared.toEvmWord word).val.val = word := by
  change (word % 2^256) % 2^256 = _
  rw [Nat.mod_eq_of_lt fits, Nat.mod_eq_of_lt fits]

private theorem ltWord_exact {a b : Nat} (aFits : a < 2^256) (bFits : b < 2^256) :
    Shared.ltWord a b = boolWord (decide (a < b)) := by
  have cmp : ((Shared.toEvmWord a) < (Shared.toEvmWord b)) ↔ a < b := by
    change (Shared.toEvmWord a).val.val < (Shared.toEvmWord b).val.val ↔ _
    rw [toEvmWord_exact _ aFits, toEvmWord_exact _ bFits]
  unfold Shared.ltWord Shared.liftEvmBinary EvmYul.UInt256.lt
  by_cases h : a < b
  · rw [decide_eq_true (cmp.mpr h), decide_eq_true h]
    rfl
  · rw [decide_eq_false (fun n => h (cmp.mp n)), decide_eq_false h]
    rfl

private theorem eval_comparison (fuel : Nat) (context : Context) (runtime : Runtime)
    (left right : Expr) (a b : Nat)
    (l : Expr.evalFuel fuel context runtime left = pure (.word a, runtime))
    (r : Expr.evalFuel fuel context runtime right = pure (.word b, runtime))
    (aFits : a < 2^256) (bFits : b < 2^256) :
    Expr.evalFuel (fuel+1) context runtime (.binary .lt left right) =
        pure (.word (boolWord (decide (a < b))), runtime) ∧
    Expr.evalFuel (fuel+1) context runtime (.binary .eq left right) =
        pure (.word (boolWord (a == b)), runtime) := by
  constructor
  · rw [Expr.evalFuel.eq_def]
    change (do
      let (rhs, rt) ← Expr.evalFuel fuel context runtime right
      let (lhs, final) ← Expr.evalFuel fuel context rt left
      let value ← BinaryOp.apply context.checked .lt lhs rhs
      pure (value, final) : SolI (Value × Runtime)) = _
    rw [r]
    change (do
      let (lhs, final) ← Expr.evalFuel fuel context runtime left
      let value ← BinaryOp.apply context.checked .lt lhs (.word b)
      pure (value, final) : SolI (Value × Runtime)) = _
    rw [l]
    change pure (f := SolI) (Value.word (Shared.ltWord a b), runtime) = _
    rw [ltWord_exact aFits bFits]
  · rw [Expr.evalFuel.eq_def]
    change (do
      let (rhs, rt) ← Expr.evalFuel fuel context runtime right
      let (lhs, final) ← Expr.evalFuel fuel context rt left
      let value ← BinaryOp.apply context.checked .eq lhs rhs
      pure (value, final) : SolI (Value × Runtime)) = _
    rw [r]
    change (do
      let (lhs, final) ← Expr.evalFuel fuel context runtime left
      let value ← BinaryOp.apply context.checked .eq lhs (.word b)
      pure (value, final) : SolI (Value × Runtime)) = _
    rw [l]
    change pure (f := SolI) (Value.word (boolWord (wordEq a b)), runtime) = _
    unfold wordEq
    rw [show Shared.norm a = a from Nat.mod_eq_of_lt aFits,
      show Shared.norm b = b from Nat.mod_eq_of_lt bFits]

def comparisonFrame (state : State) (target cursor : Id) : Runtime :=
  let memory := stateMemory state
  { Runtime.ofState state with locals := [
    [("second", .word (price mappingBase memory cursor)), ("first", .word (price mappingBase memory target))],
    [], [("a", .word target.toNat), ("b", .word cursor.toNat), ("_ret0", .word 0)]] }

theorem price_fits (state : State) (id : Id) :
    price mappingBase (stateMemory state) id < 2^256 :=
  (readField bidMinimumField (stateMemory state (bidCell mappingBase id 2))).isLt

theorem eval_bidMinimum (context : Context) (runtime : Runtime) (parameter : String) (id : Id)
    (metadata : context.storageField? "bids" = some bidsMetadata)
    (readId : Expr.evalFuel 4 context runtime (.var parameter) = pure (.word id.toNat, runtime)) :
    Expr.eval context runtime (bidMinimum parameter) =
      pure (.word (price mappingBase (stateMemory runtime.state) id), runtime) := by
  change Expr.evalFuel 7 context runtime (clean (memberRead "bids" (.var parameter) 4)) = _
  exact eval_clean_word 6 context runtime _ _
    (eval_member 4 context runtime "bids" (.var parameter) 4 id _ readId
      (load_bid_minimum context runtime id metadata)) (price_fits runtime.state id)

theorem eval_beforeCompare (context : Context) (state : State) (target cursor : Id) :
    Expr.eval context (comparisonFrame state target cursor) beforeCompare =
      pure (.word (boolWord (decide (isEarlier state target cursor))),
        comparisonFrame state target cursor) := by
  let runtime := comparisonFrame state target cursor
  let a := price mappingBase (stateMemory state) target
  let b := price mappingBase (stateMemory state) cursor
  have aFits := price_fits state target
  have bFits := price_fits state cursor
  have first (n : Nat) : Expr.evalFuel (n+2) context runtime (clean (.var "first")) =
      pure (.word a, runtime) :=
    eval_clean_word (n+1) context runtime _ a rfl aFits
  have second (n : Nat) : Expr.evalFuel (n+2) context runtime (clean (.var "second")) =
      pure (.word b, runtime) :=
    eval_clean_word (n+1) context runtime _ b rfl bFits
  have lhs (n : Nat) : Expr.evalFuel (n+2) context runtime (clean (.var "a")) =
      pure (.word target.toNat, runtime) :=
    eval_clean_word (n+1) context runtime _ _ rfl (cursor_small target)
  have rhs (n : Nat) : Expr.evalFuel (n+2) context runtime (clean (.var "b")) =
      pure (.word cursor.toNat, runtime) :=
    eval_clean_word (n+1) context runtime _ _ rfl (cursor_small cursor)
  have priceCmp (n : Nat) := eval_comparison (n+2) context runtime _ _ _ _
    (first n) (second n) aFits bFits
  have idCmp (n : Nat) := (eval_comparison (n+2) context runtime _ _ _ _
    (lhs n) (rhs n) (cursor_small target) (cursor_small cursor)).1
  let equal := Expr.binary .eq (clean (.var "first")) (clean (.var "second"))
  let lowerId := Expr.binary .lt (clean (.var "a")) (clean (.var "b"))
  have both (n : Nat) : Expr.evalFuel (n+4) context runtime (.binary .boolAnd equal lowerId) =
      pure (.word (boolWord ((a == b) && decide (target.toNat < cursor.toNat))), runtime) := by
    rw [Expr.evalFuel.eq_def]
    change (do
      let (value, rt) ← Expr.evalFuel (n+3) context runtime equal
      let word ← value.expectWord
      if wordTruthy word then
        let (idValue, final) ← Expr.evalFuel (n+3) context rt lowerId
        let idWord ← idValue.expectWord
        pure (.word (boolWord (wordTruthy idWord)), final)
      else pure (.word 0, rt) : SolI (Value × Runtime)) = _
    rw [show Expr.evalFuel (n+3) context runtime equal = _ from (priceCmp n).2]
    cases hEq : a == b
    · rfl
    · change (do
        let (idValue, final) ← Expr.evalFuel (n+3) context runtime lowerId
        let idWord ← idValue.expectWord
        pure (.word (boolWord (wordTruthy idWord)), final) : SolI (Value × Runtime)) = _
      rw [show Expr.evalFuel (n+3) context runtime lowerId = _ from idCmp n]
      cases decide (target.toNat < cursor.toNat) <;> rfl
  change Expr.evalFuel (beforeCompare.orderFuel+1) context runtime beforeCompare = _
  unfold beforeCompare
  rw [Expr.evalFuel.eq_def]
  change (do
    let (value, rt) ← Expr.evalFuel 17 context runtime (.binary .lt (clean (.var "first")) (clean (.var "second")))
    let word ← value.expectWord
    if wordTruthy word then pure (.word 1, rt)
    else
      let (right, final) ← Expr.evalFuel 17 context rt (.binary .boolAnd equal lowerId)
      let rightWord ← right.expectWord
      pure (.word (boolWord (wordTruthy rightWord)), final) : SolI (Value × Runtime)) = _
  rw [(priceCmp 14).1]
  by_cases lower : a < b
  · rw [decide_eq_true lower, decide_eq_true (show isEarlier state target cursor from Or.inl lower)]
    rfl
  · rw [decide_eq_false lower]
    change (do
      let (right, final) ← Expr.evalFuel 17 context runtime (.binary .boolAnd equal lowerId)
      let rightWord ← right.expectWord
      pure (.word (boolWord (wordTruthy rightWord)), final) : SolI (Value × Runtime)) = _
    rw [both 13]
    by_cases tied : a = b
    · rw [beq_iff_eq.mpr tied]
      by_cases smaller : target.toNat < cursor.toNat
      · rw [decide_eq_true smaller, decide_eq_true (show isEarlier state target cursor from Or.inr ⟨tied, smaller⟩)]
        rfl
      · rw [decide_eq_false smaller, decide_eq_false
          (show ¬ isEarlier state target cursor from fun p => p.elim lower (fun h => smaller h.2))]
        rfl
    · rw [beq_eq_false_iff_ne.mpr tied, decide_eq_false
        (show ¬ isEarlier state target cursor from fun p => p.elim lower (fun h => tied h.1))]
      rfl

end Inv54.PrefixExecution

#print axioms Inv54.PrefixExecution.eval_beforeCompare
#print axioms Inv54.PrefixExecution.eval_bidMinimum
