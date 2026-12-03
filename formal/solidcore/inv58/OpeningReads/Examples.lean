import OpeningReads

namespace Inv58.OpeningReads.Examples

open Inv39 (balance setBalance move)
open Inv39.Current
open Inv39.FactoryHistory (Factory Child History Entry firstSplit)
open Inv64.SupplyHistory (ChildCheckpoint)
open Inv58.Withdrawal (Accounts atomic)

private def factory : Factory := ⟨10, 4, 5, by decide, by decide, by decide⟩
private def minted : Child := ⟨factory.installation 200, ⟨200, 162, setBalance 1 162 []⟩⟩
private def firstMove : Child :=
  { minted with token := ⟨200, 162, move 1 2 81 minted.token.balances⟩ }
private def secondMove : Child :=
  { firstMove with token := ⟨200, 162, move 1 3 50 firstMove.token.balances⟩ }
private def burned : Child :=
  { secondMove with token := ⟨199, 161, setBalance 1 30 secondMove.token.balances⟩ }

private def entries : List Entry :=
  [.install .splitIteration (factory.installation 200), .invoke 5 10 .mint 162,
    .invoke 5 1 .transfer 81, .invoke 5 1 .transfer 50, .invoke 5 10 .burn 1]

private theorem committedPrefix : History factory none entries (some burned) := by
  have start : History factory none (entries.take 2) (some minted) :=
    firstSplit (by decide : 200 < wordLimit) (.mint (a := 1) (by decide) (by decide))
  refine start.append (.cons (next := some firstMove) ?_
    (.cons (next := some secondMove) ?_ (.cons ?_ .nil)))
  · exact .invoke (.transfer .transfer (.inl rfl)) (by simp)
      (.transfer (from_ := 1) (to := 2) (.inl rfl) (by decide) (by decide) (by decide))
  · exact .invoke (.transfer .transfer (.inl rfl)) (by simp)
      (.transfer (from_ := 1) (to := 3) (.inl rfl) (by decide) (by decide) (by decide))
  · exact .invoke (.burn .burnRep) (fun _ => rfl) (.burn (a := 1) (by decide) (by decide) (by decide))

private def boundary : Boundary := ⟨1, 123, 2, 0⟩
private def feed : FeedRead := ⟨7, 1, 6, 12, 4, 5⟩
private def images : RuntimeImages := ⟨"01", "02", "03", "04"⟩

private def reads (repClaim : Word) : Reads boundary where
  code account := match account with
    | 1 => some .oracle
    | 2 => some .escrow
    | 5 => some .childRep
    | 6 => some .weth9
    | 8 => some .feed
    | _ => none
  runtime account := match account with
    | 1 => some images.oracle
    | 2 => some images.escrow
    | 5 => some images.childRep
    | 6 => some Inv59Installation.compiledWeth
    | 8 => some feed.runtime
    | 12 => some images.feedImplementation
    | _ => none
  childToken z u := if z = 10 ∧ u = 4 then some 5 else none
  poolCollateral pool := if pool = 7 then 6 else 0
  factoryZoltar account := if account = 9 then 10 else 0
  factoryOracle account := if account = 9 then 1 else 0
  poolFeed account pool u := if account = 9 ∧ pool = 7 ∧ u = 4 then some 8 else none
  escrow account := if account = 2 then ⟨3, 1, 8, 6, 5⟩ else ⟨0, 0, 0, 0, 0⟩
  feed account := if account = 8 then feed else ⟨0, 0, 0, 0, 0, 0⟩
  tokenHolder account owner token :=
    if account = 1 ∧ owner = 2 then
      if token = 5 then repClaim else if token = 6 then 6 else 0
    else 0
  tokenBalance token owner :=
    if token = 5 then
      if owner = 1 then 30 else if owner = 2 then 81 else if owner = 3 then 50 else 0
    else if token = 6 then
      if owner = 1 then 100 else if owner = 2 then 4 else if owner = 3 then 13 else 0
    else 0
  tokenSupply token := if token = 5 then 161 else 0

private def child (claim : Word) : ChildCheckpoint (reads claim).balance (reads claim).supply where
  factory := factory
  entries := entries
  child := burned
  history := committedPrefix
  supplyRead := rfl
  balanceRead := by
    intro account
    by_cases one : account = 1
    · subst account
      rfl
    by_cases two : account = 2
    · subst account
      rfl
    by_cases three : account = 3
    · subst account
      rfl
    change (reads claim).balance 5 account = balance account [(1, 30), (3, 50), (2, 81)]
    simp [Reads.balance, reads, balance, one, two, three, Ne.symm one, Ne.symm two, Ne.symm three]

