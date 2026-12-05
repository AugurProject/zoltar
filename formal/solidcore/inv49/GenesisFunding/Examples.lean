import ExternalRep

set_option autoImplicit false

namespace Inv49.GenesisFunding.Examples

open FundingHistory
open CanonicalFunding (ReporterStorage approve)
open Inv64.CanonicalRescue (TokenState transferFrom maxWord)

private def key : Key := (0, 7)
private def neighbor : Key := (0, 8)
private def foreign : Key := (1, 7)

private def book (escrow : Nat) : ReporterStorage :=
  { pointer := fun k => if k = key then 1 else if k = foreign then 2 else 3
    snapshot := fun id => if id = 1 then ⟨escrow, 42, 0, false⟩ else if id = 2 then ⟨5, 43, 3, false⟩ else ⟨0, 0, 0, false⟩
    lastId := 3
    history := fun u => if u = 1 then [(5, 0)] else []
    claims := fun _ _ => 9 }

private def invocation (escrow inventory : Nat) : Invocation :=
  { route := ⟨fun _ => ⟨key, some 5, 6, true, false⟩, fun _ => some 5, 5, 12⟩
    call := ⟨6, 8, 11⟩
    clocks := ⟨5, false, 5, false⟩
    reporters := book escrow
    genesis := ⟨0, [10].sum, 0⟩
    registryZero := 21
    genesisToken := 21
    zoltar := 13
    time := 5
    clockAt := id
    thresholdDivisor := 5
    burnDivisor := 5
    liveInventory := inventory }

private def initial (allowance : Nat) : TokenState :=
  ⟨fun a => if a = 11 then 50 else if a = 12 then 40 else if a = 14 then 20 else 0,
    fun a b => if a = 11 ∧ b = 12 then allowance else if a = 14 ∧ b = 13 then 10 else 0,
    110⟩

private def moved (s : TokenState) (op sender to amount : Nat) : TokenState :=
  (transferFrom s op sender to amount).getD s

private def trace (allowance shortfall remainder : Nat) : Trace :=
  let before := moved (initial allowance) 13 14 Source.burnAddress 10
  let funded := if shortfall = 0 then before else moved before 12 11 12 shortfall
  let approved := approve funded 12 13 20
  let admitted := moved approved 13 12 Source.burnAddress 20
  let sealApproved := if remainder = 0 then admitted else approve admitted 12 13 remainder
  let final := if remainder = 0 then admitted else moved sealApproved 13 12 Source.burnAddress remainder
  ⟨before, funded, approved, admitted, sealApproved, final, 110, 110, 110⟩

private theorem prehistory (allowance due rem : Nat) :
    PreBurns (deployed 110) 13 (initial allowance) [10] (trace allowance due rem).before :=
  .step (.start _) (sender := 14) (externalSupply := 110) (by decide) (by decide)
    ⟨by change 20 + 0 ≤ 110; decide, by change 110 ≤ maxWord; decide, rfl⟩ rfl (by decide)

private theorem allocation (escrow : Nat) (k : Key) :
    (book escrow).pointer k ≤ (book escrow).lastId := by
  simp only [book]
  split
  · decide
  · split <;> decide

private theorem covered : Committed (deployed 110) (invocation 25 21) (trace 30 0 5) where
  authenticated := ⟨rfl, rfl, rfl, rfl, rfl⟩
  zero := rfl
  installed := rfl
  unforked := rfl
  timePositive := by decide
  liveClock := rfl
  sameTick := rfl
  sealNoAppend := rfl
  thresholdDivisor := by decide
  burnDivisor := by decide
  distinct := by decide
  payerNotBurn := by decide
  reporterNotBurn := by decide
  allocated := allocation 25
  escrowPositive := by decide
  live := Or.inl rfl
  reporterRead := rfl
  reporterBound := by decide
  fund := rfl
  fundedRead := rfl
  approval := ⟨by decide, by decide, rfl⟩
  nativeRead := rfl
  nativePositive := by decide
  admission := ⟨by decide, by decide, rfl⟩
  sealCovered := by decide
  sealStep := ⟨⟨by decide, by decide, rfl⟩, ⟨by decide, by decide, rfl⟩⟩
  sealSupply := by decide

