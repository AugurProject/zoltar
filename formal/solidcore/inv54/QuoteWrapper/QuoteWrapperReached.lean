import QuoteWrapperBinding
import QuoteWrapperBridge

set_option maxHeartbeats 6000000
set_option maxRecDepth 8192

namespace Inv54.QuoteWrapper

open SolidCore.Solidity hiding Word Expr Stmt Ty
open SolidCore.Solidity.Source Inv51.Storage Inv54.QuoteRead Inv54.BidPrefix Inv54.PrefixExecution

private theorem then_pure {α β : Type} (value : α) (next : α → SolI β) :
    (pure value >>= next) = next value := rfl

private theorem prefix_body_of_search (fuel : Nat) (table : FunctionTable) (ctx : Context)
    (state : State) (id : Id) (ahead : Nat) (enough : 131 ≤ fuel)
    (root : ctx.storageField? "root" = some rootMetadata)
    (nodes : ctx.storageField? "nodes" = some nodesMetadata)
    (bids : ctx.storageField? "bids" = some bidsMetadata)
    (before : table.lookup? beforeKey = some beforeFunction)
    (found : run mappingBase (stateMemory state) id 137 (rootId (stateMemory state)) 0 = some ahead) :
    ∃ lots, ahead < 2^256 ∧
      Stmt.eval (fuel + 17) table { ctx with checked := true } (calleeFrame state id) prefixBody =
        pure (.returned (cursorFrame state id id lots).popScope.popScope [.word ahead]) := by
  let code := loopCode table ctx
  have iterations := iterationSteps_of_metadata table ctx state before nodes bids
  have steps : LoopSteps code state 8 :=
    ⟨eval_cursorTest code.context state, iterations.left, iterations.right⟩
  obtain ⟨lots, loop, sum⟩ := loop_of_run steps id 137 (fuel + 14) _ 0 ahead
    (by omega) (by decide) found
  refine ⟨lots, ?_, eval_prefixBody (fuel + 13) table code.context state id lots ahead
    rfl root nodes loop sum⟩
  unfold add256 at sum
  split at sum
  · have eq := Option.some.inj sum
    omega
  · contradiction

private theorem full_nat (id : Id) : (QuoteCut.fullId id).toNat = id.toNat := by
  simpa only [QuoteCut.fullId, BitVec.zeroExtend, BitVec.toNat_setWidth] using
    (Nat.mod_eq_of_lt (cursor_small id))

/-- Run the checked loop in the reached, rebased caller and in the isolated
    frame. The two executions use the same represented storage search. -/
