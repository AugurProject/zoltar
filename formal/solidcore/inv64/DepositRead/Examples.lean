import DepositRead

set_option autoImplicit false

namespace Inv64.DepositRead.Examples

open CanonicalRescue (TokenState Observation Binding ordinaryRescue)

private def context : Context := ⟨2, 8, 0, true, false, false, 0, 7, 9⟩
private def leaf : Leaf := ⟨12, 1, 81, 100, maxHealthy 81 100 10000, false, false, 6, 3, 1⟩
private def storage : Storage where
  owners owner := if owner = 1 then ⟨5, 0, 3⟩ else ⟨0, 0, 0⟩
  leaves id := if id = 5 then leaf else ⟨0, 0, 0, 0, 0, false, false, 0, 0, 0⟩
  cash := ⟨0, 0⟩

private def market : Market :=
  ⟨10, 11, 900000000000000000, 1000000, 10000, 818181818181818181, 7, 4, fun _ _ => 2⟩
private def prices : Prices :=
  ⟨market, 818181818181818181, 1000000000000000000⟩

private def opened (entry : Entry) : Prop :=
  ∃ p : Prefix, depositPrefix context storage entry 19 = some p ∧ p.owner = 1 ∧
    rescueRead prices p 19 = some (positions storage 1, healed market (positions storage 1) 19)

private theorem open_as_owner (entry : Entry) (auth : resolve context entry = some 1) :
    opened entry := by
  obtain ⟨p, hp, owner, read⟩ := entry_to_live_rescue (s := storage) (prices := prices) (amount := 19)
    auth ⟨rfl, rfl⟩ (by decide) (by decide) (by decide) rfl (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide)
  exact ⟨p, hp, owner, read⟩

theorem direct_owner : opened (.direct 1) :=
  open_as_owner _ (resolve_direct context 1 rfl rfl (by decide))

theorem sponsored_owner : opened (.report 8 1) :=
  open_as_owner _ (resolve_report context 8 1 rfl rfl rfl rfl (by decide))

theorem spoofed_report :
    depositPrefix context storage (.report 3 1) 19 = none ∧
    depositPrefix context storage (.direct 8) 19 =
      some ⟨8, ⟨⟨0, 0, 0⟩, storage.cash, storage.leaves 0⟩⟩ := ⟨rfl, rfl⟩

private def retired : Storage :=
  { storage with
    owners := fun owner => if owner = 1 then ⟨5, 4, 3⟩ else storage.owners owner
    cash := ⟨4, 81⟩
    leaves := fun id => if id = 5 then { leaf with retired := true } else storage.leaves id }

private def retiredPrefix : Prefix :=
  ⟨1, ⟨⟨0, 85, 9⟩, ⟨85, 0⟩, { leaf with retired := true, claimed := true, fees := 0 }⟩⟩

theorem retired_to_zero :
    depositPrefix context retired (.direct 1) 19 = some retiredPrefix ∧
    rescueRead prices retiredPrefix 19 = none ∧
    freeDeposit retiredPrefix 19 = some (⟨0, 104, 9⟩, ⟨104, 0⟩) ∧
    depositPrefix context { retired with cash := ⟨4, 80⟩ } (.direct 1) 19 = none :=
  ⟨rfl, rfl, rfl, rfl⟩

theorem parent_epoch :
    let stored := leaf.healthEpoch
    let parent := 6
    stored < parent ∧ pathEpoch stored [parent, 2] = 6 ∧
      pathEpoch (max stored parent) [0, 2] = pathEpoch stored [parent, 2] :=
  ⟨by decide, rfl, push_preserves_epoch _ _ _⟩

theorem retired_already_claimed :
    let paid := { leaf with retired := true, claimed := true }
    let before := { retired with
      cash := ⟨4, 0⟩
      leaves := fun id => if id = 5 then paid else retired.leaves id }
    settle before 1 = some ⟨⟨0, 4, 9⟩, ⟨4, 0⟩, { paid with fees := 0 }⟩ := rfl

private def tokens (token : Nat) : TokenState :=
  ⟨fun owner => if token = 5 ∧ owner = 1 then 19 else if token = 5 ∧ owner = 2 then 81 else 0,
    fun owner spender => if token = 5 ∧ owner = 1 ∧ spender = 2 then 19 else 0,
    if token = 5 then 100 else 0⟩

private def observed : Observation where
  cloneUniverse ledger := if ledger = 2 then some 0 else none
  cloneToken ledger := if ledger = 2 then some 5 else none
  snapshot ledger key := if ledger = 2 ∧ key = 0 then some (market, positions storage) else none
  tokenState token := if token = 5 then some (tokens 5) else none
  childCreatedByZoltar _ _ := False
  genesisStandInDeployed token := token = 5
  genesisRegistryToken := some 5

