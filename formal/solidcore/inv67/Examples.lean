import Inv67

open Inv66 Inv67

private def emptyBook : Account := ⟨0, 0, 0, 0, 0, 0, 0⟩
private def minted := afterMint emptyBook 5
private def partialBurn := afterBurn minted 2
private def finalBurn := afterBurn partialBurn.2 3

example : partialBurn.1 = 2 ∧ partialBurn.2.quote = 3 ∧
    finalBurn.1 = 3 ∧ finalBurn.2.quote = 0 := by decide

private theorem roundTrip : Run emptyBook 5 5 finalBurn.2 := by
  have mint : Step emptyBook 5 0 minted :=
    Step.mint _ _ (by decide) (by decide) (by unfold Account.WellFormed; decide)
  have first : Step minted 0 2 partialBurn.2 :=
    Step.redeem _ 2 (by decide) (by decide) (by unfold Account.WellFormed; decide)
  have last : Step partialBurn.2 0 3 finalBurn.2 :=
    Step.redeem _ 3 (by decide) (by decide) (by unfold Account.WellFormed; decide)
  exact Run.cons mint (Run.cons first (Run.cons last
    (Run.nil _ (by unfold Account.WellFormed; decide))))

example : 5 + finalBurn.2.quote ≤ 5 :=
  no_profit_zero_holdings roundTrip rfl (Or.inl rfl)

-- A static same-question holder starts with fractional carry already in
-- the book. Mint dust escrows a whole raw unit. The actor can only draw
-- a non-last payout even after burning all of its own shares.
private def sharedBook : Account := ⟨6, 0, 1, 3 * scale, 3 * scale, 3, 0⟩
private def sharedMint := afterMint sharedBook 3
private def sharedBurn := afterBurn sharedMint 1

example : sharedMint.held = 1 ∧ sharedMint.escrow = 1 ∧
    sharedMint.carry = 1 ∧ sharedBurn.1 = 1 ∧ sharedBurn.2.held = 0 ∧
    sharedBurn.2.escrow = 2 ∧ sharedBurn.2.carry = 0 := by decide

example : 1 + sharedBurn.2.quote ≤ 3 := by
  have mint : Step sharedBook 3 0 sharedMint :=
    Step.mint _ _ (by decide) (by decide) (by unfold Account.WellFormed; decide)
  have burn : Step sharedMint 0 1 sharedBurn.2 :=
    Step.redeem _ 1 (by decide) (by decide) (by unfold Account.WellFormed; decide)
  have run : Run sharedBook 3 1 sharedBurn.2 :=
    Run.cons mint (Run.cons burn (Run.nil _ (by unfold Account.WellFormed; decide)))
  exact no_profit_zero_holdings run rfl (Or.inr (Or.inl (by decide)))

-- Last-book payout reaches existing carry. A sole holder cannot budget
-- only the floored net value of its opening inventory.
private def inherited : Account := ⟨1, 0, 1, scale - 1, scale - 1, 1, 1⟩

example : inherited.value / scale = 0 ∧ inherited.quote = 1 ∧
    (afterBurn inherited 1).1 = 1 ∧ (afterBurn inherited 1).2.carry = 0 := by decide
