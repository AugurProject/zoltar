import WithdrawalApplication

namespace Inv58.GenesisSupply.Examples

open OpeningReads Withdrawal GenesisWithdrawal

private def boundary : Boundary := ⟨1, 123, 2, 0⟩
private def feed : FeedRead := ⟨7, 1, 6, 12, 0, 5⟩

private def initial : MintState := ⟨[(2, 10), (1, 90)], 100, 100⟩

private def deployment : Deployment boundary where
  token := 5
  tokenNonzero := by decide
  zoltar := 10
  initialHolders := [1, 2]
  initialBalances := [90, 10]
  initial := initial
  created := rfl
  frames := [
    ([.transfer 1 2 5, .transfer 1 1 7, .approve 1 4 12,
      .transferFrom 4 1 2 5, .transferFrom 4 1 1 2, .transferFrom 4 1 2 6,
      .read (.allowance 1 4)], true),
    ([.transferFrom 4 1 2 3], false)
  ]

private def genesisBalance (a : Nat) : Word :=
  ⟨deployment.state.balanceOf a, by
    have single := (history_census deployment.created deployment.frames [a] (by simp)).1
    change deployment.state.balanceOf a + 0 ≤ deployment.state.totalSupply at single
    have supply : deployment.state.totalSupply = 100 := rfl
    exact Nat.lt_of_le_of_lt (by omega : deployment.state.balanceOf a ≤ 100) (by decide)⟩

private def reads (mutate : Bool) : Reads boundary where
  code account := match account with
    | 1 => some .oracle
    | 2 => some .escrow
    | 6 => some .weth9
    | 8 => some .feed
    | _ => none
  runtime account := match account with
    | 1 => some "01"
    | 2 => some "02"
    | 5 => some (compiledGenesis 100)
    | 6 => some Inv59Installation.compiledWeth
    | 8 => some feed.runtime
    | 12 => some "03"
    | _ => none
  childToken z u := if z = 10 ∧ u = 0 then some 5 else none
  poolCollateral pool := if pool = 7 then 6 else 0
  factoryZoltar account := if account = 9 then 10 else 0
  factoryOracle account := if account = 9 then 1 else 0
  poolFeed account pool u := if account = 9 ∧ pool = 7 ∧ u = 0 then some 8 else none
  escrow account := if account = 2 then ⟨3, 1, 8, 6, 5⟩ else ⟨0, 0, 0, 0, 0⟩
  feed account := if account = 8 then feed else ⟨0, 0, 0, 0, 0, 0⟩
  tokenHolder account owner token :=
    if account = 1 ∧ owner = 2 then
      if token = 5 then 11 else if token = 6 then 6 else 0
    else 0
  tokenBalance token owner :=
    if token = 5 then
      if mutate && owner == 1 then 81 else genesisBalance owner
    else if token = 6 then
      if owner = 1 then 100 else if owner = 2 then 4 else if owner = 3 then 13 else 0
    else 0
  tokenSupply token := if token = 5 then 100 else if token = 6 then 117 else 0

private theorem observation : Observation (reads false) deployment where
  registry := rfl
  runtime := rfl
  total := rfl
  balance := fun _ => rfl

private def opening : WithdrawalOpening (reads false) 2 9 5 where
  oracleImage := "01"
  feedImplementationImage := "03"
  escrowImage := "02"
  oracleRuntime := ⟨by decide, rfl⟩
  feedRuntime := rfl
  feedImplementationRuntime := ⟨by decide, rfl⟩
  escrowRuntime := ⟨by decide, rfl⟩
  wethRuntime := rfl
  universeBinding := rfl
  configured := rfl
  factoryConfigured := rfl
  feedRegistered := rfl
  oracleBinding := rfl
  repBinding := rfl
  originBinding := rfl
  collateralBinding := rfl
  oracleNonzero := by change (1 : Nat) ≠ 0; decide
  collateralNonzero := by change (6 : Nat) ≠ 0; decide
  repNonzero := by change (5 : Nat) ≠ 0; decide
  escrowNonzero := by decide
  separate := by change (1 : Nat) ≠ 2; decide
  distinct := by change (5 : Nat) ≠ 6; decide
  freshForSponsor := by change (3 : Nat) ≠ 2; decide

theorem positive_public_withdrawal :
    let read := reads false
    let p := installed (d := deployment) observation (factory := 9) rfl opening
    match p.single (read.accounts 2) 3 5 3 with
    | .error _ => False
    | .ok out =>
      Accounting (read.escrowAt 2) 1 (read.accounts 2) out 5 3 ∧
        out.holder 2 5 = 1 ∧ out.balances 5 3 = 30 ∧ out.balances 5 1 = 70 := by
  let p := installed (d := deployment) observation (factory := 9) rfl opening
  let out := match p.single ((reads false).accounts 2) 3 5 3 with
    | .ok out | .error out => out
  have success : p.single ((reads false).accounts 2) 3 5 3 = .ok out := rfl
  have delivered := public_genesis_withdrawal (d := deployment) observation rfl opening success
  exact ⟨delivered.2.2.1, rfl, rfl, rfl⟩

-- The same address, registry, runtime, and supply admit a wrong balance
-- observation. The opening cannot be linked to this committed history.
theorem wrong_balance_rejected :
    (reads true).childToken deployment.zoltar 0 = some deployment.token ∧
    (reads true).runtime deployment.token = some (compiledGenesis deployment.theoretical.val) ∧
    (reads true).supply deployment.token = deployment.state.totalSupply ∧
    ¬ Observation (reads true) deployment := by
  refine ⟨rfl, rfl, rfl, fun obs => ?_⟩
  have wrong := obs.balance 1
  change 81 = 80 at wrong
  omega

end Inv58.GenesisSupply.Examples
