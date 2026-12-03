import ConfiguredRescue

namespace Inv64.ConfiguredRescue

open CanonicalRescue

private def market : Market :=
  ⟨10, 11, 900000000000000000, 1000000, 10000, 818181818181818181, 7, 4, fun _ _ => 2⟩

private def positions (a : Nat) : Position :=
  if a = 1 then ⟨5, a, 81, 100, maxHealthy 81 100 10000, 3, 1⟩ else
    ⟨0, a, 0, 0, 0, 0, 0⟩

private def token : TokenState :=
  ⟨fun a => if a = 1 then 30 else if a = 2 then 81 else if a = 3 then 50 else 0,
   fun a b => if a = 1 ∧ b = 2 then maxWord else 0, 161⟩

private def obs (p : Profile) : Deployment where
  runtimeDigest addr := if addr = p.token then tokenDigest else if addr = p.universe then universeDigest
                         else if addr = loggerAddress then loggerDigest else 0
  tokenUniverse addr := if addr = p.token then p.universe else 0
  tokenLogger addr := if addr = p.token then loggerAddress else 0
  universeToken addr := if addr = p.universe then p.token else 0
  registeredAt addr u := addr == loggerAddress && u == p.universe
  cloneUniverse id := if id = 2 then some 0 else none
  cloneToken id := if id = 2 then some p.token else none
  snapshot id u := if id = 2 ∧ u = 0 then some (market, positions) else none
  tokenState addr := if addr = p.token then some token else none
  childCreatedByZoltar := fun _ _ => False
  genesisStandInDeployed := fun _ => False
  genesisRegistryToken := some p.token

private def binding (p : Profile) : Binding (obs p) p market positions token :=
  { ledger := 2, cloneUniverse := rfl, cloneToken := rfl, registry := rfl,
    runtime := by simp [obs], universeRuntime := by cases p <;> decide,
    loggerRuntime := by cases p <;> decide, universeLink := by simp [obs],
    loggerLink := by simp [obs], registration := by simp [obs], universeRead := by simp [obs],
    ledgerSnapshot := rfl, tokenSnapshot := by simp [obs] }

private def check (profile : Profile) (caller : Caller) : Bool :=
  match deposit (binding profile) caller 19 true with
  | none => false
  | some (after, paid) =>
    (after 1).id == 5 && (after 1).rep == 100 &&
    liquidationStarted market (after 1) == 0 && liquidationElapsed market (after 1) == 0 &&
    paid.balanceOf 1 == 11 && paid.balanceOf 2 == 100 && paid.balanceOf 3 == 50 &&
    paid.allowance 1 2 == maxWord - 19

theorem configured_examples : check .yes (.direct 1) = true ∧ check .no (.sponsored 1) = true := by decide

theorem failed_deposits :
    (deposit (binding .yes) (.direct 1) 18 true).isNone = true ∧
    (deposit (binding .no) (.sponsored 1) 19 false).isNone = true := by decide

end Inv64.ConfiguredRescue

#print axioms Inv64.ConfiguredRescue.successful
#print axioms Inv64.ConfiguredRescue.stale_or_short
#print axioms Inv64.ConfiguredRescue.rejected
#print axioms Inv64.ConfiguredRescue.configured_examples
#print axioms Inv64.ConfiguredRescue.failed_deposits
