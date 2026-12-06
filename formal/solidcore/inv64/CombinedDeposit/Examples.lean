import CombinedDeposit

set_option autoImplicit false

namespace Inv64.CombinedDeposit.Examples

open DepositRead
open CanonicalRescue (TokenState Observation Binding)

private def context : Context := ⟨2, 8, 0, true, false, false, 0, 7, 9⟩
private def leaf : Leaf := ⟨12, 1, 81, 100, maxHealthy 81 100 11000, false, false, 6, 3, 1⟩
private def storage : Storage where
  owners owner := if owner = 1 then ⟨5, 0, 3⟩ else ⟨0, 0, 0⟩
  leaves id := if id = 5 then leaf else ⟨0, 0, 0, 0, 0, false, false, 0, 0, 0⟩
  cash := ⟨0, 0⟩

private def settledAt : Nat := 1000
private def window : Nat := 480 + 300
private def callTime : Nat := settledAt + 2

private def market : Market :=
  ⟨callTime, settledAt + window, 900000000000000000, 1000000, 11000, 818181818181818181, 7, 4, fun _ _ => 2⟩
private def prices : Prices :=
  ⟨market, 818181818181818181, 1000000000000000000⟩

private def tokens (token : Nat) : TokenState :=
  ⟨fun owner => if token = 5 ∧ owner = 1 then 53 else if token = 5 ∧ owner = 2 then 81 else 0,
    fun owner spender => if token = 5 ∧ owner = 1 ∧ spender = 2 then 53 else 0,
    if token = 5 then 134 else 0⟩

section Child

open Inv39 (balance setBalance move)
open Inv39.Current (wordLimit)
open Inv39.FactoryHistory (Factory Child History firstSplit)

private def factory : Factory := ⟨10, 4, 5, by decide, by decide, by decide⟩
private def minted : Child := ⟨factory.installation 134, ⟨134, 134, setBalance 1 134 []⟩⟩
private def funded : Child :=
  { minted with token := ⟨134, 134, move 1 2 81 minted.token.balances⟩ }

private def child : SupplyHistory.ChildCheckpoint (fun t => (tokens t).balanceOf)
    (fun t => (tokens t).totalSupply) where
  factory := factory
  entries := [.install .splitIteration (factory.installation 134), .invoke 5 10 .mint 134,
    .invoke 5 1 .transfer 81]
  child := funded
  history := by
    have start : History factory none
        [.install .splitIteration (factory.installation 134), .invoke 5 10 .mint 134] (some minted) :=
      firstSplit (by decide : 134 < wordLimit) (.mint (a := 1) (by decide) (by decide))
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
    change (tokens 5).balanceOf owner = balance owner [(2, 81), (1, 53)]
    simp [tokens, balance, first, second, Ne.symm first, Ne.symm second]
  supplyRead := rfl

private def observed : Observation where
  cloneUniverse ledger := if ledger = 2 then some 4 else none
  cloneToken ledger := if ledger = 2 then some 5 else none
  snapshot ledger key := if ledger = 2 ∧ key = 4 then some (market, positions storage) else none
  tokenState token := if token = 5 then some (tokens 5) else none
  childCreatedByZoltar key token := key = 4 ∧ token = 5
  genesisStandInDeployed _ := False
  genesisRegistryToken := none

private def binding : Binding observed market (positions storage) tokens :=
  ⟨2, 4, 5, .child 4 5, rfl, rfl, rfl, rfl, rfl, rfl, ⟨rfl, rfl⟩⟩

private def targets : Targets := ⟨fun _ => 0, fun _ => 4, fun who => if who = 1 then 1100000000000000000 else 2000000000000000000, 4⟩

theorem keyed_prices :
    targets.ownerPrice prices 1 = 1100000000000000000 ∧
    targets.ownerPrice prices context.ledger = 2000000000000000000 ∧
    targets.ownerPrice prices context.feed = 2000000000000000000 ∧
    ({ targets with acceptedEpoch := 5 } : Targets).ownerPrice prices 1 = prices.conservativeSlot :=
  ⟨rfl, rfl, rfl, rfl⟩

private def moved : TokenState :=
  (binding.origin.move tokens 2 1 53).getD (tokens 5)

private theorem target_at_exact_owner_backing :
    targetGuard prices targets 1 (healed market (positions storage 1) 53) 11000 := by
  refine ⟨by decide, by decide, fun _ _ => ⟨by decide, ?_⟩⟩
  exact ⟨by decide, by decide, by decide, by decide, Nat.le_refl 134⟩

