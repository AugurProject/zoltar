import ChildActivation

set_option autoImplicit false

namespace Inv49.ChildActivation.Examples

open FundingHistory CanonicalFunding
open Inv39.FactoryHistory (Child Factory Entry History firstSplit reusedSplit)

private def key : Key := (1, 7)
private def neighbor : Key := (1, 8)
private def foreign : Key := (2, 7)

private def book : ReporterStorage :=
  { pointer := fun k => if k = key then 1 else if k = foreign then 2 else if k = neighbor then 3 else 0
    snapshot := fun id => if id = 1 then ⟨7, 42, 0, false⟩ else if id = 2 then ⟨5, 43, 3, false⟩
      else if id = 3 then ⟨4, 44, 0, false⟩ else ⟨0, 0, 0, false⟩
    lastId := 3
    history := fun u => if u = 2 then [(5, 1)] else []
    claims := fun _ _ => 9 }

private def factory : Factory := ⟨13, 1, 21, by decide, by decide, by decide⟩
private def first : Child :=
  ⟨factory.installation 40, ⟨40, 20, Inv39.setBalance 11 20 []⟩⟩
private def funded : Child :=
  { first with token := ⟨40, 34, Inv39.setBalance 12 14 first.token.balances⟩ }
private def entries : List Entry :=
  [.install .splitIteration (factory.installation 40), .invoke 21 13 .mint 20,
   .invoke 21 13 .mint 14]
private def route : Route :=
  ⟨fun _ => ⟨key, some 5, 6, true, false⟩, fun _ => some 5, 5, 12⟩
private def call : Call := ⟨6, 8, 11⟩
private def allowance (amount owner spender : Nat) :=
  if owner = 11 ∧ spender = 12 then amount else 0
private def before (amount : Nat) : Rep := ⟨tokenView funded (allowance amount), 40⟩
private def paid (amount due : Nat) := ((before amount).pull 11 12 due).getD (before amount)

private theorem installed : History factory none entries (some funded) := by
  have firstMint : History factory none
      [.install .splitIteration (factory.installation 40), .invoke 21 13 .mint 20]
      (some first) :=
    firstSplit (by decide : 40 < Inv39.Current.wordLimit)
      (.mint (a := 11) (by decide) (by decide))
  exact firstMint.append (.cons (reusedSplit (.mint (a := 12) (by decide) (by decide))) .nil)

private theorem allocated (k : Key) : book.pointer k ≤ book.lastId := by
  simp only [book]
  repeat
    first | split | decide


private def invocation : Invocation where
  route := route
  call := call
  factory := factory
  child := funded
  entries := entries
  registry := fun u => if u = 1 then 21 else 22
  allowance := allowance 6
  storage := book
  thresholdDivisor := 4
  burnDivisor := 5
  inventory := 12
  moved := paid 6 3
  wall := 100
  clock := fun u wall => if u = 1 then wall - 96 else 0
  clockRegistered := true
  clockReady := true
  liveAppend := false
  sealAppend := false

private def deployment : Deployment :=
  ⟨⟨fun _ => 5, fun _ => 9, fun _ => 12, fun _ => 13, fun _ => invocation.registry⟩, fun _ => 5⟩

private def reporterEntry := firstReturn invocation
private def reporterExit := (reseal invocation reporterEntry).getD reporterEntry

private theorem unchanged (path : List (List String)) (w : World) : Calls path w w := by
  induction path with
  | nil => exact .done w
  | cons writes rest ih =>
    apply Calls.next w
    have same : patch writes w w = w := by simp [patch]
    rw [same]
    exact ih

private theorem run : PublicRun deployment invocation 0 false reporterEntry reporterExit reporterExit where
  funding :=
    ⟨installed, ⟨rfl, rfl, rfl, rfl, rfl⟩, rfl, rfl, by decide, by decide, by decide, by decide,
      by decide, allocated, Or.inl rfl, by decide, rfl, by decide, by decide, by decide⟩
  accounting := rfl
  reporter := rfl
  reporterClock := rfl
  protocol := rfl
  coordinatorProtocol := rfl
  registryRead := rfl
  nativeChild := by decide
  openingUnforked := rfl
  frozenRequiresFork := by decide
  wallPositive := by decide
  registered := rfl
  ready := rfl
  nativeSubtraction := by decide
  intervening := unchanged _ _
  reporterReturn := rfl
  suffix := unchanged _ _

theorem positivePublicReturn :
    reporterExit.rep.erc20.balanceOf 11 = 17 ∧
    reporterExit.rep.erc20.balanceOf 12 = 3 ∧
    reporterExit.rep.erc20.allowance 11 12 = 3 ∧
    reporterExit.rep.erc20.allowance 12 13 = 4 ∧
    reporterExit.rep.erc20.totalSupply = 20 ∧ reporterExit.rep.theoretical = 26 ∧
    reporterExit.native.forkTime = 100 ∧ reporterExit.native.forkQuestion = 7 ∧
    reporterExit.native.childSupply = 38 ∧ reporterExit.native.credit = 12 ∧
    reporterEntry.book.inventory - reporterEntry.native.credit = 0 ∧
    reporterExit.clock 1 reporterExit.native.forkTime = 4 ∧
    readBalance reporterExit.book.storage.project key = 8 ∧
    (reporterExit.book.storage.project.questions key).haircutPaid = true ∧
    readBalance reporterExit.book.storage.project neighbor = 4 ∧
    readBalance reporterExit.book.storage.project key + readBalance reporterExit.book.storage.project neighbor =
      reporterExit.book.inventory ∧ readBalance reporterExit.book.storage.project foreign = 0 := by
  obtain ⟨_, _, _, _, time, _, question, snapshot, _, clock, _, zero, migration, inventory,
    pulled, debit, spent, _, _, _, custody, approval, theoretical, circulating, _, balance, haircut, neighbors⟩ :=
    successfulWrapper run
  have payer : reporterExit.rep.erc20.balanceOf 11 + 3 = 20 := debit
  have moved : invocation.moved.erc20.balanceOf invocation.route.reporter = 17 := pulled
  have reporter : reporterExit.rep.erc20.balanceOf 12 + 10 + 4 = 17 := by
    rw [moved] at custody
    exact custody
  have neighborBalance : readBalance reporterExit.book.storage.project neighbor = 4 :=
    (neighbors neighbor (by decide)).2.trans rfl
  have triggerBalance : readBalance reporterExit.book.storage.project key = 8 := balance
  exact ⟨by omega, by omega, spent, approval, circulating, theoretical,
    time, question, snapshot, migration, zero, clock, balance, haircut, neighborBalance,
    by rw [triggerBalance, neighborBalance, inventory]; rfl,
    (neighbors foreign (by decide)).2.trans rfl⟩

end Inv49.ChildActivation.Examples
