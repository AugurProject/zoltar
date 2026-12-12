import Portfolio.Proof

namespace Inv67.Portfolio

open Inv66

-- The first question begins with inherited holdings. Mint the second
-- question, fully burn the first, then release the last book unit.
private def first : Question := ⟨7, 3, 2, 2⟩
private def second : Question := ⟨19, 0, 0, 0⟩
private def opening : Book := ⟨2, 0, 0, 3, 1, 1, [first, second]⟩
private def minted :=
  replace opening [first] second [] (Inv67.afterMint (opening.account second) 1)
private def firstBurn := Inv67.afterBurn (minted.account first) 2
private def reduced := replace minted [] first (minted.questions.drop 1) firstBurn.2
private def secondMinted : Question := ⟨19, 1, 1, 1⟩
private def lastBurn := Inv67.afterBurn (reduced.account secondMinted) 1
private def closed := replace reduced [⟨7, 0, 0, 0⟩] secondMinted [] lastBurn.2

-- The first burn empties its question while the second question keeps
-- the book open. The final quote and payout include the book carry.
example : minted.aggregateQuote = 2 ∧ firstBurn.1 = 2 ∧
    reduced.weight = 1 ∧ reduced.carry = 333333333 ∧
    reduced.aggregateQuote = 1 ∧ lastBurn.1 = 1 ∧
    closed.weight = 0 ∧ closed.cash = 0 ∧ closed.carry = 0 ∧
    closed.aggregateQuote = 0 := by decide

private theorem afterOpen : Run opening 0 0 opening :=
  Run.nil (by unfold Book.WellFormed Question.WellFormed; decide)

private theorem mintPrefix : Run opening 1 0 minted :=
  Run.snoc afterOpen
    (Step.mint opening [first] [] second 1 rfl
      (by unfold Book.WellFormed Question.WellFormed; decide)
      (by decide) (by decide) (by decide))
    (by unfold Book.WellFormed Question.WellFormed; decide)

private theorem partialPrefix : Run opening 1 2 reduced :=
  Run.snoc mintPrefix
    (Step.redeem minted [] (minted.questions.drop 1) first 2 rfl
      (by unfold Book.WellFormed Question.WellFormed; decide)
      (by decide) (by decide))
    (by unfold Book.WellFormed Question.WellFormed; decide)

private theorem complete : Run opening 1 3 closed :=
  Run.snoc partialPrefix
    (Step.redeem reduced [⟨7, 0, 0, 0⟩] [] secondMinted 1 rfl
      (by unfold Book.WellFormed Question.WellFormed; decide)
      (by decide) (by decide))
    (by unfold Book.WellFormed Question.WellFormed; decide)

example : 2 + reduced.aggregateQuote ≤ 1 + opening.openingAllowance :=
  finite_redemption_bound partialPrefix

example : 3 + closed.aggregateQuote ≤ 1 + opening.openingAllowance :=
  finite_redemption_bound complete

-- With another holder's weight and inherited carry, the scaled opening
-- potential is positive but its integral allowance is zero.
private def outsider : Question := ⟨7, 3, 2, 0⟩
private def zeroOpening : Book := ⟨2, 0, 1, 3, 1, 1, [outsider, second]⟩
private def zeroMinted :=
  replace zeroOpening [outsider] second [] (Inv67.afterMint (zeroOpening.account second) 1)

example : zeroOpening.potential = 1 ∧ zeroOpening.openingAllowance = 0 := by decide

example : zeroMinted.aggregateQuote ≤ 1 := by
  have run : Run zeroOpening 1 0 zeroMinted :=
    Run.snoc (Run.nil (by unfold Book.WellFormed Question.WellFormed; decide))
      (Step.mint zeroOpening [outsider] [] second 1 rfl
        (by unfold Book.WellFormed Question.WellFormed; decide)
        (by decide) (by decide) (by decide))
      (by unfold Book.WellFormed Question.WellFormed; decide)
  simpa using no_profit_zero_holdings run (by simp [zeroOpening, outsider, second])

-- A net-only allowance would fail even at the empty prefix. A fully
-- owned book can pay its inherited carry on the last release.
private def inherited : Book := ⟨1, 0, 1, scale - 1, 1, 1, [⟨7, scale - 1, 1, 1⟩]⟩

example : inherited.WellFormed := by unfold Book.WellFormed Question.WellFormed; decide

example : inherited.value / scale = 0 ∧ inherited.aggregateQuote = 1 ∧
    inherited.openingAllowance = 1 := by decide

end Inv67.Portfolio
