import CanonicalFunding

namespace Inv49.CanonicalFunding.Examples

open FundingHistory
open Inv64.CanonicalRescue (maxWord)
open Inv39.FactoryHistory (Child Factory Entry History firstSplit reusedSplit)

private def key : Key := (1, 7)
private def neighbor : Key := (1, 8)
private def foreign : Key := (2, 7)

private def book : ReporterStorage :=
  { pointer := fun k => if k = foreign then 2 else 1
    snapshot := fun id => if id = 1 then ⟨7, 42, 0, false⟩ else ⟨5, 43, 3, false⟩
    lastId := 2
    history := fun u => if u = 2 then [(5, 1)] else []
    claims := fun _ _ => 9 }

private def clocks : Clocks := ⟨4, false, 4, false⟩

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

private theorem allocated (k) : book.pointer k ≤ book.lastId := by
  by_cases hk : k = foreign <;> simp [book, hk]

private abbrev Commit (amount divisor inventory due : Nat) :=
  CommittedChildFunding route call clocks book factory funded entries
    (fun _ => 21) (allowance amount) divisor 5 inventory (paid amount due)

private def Observed (amount divisor inventory due : Nat)
    (pulls : List (Nat × Nat)) (threshold payerAllowance sealAllowance visible : Nat) : Prop :=
  let moved := paid amount due
  let approved := moved.approve 12 13 threshold
  let remaining := inventory - (threshold - threshold / 5)
  let final := (approved.burn 12 threshold).seal 12 13 remaining
  let reporter := (book.final key threshold 5 clocks).project
  (execute route (opening book funded (allowance amount) divisor 5)
      call clocks approved.theoretical).transfers = pulls ∧
    thresholdAt approved.theoretical divisor = threshold ∧
    final.erc20.allowance 11 12 = payerAllowance ∧
    final.erc20.allowance 12 13 = sealAllowance ∧
    readBalance reporter key = visible ∧
    reporter.claims = book.project.claims ∧ readBalance reporter neighbor = 7 ∧
    readBalance reporter foreign = 0

theorem finiteFunding : Observed 6 4 12 3 [(11, 3)] 10 3 4 8 := by
  have committed : Commit 6 4 12 3 :=
    ⟨installed, ⟨rfl, rfl, rfl, rfl, rfl⟩, rfl, rfl, by decide, by decide, by decide, by decide,
      by decide, allocated, Or.inl rfl, by decide, rfl, by decide, by decide, by decide⟩
  obtain ⟨_, _, _, _, transfers, _, _, reread, _, _, _, spent, _, approval, _, _, _, claims,
    balance, _, frame⟩ := successful committed
  exact ⟨transfers, reread, spent, approval, balance, claims, (frame neighbor (by decide)).2,
    (frame foreign (by decide)).2⟩

theorem maximumAllowance : Observed maxWord 4 8 3 [(11, 3)] 10 maxWord 10 8 := by
  have committed : Commit maxWord 4 8 3 :=
    ⟨installed, ⟨rfl, rfl, rfl, rfl, rfl⟩, rfl, rfl, by decide, by decide, by decide, by decide,
      by decide, allocated, Or.inl rfl, by decide, rfl, by decide, by decide, by decide⟩
  obtain ⟨_, _, _, _, transfers, _, _, reread, _, _, _, spent, _, approval, _, _, _, claims,
    balance, _, frame⟩ := successful committed
  exact ⟨transfers, reread, spent, approval, balance, claims, (frame neighbor (by decide)).2,
    (frame foreign (by decide)).2⟩

theorem noPull : Observed 0 8 7 0 [] 5 0 3 6 := by
  have committed : Commit 0 8 7 0 :=
    ⟨installed, ⟨rfl, rfl, rfl, rfl, rfl⟩, rfl, rfl, by decide, by decide, by decide, by decide,
      by decide, allocated, Or.inl rfl, by decide, rfl, by decide, by decide, by decide⟩
  obtain ⟨_, _, _, _, transfers, _, _, reread, _, _, _, spent, _, approval, _, _, _, claims,
    balance, _, frame⟩ := successful committed
  exact ⟨transfers, reread, spent, approval, balance, claims, (frame neighbor (by decide)).2,
    (frame foreign (by decide)).2⟩

end Inv49.CanonicalFunding.Examples