private def binding : Binding observed market (positions storage) tokens :=
  ⟨2, 0, 5, .genesisStandIn 5, rfl, rfl, rfl, rfl, rfl, rfl, ⟨rfl, rfl⟩⟩

private def moved : TokenState :=
  (binding.origin.move tokens 2 1 19).getD (tokens 5)

theorem fresh_rescue :
    ∃ after, ordinaryRescue market (positions storage) tokens binding 1 19 = some (after, moved) ∧
      (after 1).id = 5 ∧ (after 1).owner = 1 ∧ (after 1).commitment = 100 ∧
      (after 1).rep = 100 ∧ (after 1).maxPrice = prices.conservativeSlot ∧
      (after 1).mutationEpoch = 7 ∧ liquidationStarted market (after 1) = 0 ∧
      liquidationElapsed market (after 1) = 0 ∧
      moved.balanceOf 1 = 0 ∧ moved.balanceOf 2 = 100 ∧ moved.totalSupply = 100 := by
  obtain ⟨p, entry, owner, read⟩ := sponsored_owner
  have pay : binding.origin.move tokens binding.ledger p.owner 19 = some moved := by rw [owner]; rfl
  have run := canonical_execution binding rfl entry read (show prices.coherent from ⟨rfl, rfl⟩)
    (by decide : market.uncertainty < oraclePrecision) pay
  rw [owner] at run
  exact ⟨_, run, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩

section Child

open Inv39 (balance setBalance move)
open Inv39.Current (wordLimit)
open Inv39.FactoryHistory (Factory Child History firstSplit)

private def factory : Factory := ⟨10, 4, 5, by decide, by decide, by decide⟩
private def minted : Child := ⟨factory.installation 100, ⟨100, 100, setBalance 1 100 []⟩⟩
private def funded : Child :=
  { minted with token := ⟨100, 100, move 1 2 81 minted.token.balances⟩ }

private def child : SupplyHistory.ChildCheckpoint (fun t => (tokens t).balanceOf)
    (fun t => (tokens t).totalSupply) where
  factory := factory
  entries := [.install .splitIteration (factory.installation 100), .invoke 5 10 .mint 100,
    .invoke 5 1 .transfer 81]
  child := funded
  history := by
    have start : History factory none
        [.install .splitIteration (factory.installation 100), .invoke 5 10 .mint 100] (some minted) :=
      firstSplit (by decide : 100 < wordLimit) (.mint (a := 1) (by decide) (by decide))
    exact start.append (.cons (.invoke (.transfer .transfer (.inl rfl)) (by simp)
      (.transfer (from_ := 1) (to := 2) (.inl rfl) (by decide) (by decide) (by decide))) .nil)
  balanceRead := by
    intro owner
    by_cases first : owner = 1
    · subst owner
      rfl
    by_cases second : owner = 2
    · subst owner
      rfl
    change (tokens 5).balanceOf owner = balance owner [(2, 81), (1, 19)]
    simp [tokens, balance, first, second, Ne.symm first, Ne.symm second]
  supplyRead := rfl

private def childObservation : Observation :=
  { observed with
    cloneUniverse := fun ledger => if ledger = 2 then some 4 else none
    snapshot := fun ledger key => if ledger = 2 ∧ key = 4 then some (market, positions storage) else none
    childCreatedByZoltar := fun key token => key = 4 ∧ token = 5 }

private def childBinding : Binding childObservation market (positions storage) tokens :=
  ⟨2, 4, 5, .child 4 5, rfl, rfl, rfl, rfl, rfl, rfl, ⟨rfl, rfl⟩⟩

theorem child_fresh_rescue :
    ∃ after, ordinaryRescue market (positions storage) tokens childBinding 1 19 = some (after, moved) ∧
      (after 1).id = 5 ∧ (after 1).rep = 100 ∧ liquidationElapsed market (after 1) = 0 ∧
      moved.balanceOf 2 = 100 ∧ moved.allowance 1 2 = 0 := by
  obtain ⟨p, entry, owner, read⟩ := direct_owner
  have pay : childBinding.origin.move tokens 2 p.owner 19 = some moved := by rw [owner]; rfl
  have run := canonical_execution childBinding rfl entry read (show prices.coherent from ⟨rfl, rfl⟩)
    (by decide : market.uncertainty < oraclePrecision) pay
  rw [owner] at run
  obtain ⟨_, _, _, _, id, _, principal, _, _, elapsed, _, credit, _, allowance, _⟩ :=
    SupplyHistory.ordinaryRescue_success child (by decide) rfl (by decide) (by decide) rfl rfl rfl run
  exact ⟨_, run, id, principal, elapsed, credit, allowance⟩

end Child
end Inv64.DepositRead.Examples
