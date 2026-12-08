import QuoteWrapperMin

set_option maxHeartbeats 4000000
set_option maxRecDepth 8192

namespace Inv54.QuoteWrapper

open SolidCore.Solidity SolidCore.Solidity.Source Inv54.QuoteRead Inv18.PublicView

private theorem then_pure {α β : Type} (value : α) (next : α → SolI β) :
    (pure value >>= next) = next value := rfl

private theorem product_option (a b : BitVec 256) :
    (checkedMul true a.toNat b.toNat).toOption =
      if a.toNat * b.toNat < 2^256 then some (a.toNat * b.toNat) else none := by
  have cleanWord (x : BitVec 256) : Shared.norm x.toNat = x.toNat := Nat.mod_eq_of_lt x.isLt
  have val (x : BitVec 256) : (Shared.toEvmWord x.toNat).val.val = x.toNat := by
    change (x.toNat % 2^256) % 2^256 = x.toNat
    simp [Nat.mod_eq_of_lt x.isLt]
  by_cases fits : a.toNat * b.toNat < 2^256
  · have bound : ¬ wordModulus ≤ a.toNat * b.toNat := Nat.not_le.mpr fits
    simp only [checkedMul, cleanWord, Bool.true_and, decide_eq_false bound, ite_eq_left fits]
    change some ((((Shared.toEvmWord a.toNat).val.val *
        (Shared.toEvmWord b.toNat).val.val) % 2^256) % 2^256) = _
    rw [val, val, Nat.mod_eq_of_lt fits, Nat.mod_eq_of_lt fits]
  · have bound : wordModulus ≤ a.toNat * b.toNat := Nat.le_of_not_gt fits
    simp only [checkedMul, cleanWord, Bool.true_and, decide_eq_true bound, ite_eq_right fits]
    rfl

/-- The remaining prefix obligations after a successful checked division.
    Each case starts from the caller runtime computed by the capacity stage. -/
structure ActiveStages (fuel : Nat) (model : TypeCheck.CheckedContract)
    (state : State) (key : BitVec 256) : Prop where
  prefixOutcome :
    let memory := stateMemory state
    let ctx := entryContext model.core key
    ∀ q, checkedDiv true (readScalars memory).inventoryAttoRep.toNat
      (bidWord memory key 2).toNat = .ok q →
      let limit := mathMin (readScalars memory).targetLots (BitVec.ofNat 256 q)
      let ready := capacityRuntime model.core state key limit.toNat
      match observedPrefix (fuel + 18) state key.toNat with
      | none => ∃ stopped err, Stmt.eval (fuel + 21) model.core.table ctx ready prefixBlock =
          pure (.reverted stopped err)
      | some ahead =>
        if ahead < limit.toNat then
          ∃ stopped, Stmt.eval (fuel + 21) model.core.table ctx ready prefixBlock =
            pure (.returned stopped [.word 0])
        else ∃ terminal,
          Stmt.eval (fuel + 21) model.core.table ctx ready prefixBlock = pure (.normal terminal) ∧
          terminal.lookupStorageBase? "bid" =
            some (.slot (mappingBase key (BitVec.ofNat 256 Inv51.Storage.bidsSlot)).toNat bidLayout) ∧
          stateMemory terminal.state = memory