private theorem shortfall (allowance : Nat) (kind : allowance = 30 ∨ allowance = maxWord) :
    Committed (deployed 110) (invocation 12 16) (trace allowance 8 0) := by
  rcases kind with rfl | rfl <;>
    exact {
      authenticated := ⟨rfl, rfl, rfl, rfl, rfl⟩
      zero := rfl
      installed := rfl
      unforked := rfl
      timePositive := by decide
      liveClock := rfl
      sameTick := rfl
      sealNoAppend := rfl
      thresholdDivisor := by decide
      burnDivisor := by decide
      distinct := by decide
      payerNotBurn := by decide
      reporterNotBurn := by decide
      allocated := allocation 12
      escrowPositive := by decide
      live := Or.inl rfl
      reporterRead := rfl
      reporterBound := by decide
      fund := ⟨by decide, by decide, rfl⟩
      fundedRead := rfl
      approval := ⟨by decide, by decide, rfl⟩
      nativeRead := rfl
      nativePositive := by decide
      admission := ⟨by decide, by decide, rfl⟩
      sealCovered := by decide
      sealStep := ⟨rfl, rfl⟩
      sealSupply := by decide }

private def Observed (i : Invocation) (tr : Trace) (initialState : TokenState)
    (pulls : List (Nat × Nat)) (payerAllowance frozen migration custody sinkBalance visible : Nat) : Prop :=
  let final := (i.reporters.final i.key 20 i.burnDivisor i.clocks).project
  PreBurns (deployed 110) i.zoltar initialState [10] tr.before ∧
  ([10].foldr (fun n (g : Genesis) => g.burn n) ⟨0, 0, 0⟩) = i.genesis ∧
  reporterThreshold i tr = 20 ∧ nativeThreshold i tr = 20 ∧
  (forkSnapshot i tr).frozen = 100 ∧ (admittedGenesis i tr).frozen = 80 ∧
  admissionCredit i tr = 16 ∧ childSeed i tr = 96 ∧
  (sealedGenesis i tr).read 500 = frozen ∧ sealedCredit i tr = migration ∧
  (execute i.route (opening i tr) i.call i.clocks (i.genesis.read tr.nativeExternal)).transfers = pulls ∧
  tr.final.allowance 11 12 = payerAllowance ∧ tr.final.allowance 12 13 = 0 ∧
  tr.final.balanceOf 12 = custody ∧ tr.final.balanceOf Source.burnAddress = sinkBalance ∧
  tr.final.totalSupply = 110 ∧ readBalance final key = visible ∧
  final.claims = i.reporters.project.claims ∧
  readBalance final neighbor = readBalance i.reporters.project neighbor ∧
  readBalance final foreign = readBalance i.reporters.project foreign

theorem coveredEscrow : Observed (invocation 25 21) (trace 30 0 5) (initial 30)
    [] 30 75 21 15 35 21 := by
  have pre := prehistory 30 0 5
  obtain ⟨_, _, _, _, rt, nt, _, snap, admitted, net, seed, _, frozen, migration, pulls, _, _,
    _, sink, supply, allowance, _, _, _, finalAllowance, claims, balance, _, frame⟩ :=
    successful covered
  exact ⟨pre, preBurn_accounting pre, rt, nt, snap, admitted, net, seed, frozen 500,
    migration, pulls, allowance, finalAllowance, rfl, sink, supply, balance, claims,
    (frame neighbor (by decide)).2, (frame foreign (by decide)).2⟩

