import QuoteWrapperReached

set_option maxHeartbeats 6000000
set_option maxRecDepth 8192

namespace Inv54.QuoteWrapper

open SolidCore.Solidity.Source Inv18.PublicView Inv51.Storage Inv54.BidPrefix Inv54.QuoteRead Inv54.PrefixExecution

private theorem represented_stages (fuel : Nat) (enough : 131 ≤ fuel)
    (state : State) (id : Id) (ahead : Nat)
    (found : run mappingBase (stateMemory state) id 137 (rootId (stateMemory state)) 0 = some ahead) :
    ActiveStages fuel checkedPrefixModel state (QuoteCut.fullId id) := by
  constructor
  dsimp only
  intro q _
  let key := QuoteCut.fullId id
  let limit := mathMin (readScalars (stateMemory state)).targetLots (BitVec.ofNat 256 q)
  let ready := capacityRuntime checkedPrefixModel.core state key limit.toNat
  obtain ⟨observedRun, reached⟩ := reached_prefix_block fuel enough checkedPrefixModel
    checked_wrapper_binding checked_binding state id limit ahead found
  rw [observedRun]
  dsimp only
  by_cases short : ahead < limit.toNat
  · rw [ite_eq_left short] at reached ⊢
    exact ⟨ready, reached⟩
  · rw [ite_eq_right short] at reached ⊢
    refine ⟨ready, reached, ?_, rfl⟩
    rw [model_slot]
    rfl

/-- At the matched fuels, the public ABI result is the encoded quote on a
    reachable represented book, and both QuoteRead interfaces follow. -/
theorem abi_return_of_represents {state : State} {book : Inv51.Auction}
    (reachable : Inv51.Reachable book)
    (represented : Represents mappingBase (stateMemory state)
      (rootId (stateMemory state)) book.root.erase)
    (bid : Inv51.Entry) (member : bid ∈ book.root.erase.entries) (id : Id)
    (key : id.toNat = bid.1) (fuel : Nat) (enough : 131 ≤ fuel) :
    let full := QuoteCut.fullId id
    observed (fuel + 23) state full.toNat =
      (CommittedHistory.quoteAt mappingBase (stateMemory state) id).map ABI.encodeWord ∧
    InterpreterBridge (fuel + 23) (fuel + 18) state full ∧
    PrefixBridge (fuel + 18) state full := by
  intro full
  have found := represented_prefix reachable represented bid member id key 137 (by decide)
  have stages := represented_stages fuel enough state id _ found
  have prefixMatches := prefixBridge_of_represents reachable represented bid member id key
    (fuel + 18) (by omega)
  have observedEq := observed_of_stages fuel checkedPrefixModel checked_wrapper_binding
    checked_min_binding state full (fun _ => stages)
  refine ⟨?_, ?_, prefixMatches⟩
  · rw [observedEq, ← execute_quoteAt]
    dsimp only [full]
    cases guard : blocked (stateMemory state) (QuoteCut.fullId id) with
    | false => simp only [execute, guard, Bool.false_eq_true, ite_false, prefixMatches guard]
    | true => rw [blocked_returns_zero _ _ _ guard, blocked_returns_zero _ _ _ guard]
  · intro output success
    exact observedEq.symm.trans success

end Inv54.QuoteWrapper

#print axioms Inv54.QuoteWrapper.abi_return_of_represents
