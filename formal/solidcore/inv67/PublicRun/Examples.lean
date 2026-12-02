import PublicRun.Correspondence

namespace Inv67.PublicRun

open Inv66

-- Both questions already have incumbent supply. The actor starts empty.
private def first : QuestionRow := ⟨7, 2 * scale, 2, ⟨0, 0, 0⟩⟩
private def second : QuestionRow := ⟨19, 2 * scale, 2, ⟨0, 0, 0⟩⟩
private def opening : Snapshot := ⟨42, 4, 0, 0, 4 * scale, 1, 1, [first, second]⟩
private def firstMinted : QuestionRow := ⟨7, 3 * scale, 3, ⟨1, 1, 1⟩⟩
private def secondMinted : QuestionRow := ⟨19, 3 * scale, 3, ⟨1, 1, 1⟩⟩
private def one : Snapshot := { opening with
  cash := 5, weight := 5 * scale, questions := [firstMinted, second] }
private def two : Snapshot := { opening with
  cash := 6, weight := 6 * scale, questions := [firstMinted, secondMinted] }
private def endpoint : Snapshot := { opening with
  cash := 5, weight := 5 * scale, questions := [first, secondMinted] }

private theorem prefixOne : History opening [.mint 1 1] one :=
  .snoc (.nil (by unfold Portfolio.Book.WellFormed Portfolio.Question.WellFormed; decide))
    (.mint [] [second] first 1 1 rfl (by decide) (by decide) rfl (by intro; decide) rfl)
    (by unfold Portfolio.Book.WellFormed Portfolio.Question.WellFormed; decide)

private theorem prefixTwo : History opening [.mint 1 1, .mint 1 1] two :=
  .snoc prefixOne (.mint [firstMinted] [] second 1 1 rfl (by decide) (by decide) rfl (by intro; decide) rfl)
    (by unfold Portfolio.Book.WellFormed Portfolio.Question.WellFormed; decide)

private theorem complete : History opening [.mint 1 1, .mint 1 1, .redeem 1 1] endpoint :=
  .snoc prefixTwo (.redeem [] [secondMinted] firstMinted 1 1 rfl (by decide)
    (by unfold Balances.CanBurn; decide) rfl rfl)
    (by unfold Portfolio.Book.WellFormed Portfolio.Question.WellFormed; decide)

example : deposits [.mint 1 1, .mint 1 1, .redeem 1 1] = 2 ∧
    payouts [.mint 1 1, .mint 1 1, .redeem 1 1] = 1 ∧ endpoint.quoteSum = 1 := by decide

example : 1 + endpoint.quoteSum ≤ 2 :=
  deposits_only complete (by simp [opening, first, second, Balances.held])

-- Unequal outcome balances still price only the available complete sets.
example : ((Balances.mk 5 2 3).merge 2).held = 0 := by decide

end Inv67.PublicRun
