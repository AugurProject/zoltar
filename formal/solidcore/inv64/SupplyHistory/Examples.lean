import SupplyHistory

namespace Inv64.SupplyHistory.Examples
open Inv39 (balance setBalance move)
open Inv39.Current
open Inv39.FactoryHistory (Factory Child History Entry firstSplit)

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

private def reads (token owner : Nat) : Nat :=
  if token = 5 then
    if owner = 1 then 30 else if owner = 2 then 81 else if owner = 3 then 50 else 0
  else 0

private def supply (token : Nat) : Nat := if token = 5 then 161 else 0

private def child : ChildCheckpoint reads supply where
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
    change reads 5 account = balance account [(1, 30), (3, 50), (2, 81)]
    simp [reads, balance, one, two, three, Ne.symm one, Ne.symm two, Ne.symm three]

section Rescue

open CanonicalRescue (TokenState Observation Binding ordinaryRescue)

private def market : Market :=
  ⟨10, 11, 900000000000000000, 1000000, 10000, 818181818181818181, 7, 4, fun _ _ => 2⟩
private def positions (a : Nat) : Position :=
  ⟨a + 4, a, 81, 100, maxHealthy 81 100 10000, 3, 1⟩
private def tokens (a : Nat) : TokenState :=
  ⟨reads a, fun owner operator => if owner = 1 ∧ operator = 2 then 22 else 0, supply a⟩
private def observed : Observation where
  cloneUniverse ledger := if ledger = 2 then some 4 else none
  cloneToken ledger := if ledger = 2 then some 5 else none
  snapshot ledger key := if ledger = 2 ∧ key = 4 then some (market, positions) else none
  tokenState token := if token = 5 then some (tokens 5) else none
  childCreatedByZoltar key token := key = 4 ∧ token = 5
  genesisStandInDeployed _ := False
  genesisRegistryToken := none
private def bound : Binding observed market positions tokens :=
  ⟨2, 4, 5, .child 4 5, rfl, rfl, rfl, rfl, rfl, rfl, ⟨rfl, rfl⟩⟩

theorem rescue_from_prefix :
    ∃ after moved, ordinaryRescue market positions tokens bound 1 19 = some (after, moved) ∧
      (after 1).rep = 100 ∧ moved.balanceOf 2 = 100 ∧ moved.totalSupply = 161 ∧
      moved.allowance 1 2 = 3 := by
  have executes : (ordinaryRescue market positions tokens bound 1 19).isSome = true := by decide
  cases success : ordinaryRescue market positions tokens bound 1 19 with
  | none => simp [success] at executes
  | some pair =>
    obtain ⟨after, moved⟩ := pair
    obtain ⟨_, _, _, _, _, _, rep, _, _, _, _, credit, unchanged, allowance, _⟩ :=
      SupplyHistory.ordinaryRescue_success child (by decide) rfl (by decide) (by decide) rfl rfl rfl success
    exact ⟨after, moved, rfl, rep, credit, unchanged, allowance⟩

end Rescue

section Withdrawal

open Inv58.CanonicalWithdrawal
open Inv58.Withdrawal (Accounts)

private def registry : Registry where
  code address := match address with
    | 1 => some .oracle
    | 2 => some .escrow
    | 5 => some .childRep
    | 6 => some .weth9
    | 8 => some .feed
    | _ => none
  childToken z u := if z = 10 ∧ u = 4 then some 5 else none
  collateral pool := if pool = 7 then 6 else 0
  factoryZoltar f := if f = 9 then 10 else 0
  cloneBindings feed := if feed = 8 then (4, 5) else (0, 0)
  factoryOracle f := if f = 9 then 1 else 0
  poolFeed f pool u := if f = 9 ∧ pool = 7 ∧ u = 4 then some 8 else none

private def installed : Installation registry :=
  ⟨10, 9, 7, 4, 1, 8, ⟨2, 3, 6, 5⟩, 1, 6, 5, 1, 8,
    rfl, rfl, rfl, rfl, rfl, by decide, rfl, rfl, rfl, rfl, rfl,
    rfl, rfl, rfl, rfl, rfl, rfl, by decide, by decide, by decide, by decide, by decide⟩

private def holder (oracle owner token : Nat) : Nat :=
  if oracle = 1 ∧ owner = 2 ∧ token = 5 then 11 else 0

private def opening : SupplyHistory.Withdrawal.Opening installed holder reads supply where
  child := child
  zoltar := rfl
  universeKey := rfl
  repToken := rfl
  holderWord := fun token => by
    change (if 1 = 1 ∧ 2 = 2 ∧ token = 5 then 11 else 0) ≤ Inv58.maxWord
    split <;> decide
  otherWord := fun token foreign owner => by simp [reads, show token ≠ 5 from foreign]

private def delivered (recipient oracleBalance recipientBalance : Nat) : Prop :=
  ∃ out : Accounts, single opening.checkpoint 3 .rep recipient = .ok out ∧
    out.balances 5 1 = oracleBalance ∧ out.balances 5 recipient = recipientBalance ∧
    out.balances 5 2 = 0

private def result (recipient : Nat) : Accounts :=
  match single opening.checkpoint 3 .rep recipient with
  | .ok out => out
  | .error pending => pending

theorem distinct_recipient : delivered 3 20 141 := by
  have success : single opening.checkpoint 3 .rep 3 = .ok (result 3) := rfl
  exact ⟨result 3, success,
    (SupplyHistory.Withdrawal.rep_withdrawal_success opening success).2, rfl, rfl⟩

theorem oracle_recipient : delivered 1 111 111 := by
  have success : single opening.checkpoint 3 .rep 1 = .ok (result 1) := rfl
  exact ⟨result 1, success,
    (SupplyHistory.Withdrawal.rep_withdrawal_success opening success).2, rfl, rfl⟩

end Withdrawal
end Inv64.SupplyHistory.Examples