theorem observed_of_stages (fuel : Nat) (model : TypeCheck.CheckedContract)
    (binding : WrapperBinding model) (library : MinBinding model.core.table)
    (state : State) (key : BitVec 256)
    (stages : blocked (stateMemory state) key = false → ActiveStages fuel model state key) :
    observed (fuel + 23) state key.toNat =
      (execute (stateMemory state) key (fun arg => observedPrefix (fuel + 18) state arg.toNat)).map
        ABI.encodeWord := by
  cases guard : blocked (stateMemory state) key with
  | true =>
    let rt := (entryRuntime model.core state key).pushScope.pushScope
    have stop := blocked_inner (fuel + 19) model.core.table (entryContext model.core key) rt
      activeBody key rfl (binding.bids key) (binding.finalized key) guard
    rw [wrapper_return (fuel + 21) model binding state key _ 0 stop, blocked_returns_zero _ _ _ guard]
    rfl
  | false =>
    let memory := stateMemory state
    let ctx := entryContext model.core key
    let table := model.core.table
    let start := (entryRuntime model.core state key).pushScope.pushScope
    let bound := boundRuntime model.core state key
    have enter := eval_active_inner (fuel + 19) table ctx start key rfl
      (binding.bids key) (binding.finalized key)
      (show blocked (stateMemory start.state) key = false from guard)
    change Stmt.evalList (fuel + 21) table ctx start innerBody =
      Stmt.evalList (fuel + 21) table ctx bound activeBody at enter
    have declare : Stmt.eval (fuel + 21) table ctx bound (.varDecl .uint256 "_sol_hoist_0" none) =
        pure (.normal (minRuntime model.core state key 0)) := by
      simp only [Stmt.eval, minRuntime, bound, Ty.defaultValue]
    have fail (after : Runtime) (err : RevertData)
        (halt : Stmt.evalList (fuel + 21) table ctx bound activeBody =
          pure (.reverted after err)) :
        observed (fuel + 23) state key.toNat = none :=
      wrapper_revert (fuel + 21) model binding state key after err (enter.trans halt)
    have finish (after : Runtime) (amount : Nat)
        (returned : Stmt.evalList (fuel + 21) table ctx bound activeBody =
          pure (.returned after [.word amount])) :
        observed (fuel + 23) state key.toNat = some (ABI.encodeWord amount) :=
      wrapper_return (fuel + 21) model binding state key after amount (enter.trans returned)
    have reduce (quotient : Nat)
        (division : checkedDiv true (readScalars memory).inventoryAttoRep.toNat
          (bidWord memory key 2).toNat = .ok quotient) :
        execute memory key (fun arg => observedPrefix (fuel + 18) state arg.toNat) =
          (observedPrefix (fuel + 18) state key.toNat).bind (fun ahead =>
            if ahead < (mathMin (readScalars memory).targetLots (BitVec.ofNat 256 quotient)).toNat
            then some 0
            else (checkedMul true (bidWord memory key 1).toNat (readScalars memory).lotAttoEth.toNat).toOption) := by
      unfold execute
      rw [show blocked memory key = false from guard]
      simp only [Bool.false_eq_true, ite_false, division, Except.toOption, Bind.bind, Option.bind]
      rfl
    cases divResult : checkedDiv true (readScalars memory).inventoryAttoRep.toNat
        (bidWord memory key 2).toNat with
    | error err =>
      have boundBid : (minRuntime model.core state key 0).pushScope.lookupStorageBase? "bid" =
          some (.slot (mappingBase key (BitVec.ofNat 256 Inv51.Storage.bidsSlot)).toNat bidLayout) := by
        rw [model_slot]
        rfl
      obtain ⟨after, stop⟩ := min_block_div_revert (fuel + 19) table ctx (minRuntime model.core state key 0) key
        (binding.target key) (binding.inventory key) boundBid err divResult
      rw [fail after err (by simp only [activeBody, Stmt.evalList, declare, then_pure, stop])]
      change none = (execute memory key _).map _
      simp [execute, show blocked memory key = false from guard, divResult, Except.toOption]
    | ok q =>
      let limit := mathMin (readScalars memory).targetLots (BitVec.ofNat 256 q)
      let afterMin := minRuntime model.core state key limit.toNat
      let ready := capacityRuntime model.core state key limit.toNat
      obtain ⟨minRun, capacityRun⟩ := eval_capacity_stage fuel model binding library state key q divResult
      have prefixRun := (stages guard).prefixOutcome q divResult
      change Stmt.eval (fuel + 21) table ctx (minRuntime model.core state key 0) minBlock =
        pure (.normal afterMin) at minRun
      change Stmt.eval (fuel + 21) table ctx afterMin capacityDecl =
        pure (.normal ready) at capacityRun
      have residual : Stmt.evalList (fuel + 21) table ctx bound activeBody =
          Stmt.evalList (fuel + 21) table ctx ready
            [prefixBlock, .returnValues [clean (clean productExpr)]] := by
        change Stmt.evalList (fuel + 21) table ctx bound
          [.varDecl .uint256 "_sol_hoist_0" none, minBlock, capacityDecl, prefixBlock,
           .returnValues [clean (clean productExpr)]] = _
        simp only [Stmt.evalList, declare, then_pure, minRun, capacityRun]
      change _ = (execute memory key _).map _
      rw [reduce q divResult]
      cases aheadResult : observedPrefix (fuel + 18) state key.toNat with
      | none =>
        rw [aheadResult] at prefixRun
        obtain ⟨after, err, stopped⟩ := prefixRun
        exact fail after err (by rw [residual, Stmt.evalList, stopped]; rfl)
      | some ahead =>
        rw [aheadResult] at prefixRun
        dsimp only at prefixRun
        by_cases short : ahead < (mathMin (readScalars memory).targetLots (BitVec.ofNat 256 q)).toNat
        · rw [ite_eq_left short] at prefixRun
          obtain ⟨after, stopped⟩ := prefixRun
          have out := finish after 0 (by rw [residual, Stmt.evalList, stopped]; rfl)
          simpa only [Option.bind_some, Option.map_some, ite_eq_left short] using out
        · rw [ite_eq_right short] at prefixRun
          obtain ⟨terminal, continued, bidAlias, sameMemory⟩ := prefixRun
          let slot := mappingBase key (BitVec.ofNat 256 Inv51.Storage.bidsSlot)
          let lots := bidWord memory key 1
          let lotValue := (readScalars memory).lotAttoEth
          have lotRead := (read_bid_amounts ctx terminal slot).1
          rw [sameMemory] at lotRead
          have lotsRead : (bidMember 3).evalFuel 4 ctx terminal = pure (.word lots.toNat, terminal) :=
            eval_bid_member 1 ctx terminal slot.toNat 3 lots.toNat bidAlias lotRead
          have left := eval_cleanup_word 4 ctx terminal (bidMember 3) lots lotsRead
          have right := eval_clean_scalar 3 ctx terminal "lotAttoEth" 1 (binding.lotValue key)
          rw [sameMemory] at right
          have ret := eval_product_return (fuel + 20) table ctx terminal lots lotValue rfl left right
          have joined : Stmt.evalList (fuel + 21) table ctx bound activeBody =
            Stmt.evalList (fuel + 21) table ctx terminal [.returnValues [clean (clean productExpr)]] := by
            rw [residual, Stmt.evalList, continued]
            rfl
          by_cases fits : lots.toNat * lotValue.toNat < 2^256
          · rw [ite_eq_left fits] at ret
            have out := finish terminal (lots.toNat * lotValue.toNat)
              (by rw [joined, Stmt.evalList, ret]; rfl)
            have product : (checkedMul true lots.toNat lotValue.toNat).toOption =
                some (lots.toNat * lotValue.toNat) := by
              rw [product_option, ite_eq_left fits]
            simpa only [Option.bind_some, Option.map_some, ite_eq_right short,
              ← show lots = bidWord memory key 1 from rfl,
              ← show lotValue = (readScalars memory).lotAttoEth from rfl, product] using out
          · rw [ite_eq_right fits] at ret
            have out := fail terminal .overflow (by rw [joined, Stmt.evalList, ret]; rfl)
            have product : (checkedMul true lots.toNat lotValue.toNat).toOption = none := by
              rw [product_option, ite_eq_right fits]
            change _ = (if ahead < limit.toNat then some 0
              else (checkedMul true lots.toNat lotValue.toNat).toOption).map ABI.encodeWord
            rwa [ite_eq_right short, product]

theorem interpreter_bridge_of_stages (fuel : Nat) (model : TypeCheck.CheckedContract)
    (binding : WrapperBinding model) (library : MinBinding model.core.table)
    (state : State) (key : BitVec 256)
    (stages : blocked (stateMemory state) key = false → ActiveStages fuel model state key) :
    InterpreterBridge (fuel + 23) (fuel + 18) state key := by
  intro output success
  rw [← observed_of_stages fuel model binding library state key stages]
  exact success

end Inv54.QuoteWrapper

#print axioms Inv54.QuoteWrapper.interpreter_bridge_of_stages
#print axioms Inv54.QuoteWrapper.observed_of_stages