theorem coveredEscrowReseal :
    let i := invocation 25 21
    let tr := trace 30 0 5
    let before := firstSeal i tr
    remaining i tr = 5 ∧ before.migrationCredit = 21 ∧
    resealRemaining before = some 0 ∧
    ∀ after, Reseal (deployed 110) i before after ↔ after = before := by
  exact ⟨rfl, rfl, activationReseal covered ⟨rfl, rfl, rfl, rfl⟩⟩

theorem finiteShortfall : Observed (invocation 12 16) (trace 30 8 0) (initial 30)
    [(11, 8)] 22 80 16 28 30 16 := by
  have pre := prehistory 30 8 0
  obtain ⟨_, _, _, _, rt, nt, _, snap, admitted, net, seed, _, frozen, migration, pulls, _, _,
    _, sink, supply, allowance, _, _, _, finalAllowance, claims, balance, _, frame⟩ :=
    successful (shortfall 30 (Or.inl rfl))
  exact ⟨pre, preBurn_accounting pre, rt, nt, snap, admitted, net, seed, frozen 500,
    migration, pulls, allowance, finalAllowance, rfl, sink, supply, balance, claims,
    (frame neighbor (by decide)).2, (frame foreign (by decide)).2⟩

theorem maximumShortfall : Observed (invocation 12 16) (trace maxWord 8 0) (initial maxWord)
    [(11, 8)] maxWord 80 16 28 30 16 := by
  have pre := prehistory maxWord 8 0
  obtain ⟨_, _, _, _, rt, nt, _, snap, admitted, net, seed, _, frozen, migration, pulls, _, _,
    _, sink, supply, allowance, _, _, _, finalAllowance, claims, balance, _, frame⟩ :=
    successful (shortfall maxWord (Or.inr rfl))
  exact ⟨pre, preBurn_accounting pre, rt, nt, snap, admitted, net, seed, frozen 500,
    migration, pulls, allowance, finalAllowance, rfl, sink, supply, balance, claims,
    (frame neighbor (by decide)).2, (frame foreign (by decide)).2⟩

-- A completed parent fork selects the totalSupply getter arm. The payer has
-- a maximum allowance; the configured REPv2 implementation consumes eight.
private def externalTrace : Trace :=
  let before := (trace maxWord 8 0).before
  let funded := (externalTransfer before 12 11 12 8).getD before
  let approved := approve funded 12 13 20
  let admitted := (externalTransfer approved 13 12 Source.burnAddress 20).getD approved
  ⟨before, funded, approved, admitted, admitted, admitted, 110, 110, 110⟩

private theorem externalRun : Committed afterParentFork (invocation 12 16) externalTrace where
  authenticated := ⟨rfl, rfl, rfl, rfl, rfl⟩
  zero := rfl
  installed := rfl
  unforked := rfl
  timePositive := by decide
  liveClock := rfl
  sameTick := rfl
  sealNoAppend := rfl
  thresholdDivisor := by decide
  burnDivisor := by decide
  distinct := by decide
  payerNotBurn := by decide
  reporterNotBurn := by decide
  allocated := allocation 12
  escrowPositive := by decide
  live := Or.inl rfl
  reporterRead := rfl
  reporterBound := by decide
  fund := rfl
  fundedRead := rfl
  approval := ⟨by decide, by decide, rfl⟩
  nativeRead := rfl
  nativePositive := by decide
  admission := rfl
  sealCovered := by decide
  sealStep := ⟨rfl, rfl⟩
  sealSupply := by decide

theorem externalMaximumShortfall :
    externalTrace.final.balanceOf 11 + 8 = externalTrace.before.balanceOf 11 ∧
    externalTrace.final.allowance 11 12 = maxWord - 8 ∧
    readBalance (((book 12).final key 20 5 (invocation 12 16).clocks).project) key = 16 := by
  obtain ⟨_, debit, allowance, _, escrow, _⟩ := external_admission externalRun
  exact ⟨debit, allowance, escrow⟩

end Inv49.GenesisFunding.Examples