private def installed (claim : Word) : InstalledAt (reads claim) 2 9 images where
  oracleCode := rfl
  feedCode := rfl
  escrowCode := rfl
  repCode := rfl
  wethCode := rfl
  oracleRuntime := ⟨by decide, rfl⟩
  feedRuntime := rfl
  feedImplementationRuntime := ⟨by decide, rfl⟩
  escrowRuntime := ⟨by decide, rfl⟩
  repRuntime := ⟨by decide, rfl⟩
  wethRuntime := rfl
  child := by change (4 : Nat) ≠ 0; decide
  registered := rfl
  configured := rfl
  factoryConfigured := rfl
  feedRegistered := rfl
  oracleBinding := rfl
  repBinding := rfl
  collateralBinding := rfl
  oracleNonzero := by change (1 : Nat) ≠ 0; decide
  collateralNonzero := by change (6 : Nat) ≠ 0; decide
  repNonzero := by change (5 : Nat) ≠ 0; decide
  escrowNonzero := by decide
  freshForSponsor := by change (3 : Nat) ≠ 2; decide
  supplyHistory := child claim
  zoltar := rfl
  universeKey := rfl
  childRegistry := rfl

private def projection : Except Accounts Accounts → Accounts
  | .ok out | .error out => out

theorem sponsor_redirects_rep_to_oracle :
    ∃ out, (reads 11).single 2 3 5 1 = .ok out ∧
      out.balances 5 1 = 111 ∧ out.balances 5 2 = 0 ∧ out.holder 2 6 = 6 := by
  let out := projection ((reads 11).single 2 3 5 1)
  have succeeded : (reads 11).single 2 3 5 1 = .ok out := rfl
  obtain ⟨_, _, accounting, oracleBalance, idleHolder, _⟩ :=
    single_delivery (installed 11) (t := .rep) succeeded
  exact ⟨out, succeeded, oracleBalance, accounting.2.1, idleHolder⟩

theorem anyone_delivers_both_to_sponsor :
    ∃ out, (reads 11).batch 2 = .ok out ∧
      out.holder 2 5 = 1 ∧ out.holder 2 6 = 1 ∧
      out.balances 5 3 = 141 ∧ out.balances 6 3 = 22 := by
  let out := projection ((reads 11).batch 2)
  have succeeded : (reads 11).batch 2 = .ok out := rfl
  have rep := batch_delivery (installed 11) succeeded .rep
  have weth := batch_delivery (installed 11) succeeded .weth
  exact ⟨out, succeeded, rep.1, weth.1, rep.2.2, weth.2.2⟩

theorem insufficient_rep_preserves_opening :
    atomic ((reads 42).accounts 2) ((reads 42).single 2 13 5 3) =
      (reads 42).accounts 2 := by
  let pending := projection ((reads 42).single 2 13 5 3)
  have failed : (reads 42).single 2 13 5 3 = .error pending := rfl
  exact single_restored (installed 42) (t := .rep) failed

theorem failed_second_leg_allows_independent_weth :
    ∃ pending out, (reads 42).batch 2 = .error pending ∧ pending.balances 6 3 = 22 ∧
      atomic ((reads 42).accounts 2) ((reads 42).batch 2) = (reads 42).accounts 2 ∧
      (∀ caller, (reads 42).single 2 caller 6 3 = .ok out) ∧
      out.balances 6 3 = 22 ∧ out.holder 2 5 = 42 ∧ out.balances 5 2 = 81 := by
  let pending := projection ((reads 42).batch 2)
  let out := projection ((reads 42).single 2 3 6 3)
  have failed : (reads 42).batch 2 = .error pending := rfl
  have deliverable : (reads 42).single 2 3 6 3 = .ok out := rfl
  obtain ⟨restored, delivered, idleHolder, idleBalance⟩ :=
    independent_delivery (installed 42) (t := .weth) failed deliverable
  exact ⟨pending, out, failed, rfl, restored, delivered, rfl, idleHolder, idleBalance 2⟩

end Inv58.OpeningReads.Examples