theorem reached_prefix_block (fuel : Nat) (enough : 131 ≤ fuel)
    (model : TypeCheck.CheckedContract) (wrapper : WrapperBinding model)
    (binding : CheckedBinding model) (state : State) (id : Id) (capacity : BitVec 256)
    (ahead : Nat)
    (found : run mappingBase (stateMemory state) id 137 (rootId (stateMemory state)) 0 = some ahead) :
    let key := QuoteCut.fullId id
    let ready := capacityRuntime model.core state key capacity.toNat
    observedPrefix (fuel + 18) state key.toNat = some ahead ∧
    Stmt.eval (fuel + 21) model.core.table (entryContext model.core key) ready prefixBlock =
      if ahead < capacity.toNat then pure (.returned ready [.word 0])
      else pure (.normal ready) := by
  intro key ready
  let ctx := entryContext model.core key
  let table := model.core.table
  let ret := "_ret__bidPrefix_0"
  let arg := "_ic_arg_0"
  let hoist := "_sol_hoist_0"
  let tmp := ready.withFrame [(hoist, .word 0)]
  let args (word : Nat) := [(ret, Source.Value.word word), (arg, .word key.toNat)]
  let rebased := rebase ctx state
  obtain ⟨actualLots, fits, actual⟩ := prefix_body_of_search fuel table ctx rebased id ahead enough
    binding.root binding.nodes binding.bids binding.before (by simpa only [rebased, rebase_memory] using found)
  obtain ⟨isoLots, _, isolated⟩ := prefix_body_of_search fuel table model.core.context state id ahead enough
    binding.root binding.nodes binding.bids binding.before found
  let word := BitVec.ofNat 256 ahead
  have wordNat : word.toNat = ahead := Nat.mod_eq_of_lt fits
  have keyNat : key.toNat = id.toNat := full_nat id
  have actualFrame : { tmp.withFrame (args 0) with locals := [prefixFrame key] } =
      calleeFrame rebased id := by
    change { Runtime.ofState rebased with locals := [prefixFrame key] } = _
    simp only [prefixFrame, keyNat, calleeFrame]
  have isolatedFrame : { Runtime.ofState state with locals := [prefixFrame key] } =
      calleeFrame state id := by
    simp only [prefixFrame, keyNat, calleeFrame]
  have captured := observed_prefix_at_capture (fuel + 17) model wrapper state key
    (tmp.withFrame (args 0)) tmp.locals prefixFunction (prefixFrame key) rfl binding.bidPrefix
    (prefix_frame prefixFunction key rfl rfl) rfl word
    (cursorFrame rebased id id actualLots).popScope.popScope
    (cursorFrame state id id isoLots).popScope.popScope
    (by rw [actualFrame, wordNat]; exact actual)
    (by rw [isolatedFrame, wordNat]; exact isolated)
  rw [wordNat] at captured
  refine ⟨captured.1, ?_⟩
  have call : Stmt.eval (fuel + 19) table ctx (tmp.withFrame (args 0))
      (captureWordCall wrapperPrefixKey [.var arg] ret) =
      pure (.normal (tmp.withFrame (args ahead))) := captured.2
  let updated := ready.withFrame [(hoist, .word ahead)]
  have pushArg : (tmp.pushScope.declareLocal arg (.word key.toNat)).declareLocal ret (.word 0) =
      tmp.withFrame (args 0) := rfl
  have readKey : (QuoteWrapper.clean (.var "bidId")).eval ctx tmp.pushScope =
      pure (.word key.toNat, tmp.pushScope) :=
    eval_clean_word 2 ctx tmp.pushScope _ _ rfl key.isLt
  have declArg := declare_of (fuel + 18) table ctx tmp.pushScope .uint256 arg
    (QuoteWrapper.clean (.var "bidId")) (.word key.toNat) readKey rfl
  have setHoist := assign_var (fuel + 18) table ctx (tmp.withFrame (args ahead))
    (updated.withFrame (args ahead)) hoist ret ahead rfl rfl (by
      simp [tmp, updated, hoist, args, ret, arg, Runtime.withFrame,
        ResolvedLValue.write, Runtime.assignLocal?, Runtime.lookupLocal?,
        LocalEnv.lookup?, Frame.lookup?, LocalEnv.assign?, Frame.assign?, Value.coerceLike?])
  have inner : Stmt.eval (fuel + 20) table ctx tmp (.block [
      .varDecl .uint256 arg (some (QuoteWrapper.clean (.var "bidId"))), .varDecl .uint256 ret none,
      captureWordCall wrapperPrefixKey [.var arg] ret, .assign (.var hoist) (.var ret)]) =
      pure (.normal updated) := by
    refine block_of _ _ _ _ _ (.normal (updated.withFrame (args ahead))) ?_
    rw [next_of _ _ _ _ _ _ _ declArg,
      next_of _ _ _ _ _ _ _ (default_word (fuel + 18) table ctx _ ret), pushArg,
      next_of _ _ _ _ _ _ _ call, next_of _ _ _ _ _ _ _ setHoist]
    rw [Stmt.evalList]
  let view := updated.declareLocal "#view4699" (.word ahead)
  have readHoist : (QuoteWrapper.clean (.var hoist)).eval ctx updated = pure (.word ahead, updated) :=
    eval_clean_word 2 ctx updated _ _ rfl fits
  have declView := declare_of (fuel + 19) table ctx updated .uint256 "#view4699"
    (QuoteWrapper.clean (.var hoist)) (.word ahead) readHoist rfl
  have left : (QuoteWrapper.clean (.var "#view4699")).evalFuel 3 ctx view = pure (.word word.toNat, view) :=
    eval_clean_word 2 ctx view _ _ (by rw [wordNat]; rfl) word.isLt
  have right : (QuoteWrapper.clean (.var "capacity")).evalFuel 3 ctx view = pure (.word capacity.toNat, view) :=
    eval_clean_word 2 ctx view _ _ rfl capacity.isLt
  have compare := eval_prefix_comparison (fuel + 18) table ctx view word capacity left right
  rw [wordNat] at compare
  have finish (result : Result)
      (step : Stmt.eval (fuel + 20) table ctx view
        (.ifElse (.binary .lt (QuoteWrapper.clean (.var "#view4699")) (QuoteWrapper.clean (.var "capacity")))
          (.returnValues [.word 0]) .skip) = pure result) :
      Stmt.eval (fuel + 21) table ctx ready prefixBlock = pure (result.mapRuntime Runtime.popScope) := by
    unfold prefixBlock
    refine block_of _ _ _ _ _ result ?_
    rw [next_of _ _ _ _ _ _ _ (default_word (fuel + 19) table ctx ready.pushScope hoist)]
    change Stmt.evalList (fuel + 20) table ctx tmp _ = _
    rw [next_of _ _ _ _ _ _ _ inner, next_of _ _ _ _ _ _ _ declView, Stmt.evalList, step]
    cases result <;> simp only [Stmt.evalList, then_pure]
  by_cases short : ahead < capacity.toNat
  · rw [ite_eq_left short] at compare ⊢
    exact finish _ compare
  · rw [ite_eq_right short] at compare ⊢
    exact finish _ compare

end Inv54.QuoteWrapper

#print axioms Inv54.QuoteWrapper.reached_prefix_block
