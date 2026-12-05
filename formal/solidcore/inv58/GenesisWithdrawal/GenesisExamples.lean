import GenesisWithdrawal

namespace Inv58.GenesisWithdrawal.Examples

open OpeningReads Withdrawal

private def boundary : Boundary := ⟨1, 123, 2, 0⟩
private def feed : FeedRead := ⟨7, 1, 6, 12, 0, 5⟩

private def reads (claim : Word) : Reads boundary where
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
      if token = 5 then claim else if token = 6 then 6 else 0
    else 0
  tokenBalance token owner :=
    if token = 5 then
      if owner = 1 then 80 else if owner = 2 then 20 else 0
    else if token = 6 then
      if owner = 1 then 100 else if owner = 2 then 4 else if owner = 3 then 13 else 0
    else 0
  tokenSupply token := if token = 5 then 100 else if token = 6 then 117 else 0

theorem weth_backing :
    (reads 11).balance 6 1 + (reads 11).balance 6 2 + (reads 11).balance 6 3 =
      ((reads 11).tokenSupply 6).val := by rfl

private theorem covered (claim : Word) (a b c : Nat) (ab : a ≠ b) (cb : c ≠ b) :
    (reads claim).balance 5 a + (reads claim).balance 5 b +
      (if c = a then 0 else (reads claim).balance 5 c) ≤ (100 : Word).val := by
  by_cases aa : a = 1 <;> by_cases bb : b = 1 <;> by_cases cc : c = 1 <;>
    by_cases aa' : a = 2 <;> by_cases bb' : b = 2 <;> by_cases cc' : c = 2 <;>
    simp_all [Reads.balance, reads] <;> first | decide | split <;> decide

private def installed (claim : Word) : Inv58.GenesisWithdrawal.InstalledAt (reads claim) 2 9 where
  oracleImage := "01"
  feedImplementationImage := "03"
  escrowImage := "02"
  oracleRuntime := ⟨by decide, rfl⟩
  feedRuntime := rfl
  feedImplementationRuntime := ⟨by decide, rfl⟩
  escrowRuntime := ⟨by decide, rfl⟩
  wethRuntime := rfl
  origin := .genesisStandIn 5
  repEvidence := .genesis 100 5 rfl rfl (covered claim)
  universeBinding := rfl
  registered := rfl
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

theorem genesis_and_weth_batch :
    match (installed 11).batch with
    | .error _ => False
    | .ok out =>
      out.holder 2 5 = 1 ∧ out.holder 2 6 = 1 ∧
      out.balances 5 3 = 30 ∧ out.balances 5 1 = 70 ∧
      out.balances 6 3 = 22 ∧ out.balances 6 2 = 0 := by
  exact ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩

theorem genesis_oracle_alias :
    match (installed 11).single ((reads 11).accounts 2) 3 5 1 with
    | .error _ => False
    | .ok out => out.holder 2 5 = 1 ∧ out.balances 5 1 = 100 ∧ out.holder 2 6 = 6 := by
  exact ⟨rfl, rfl, rfl⟩

private def pending : Accounts :=
  match (installed 102).batch with
  | .error pending | .ok pending => pending

private def wethOut : Accounts :=
  match (installed 102).single ((reads 102).accounts 2) 3 6 3 with
  | .error out | .ok out => out

theorem failed_genesis_then_weth_retry :
    (installed 102).batch = .error pending ∧
    pending.balances 6 3 = 22 ∧
    atomic ((reads 102).accounts 2) (installed 102).batch = (reads 102).accounts 2 ∧
    (∀ caller, (installed 102).single (atomic ((reads 102).accounts 2) (installed 102).batch)
      caller 6 3 = .ok wethOut) ∧
    wethOut.holder 2 5 = 102 ∧ wethOut.balances 5 1 = 80 ∧ wethOut.balances 6 3 = 22 := by
  exact ⟨rfl, rfl, batch_restored (installed 102) rfl,
    fun caller => (retry_after_failure (installed 102) rfl rfl caller).1, rfl, rfl, rfl⟩

end Inv58.GenesisWithdrawal.Examples
