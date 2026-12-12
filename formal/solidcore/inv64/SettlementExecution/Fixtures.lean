import SettlementExecution

set_option autoImplicit false

namespace Inv64.SettlementExecution.Fixtures

open DepositRead
open CombinedDeposit (Route ReportAttempt)
open Inv59Installation (Endpoints)
open Inv59ClaimSettlement (Opening)

private def endpoints : Endpoints :=
  ⟨6, 7, 6, 18, 6, ⟨6, 2⟩, ⟨2, 3⟩, 20, 20, 20⟩

private def unit : Nat := 10 ^ 18
private def principal : Nat := 81 * unit
private def commitment : Nat := 100 * unit
private def multiplier : Nat := 11000
private def price : Nat := 900000000000000000
private def uncertainty : Nat := 1000000
private def liq := liquidation price uncertainty
private def conservative := repair price uncertainty

private def opening (caller : Inv59Installation.Address) : Opening where
  frame := ⟨⟨1, 44, 0, 0⟩, 6, caller, 0,
    (fun
      | .ownerPosition 6 8 => 1
      | .ownerPosition 6 16 => 2
      | _ => 0),
    ⟨fun index id => if index = 7 then
      if id = 1 then 1 else if id = 2 then 2 else 0 else 0, fun _ _ => 0⟩,
    fun _ _ => 0⟩
  free := fun _ _ => 0
  cash := fun _ => ⟨0, 0⟩
  adapter := fun _ => 15
  leaves := fun index id =>
    if index = 7 ∧ id = 1 then
      ⟨1, 8, principal, commitment, maxHealthy principal commitment multiplier,
        false, false, 0, 0, 1⟩
    else if index = 7 ∧ id = 2 then
      ⟨2, 16, 300 * unit, 2 * commitment, maxHealthy (300 * unit) (2 * commitment) multiplier,
        false, false, 0, 4, 1⟩
    else ⟨0, 0, 0, 0, 0, false, false, 0, 0, 0⟩
  roots := fun index root => if index = 7 ∧ root = 3 then
    some (.branch (.leaf 1 commitment 0) (.leaf 2 (2 * commitment) 0) 30) else none
  rootOf := fun _ _ => 3
  detached := fun _ _ => none

-- Both leaves were eligible for the earlier root credit. The latest accepted
-- price sends new assigned fees to the higher-price right child only.
private def cut (caller : Inv59Installation.Address) (now expiry : Nat) : Cut where
  opening := opening caller
  endpoints := endpoints
  installedIndex := fun ledger => if ledger = 6 then 7 else 0
  context := ⟨6, 12, 0, true, false, false, 0, 9, 15⟩
  prices := ⟨⟨now, expiry, price, uncertainty, multiplier, liq, 4, 100,
    fun id epoch => if id = 1 ∧ epoch = 4 then 1000 else 0⟩, liq, conservative⟩
  rep := ⟨fun a => if a = 8 then 100 * unit else if a = 6 then 381 * unit else 0,
    fun owner spender => if owner = 8 ∧ spender = 6 then 100 * unit else 0, 481 * unit⟩
  calls := ⟨0, ⟨0, []⟩, 15, ⟨5, [⟨3, [true], 10⟩]⟩, 1, 2, ⟨1, [⟨3, [true], 2⟩]⟩⟩
  path := [false]
  branchEpoch := fun index root path => if index = 7 ∧ root = 3 ∧ path = [] then 3 else 0

private def staleCut := cut 8 1780 1780
private def freshCut := cut 6 1003 1780
private def successCut := cut 8 1003 1780
private def direct : Route := .direct 8
private def sponsor : ReportAttempt :=
  ⟨12, 6, 8, true, false, .accepted, 1, 2, 1003, 1003, price, price, price,
    500000, 701000, 400000, 601000⟩
private def sponsored : Route := .sponsored sponsor

private def amount : Nat := requiredPrincipal commitment conservative multiplier - principal

private def receipt (c : Cut) (r : Route) (n : Nat) : Receipt :=
  (execute c r n).getD ⟨openingAccounting c, .leaf 0 0 0, 0,
    ⟨0, ⟨⟨0, 0, 0⟩, ⟨0, 0⟩, ⟨0, 0, 0, 0, 0, false, false, 0, 0, 0⟩⟩⟩⟩

theorem selected_fee_and_epoch :
    let p := receipt freshCut sponsored (amount - 1)
    execute freshCut sponsored (amount - 1) = some p ∧
    p.tree = .branch (.leaf 1 commitment 10) (.leaf 2 (2 * commitment) 32) 0 ∧
    p.accounting.roots 3 = some (.branch (.leaf 1 commitment 0) (.leaf 2 (2 * commitment) 12) 30) ∧
    (p.accounting.words (.localBurn 6)).val = 6 ∧
    p.deposit.owner = 8 ∧ p.deposit.settled.account.id = 1 ∧
    p.deposit.settled.account.fees = 10 ∧ p.deposit.settled.leaf.fees = 0 ∧
    p.deposit.settled.leaf.healthEpoch = 3 := ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩

