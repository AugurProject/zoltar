import Trading38Authorization
namespace Trading38
/-- The existing ordinary authorization history derives every stored allowance word bound. -/
theorem AuthorizationHistory.fits {a : Allowances} (history : AuthorizationHistory a) :
    ∀ owner spender,a owner spender<wordLimit := by
  induction history with
  | start => intro owner spender;exact (by decide : 0<wordLimit)
  | approve history owner spender value ordinary fit ih =>
    intro query target
    unfold Trading38.approve
    split
    · exact fit
    · exact ih query target
  | spend history owner spender value allowed ih =>
    intro query target
    unfold Trading38.spend
    split
    · exact ih query target
    · unfold Trading38.approve
      split
      · exact Nat.lt_of_le_of_lt (Nat.sub_le _ _) (ih owner spender)
      · exact ih query target
end Trading38
