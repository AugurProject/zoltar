import CanonicalRescue

namespace Inv64.CanonicalRescue.Examples

private def market : Market :=
  ⟨10, 11, 900000000000000000, 1000000, 10000, 818181818181818181, 7, 4, fun _ _ => 2⟩

private def positions (a : Nat) : Position :=
  ⟨a + 4, a, 81, 100, maxHealthy 81 100 10000, 3, 1⟩

private def token (approved : Nat) : TokenState where
  balanceOf a := if a = 1 then 30 else if a = 2 then 81 else if a = 3 then 50 else 0
  allowance a b := if a = 1 ∧ b = 2 then approved else if a = 3 ∧ b = 2 then 8 else 0
  totalSupply := 161

private def tokens (approved a : Nat) := if a = 5 then token approved else token 0

private def observed (u approved : Nat) : Observation where
  cloneUniverse ledger := if ledger = 2 then some u else none
  cloneToken ledger := if ledger = 2 then some 5 else none
  snapshot ledger universeId := if ledger = 2 ∧ universeId = u then some (market, positions) else none
  tokenState addr := if addr = 5 then some (token approved) else none
  childCreatedByZoltar universeId addr := universeId = 4 ∧ addr = 5
  genesisStandInDeployed addr := u = 0 ∧ addr = 5
  genesisRegistryToken := if u = 0 then some 5 else none

private def run {obs} (approved : Nat) (binding : Binding obs market positions (tokens approved)) (expected : Nat) : Bool :=
  match ordinaryRescue market positions (tokens approved) binding 1 19 with
  | none => false
  | some (after, moved) =>
    let p := after 1
    p.id == 5 && p.owner == 1 && p.rep == 100 && p.commitment == 100 &&
    p.maxPrice == repair market.price market.uncertainty &&
    liquidationStarted market p == 0 && liquidationElapsed market p == 0 &&
    moved.balanceOf 1 == 11 && moved.balanceOf 2 == 100 && moved.balanceOf 3 == 50 &&
    (after 3).rep == 81 && moved.totalSupply == 161 &&
    moved.allowance 1 2 == expected && moved.allowance 3 2 == 8

theorem child_finite : run (obs := observed 4 22) 22 ⟨2, 4, 5, .child 4 5, rfl, rfl, rfl, rfl, rfl, rfl, ⟨rfl, rfl⟩⟩ 3 = true := by decide

theorem genesis_infinite :
    run (obs := observed 0 maxWord) maxWord ⟨2, 0, 5, .genesisStandIn 5, rfl, rfl, rfl, rfl, rfl, rfl, ⟨⟨rfl, rfl⟩, rfl⟩⟩ maxWord = true := by decide

-- Matching addresses and a genesis registry entry alone cannot establish provenance.
example (b : Binding { observed 0 maxWord with genesisStandInDeployed := fun _ => False } market positions (tokens maxWord))
    (tag : b.origin = .genesisStandIn 5) : False := by
  have installed := b.provenance
  rw [tag] at installed
  exact installed.1

-- The same token address at a different allowance checkpoint cannot supply the transfer input.
example (b : Binding (observed 4 22) market positions (tokens 7)) (selected : b.token = 5) : False := by
  have same := b.selectedPrestate
  rw [selected] at same
  have allowance := congrArg (fun s : TokenState => s.allowance 1 2) (Option.some.inj same)
  exact (by decide : (22 : Nat) ≠ 7) allowance

end Inv64.CanonicalRescue.Examples

#print axioms Inv64.CanonicalRescue.Examples.child_finite
#print axioms Inv64.CanonicalRescue.Examples.genesis_infinite