theorem stale_at_expiry :
    ∃ out, reject staleCut direct amount = some (receipt staleCut direct amount, out) ∧
      out.outer.reason = .stale ∧
      liquidationStarted out.outer.committed.prices.market out.read = 1000 ∧
      liquidationElapsed out.outer.committed.prices.market out.read = 780 ∧
      (out.outer.committed.storage.owners 8).fees = 0 := by
  have auth : direct.authorized staleCut.context staleCut.prices.market := by
    change 8 ≠ 6
    decide
  obtain ⟨out, ran, frame⟩ := stale (amount := amount) (p := receipt staleCut direct amount) rfl
    auth (by decide) (by decide)
  exact ⟨out, ran, frame.outerReason, frame.started.trans (by decide),
    frame.elapsed.trans (by decide), by rw [frame.restored]; rfl⟩

theorem sponsored_one_unit_short :
    ∃ out, reject freshCut sponsored (amount - 1) = some (receipt freshCut sponsored (amount - 1), out) ∧
      out.outer.reason = .short ∧ out.inner.committed.context.reportOwner = 8 ∧
      out.outer.committed.context.reportOwner = 0 ∧
      (out.tentative.storage.owners 8).fees = 10 ∧
      (out.outer.committed.storage.owners 8).fees = 0 ∧
      liquidationStarted out.outer.committed.prices.market out.read = 1000 ∧
      liquidationElapsed out.outer.committed.prices.market out.read = 3 := by
  have auth : sponsored.authorized freshCut.context freshCut.prices.market := by
    change sponsor.authorized _ _
    simp [ReportAttempt.authorized, CombinedDeposit.ReportAuthority.permits, sponsor, freshCut, cut] <;> decide
  obtain ⟨out, ran, frame⟩ := undersized (amount := amount - 1) (p := receipt freshCut sponsored (amount - 1))
    rfl auth (by decide) (by decide) (by unfold replacementFits; decide) (by decide)
  have credit := frame.credited
  rw [frame.sameId] at credit
  refine ⟨out, ran, frame.outerReason, ?_, ?_, credit.trans rfl,
    ?_, frame.started.trans (by decide), frame.elapsed.trans (by decide)⟩
  · rw [frame.innerRestored]
    rfl
  · rw [frame.restored]
    rfl
  · rw [frame.restored]
    rfl

private def successTokens : Nat → CanonicalRescue.TokenState := fun _ => successCut.rep

private def successObservation : CanonicalRescue.Observation where
  cloneUniverse ledger := if ledger = 6 then some 0 else none
  cloneToken ledger := if ledger = 6 then some 5 else none
  snapshot ledger universeId := if ledger = 6 ∧ universeId = 0 then
    some (successCut.prices.market, positions (snapshot successCut direct).storage) else none
  tokenState token := if token = 5 then some successCut.rep else none
  childCreatedByZoltar := fun _ _ => False
  genesisStandInDeployed token := token = 5
  genesisRegistryToken := some 5

private def successBinding : CanonicalRescue.Binding successObservation successCut.prices.market
    (positions (snapshot successCut direct).storage) successTokens :=
  ⟨6, 0, 5, .genesisStandIn 5, rfl, rfl, rfl, rfl, rfl, rfl, ⟨rfl, rfl⟩⟩

theorem full_rescue :
    let transfer := successBinding.origin.move successTokens 6 8 amount
    let before := positions (snapshot successCut direct).storage 8
    let after := replacement successCut.prices.market before amount liq
    ∃ committed, commitRescue successCut direct amount transfer = some committed ∧
      (committed.storage.owners 8).id = 1 ∧
      (committed.storage.owners 8).fees = 10 ∧
      (committed.storage.leaves 1).fees = 0 ∧
      (committed.storage.leaves 2).fees = 32 ∧
      positions committed.storage 8 = after ∧
      liquidationStarted committed.prices.market (positions committed.storage 8) = 0 ∧
      liquidationElapsed committed.prices.market (positions committed.storage 8) = 0 := by
  let moved := (successBinding.origin.move successTokens 6 8 amount).getD successCut.rep
  have ran : execute successCut direct amount = some (receipt successCut direct amount) := rfl
  have distressed : (positions (snapshot successCut direct).storage 8).maxPrice <
      successCut.prices.liquidationSlot := by decide
  obtain ⟨_, _, committed, started, elapsed⟩ := successful_deposit
    (r := direct) (moved := moved) successBinding rfl rfl ran distressed
    (by decide) (by unfold replacementFits; decide) (by decide) ⟨rfl, rfl⟩ (by decide) rfl rfl
  obtain ⟨id, credit, cleared, replaced, sibling⟩ := rescue_writes ran distressed
  exact ⟨_, committed, id, credit, cleared, sibling 2 32 (by decide) rfl, replaced, started, elapsed⟩

#print axioms selected_fee_and_epoch
#print axioms stale_at_expiry
#print axioms sponsored_one_unit_short
#print axioms full_rescue
end Inv64.SettlementExecution.Fixtures