def Checks (c : Context) (r : Route) (reportOwner : Nat) : Prop :=
  ∃ out, Completes (prices := prices) binding c r targets 53 11000 out ∧
    (out.positions 1).id = 5 ∧ (out.positions 1).owner = 1 ∧
    (out.positions 1).commitment = 100 ∧ (out.positions 1).rep = 134 ∧
    out.token.balanceOf 1 = 0 ∧ out.token.balanceOf 2 = 134 ∧
    out.token.allowance 1 2 = 0 ∧ out.token.totalSupply = 134 ∧
    out.targets.saved 1 = 11000 ∧ out.targets.saved 9 = 0 ∧
    liquidationStarted market (out.positions 1) = 0 ∧
    liquidationElapsed market (out.positions 1) = 0 ∧ out.reportOwner = reportOwner

private theorem check (c : Context) (r : Route) (reportOwner : Nat)
    (auth : r.authorized c market) (owner : r.owner = 1)
    (slot : r.finalReportOwner c = reportOwner)
    (ledger : c.ledger = 2) (ready : c.initialized = true) (idle : c.entered = false)
    (openUniverse : c.importing = false ∧ c.forkTime = 0)
    (allowed : r.owner ≠ c.forkAuthority ∧ r.owner ≠ c.adapter ∧ 0 < 53) :
    Checks c r reportOwner := by
  have distinct : r.owner ≠ binding.ledger := by rw [owner]; decide
  obtain ⟨pair, supply⟩ := child_budget (prices := prices) binding r.owner child rfl distinct
  have live : LiveInputs storage prices r.owner 53 := by
    rw [owner]
    exact ⟨by decide, by decide, rfl, by decide, by decide, by decide, by decide, by decide, by decide⟩
  have pay : binding.origin.move tokens c.ledger r.owner 53 = some moved := by rw [ledger, owner]; rfl
  have targetOK : targetGuard prices targets r.owner (healed market (positions storage r.owner) 53) 11000 := by
    rw [owner]
    exact target_at_exact_owner_backing
  obtain ⟨out, run, accounting, report⟩ := succeeds binding c r targets 53 11000 ledger.symm
    auth ready idle openUniverse allowed live ⟨rfl, rfl⟩ (by decide)
    (by rw [owner]; rfl) (by rw [owner]; decide) distinct pair supply pay targetOK
  rw [owner] at accounting
  have debit := accounting.funds
  change out.token.balanceOf 1 + 53 = 53 at debit
  refine ⟨out, run, accounting.id, accounting.keptOwner, accounting.commitment, accounting.principal,
    by omega, accounting.custody, ?_, accounting.supply, accounting.saved,
    accounting.otherTargets 9 (by decide), accounting.started, accounting.elapsed, report.trans slot⟩
  have allowance := accounting.allowance
  rw [ite_eq_left (by decide)] at allowance
  exact allowance

theorem direct_raises_target :
    Checks { context with reportOwner := 3 } (.direct 1) 3 :=
  check _ _ _ (show 1 ≠ 2 from by decide) rfl rfl rfl rfl rfl ⟨rfl, rfl⟩ (by decide)

private def report : ReportAttempt :=
  ⟨8, 2, 1, true, false, .canonical .oldReport settledAt window, 5, 5, callTime, callTime, market.price, market.price, market.price,
    250000, 350001, 150000, 252382⟩

theorem expired_canonical_price :
    ¬ report.authority.permits market.validUntil report.lastPrice := by
  change ¬ (_ ≠ 0 ∧ settledAt ≠ 0 ∧ settledAt + window < settledAt + window)
  decide

theorem original_budget_rejected :
    ¬ ({ report with batchGas := 200000, gasBeforeBatch := 300001 } : ReportAttempt).authorized
      context market := by
  intro auth
  obtain ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, _, budget, _⟩ := auth
  exact (by decide : ¬ (150000 + 100000 ≤ 200000)) budget

theorem sponsored_raises_target : Checks context (.sponsored report) 0 :=
  check _ _ _ (by
    exact ⟨rfl, rfl, by decide, rfl, rfl, rfl, ⟨by decide, by decide, by decide⟩,
      by decide, rfl, rfl, by decide, by decide, by decide, by decide, by decide, by decide⟩) rfl rfl rfl rfl rfl ⟨rfl, rfl⟩ (by decide)

end Child
end Inv64.CombinedDeposit.Examples
