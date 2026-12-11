import Trading38SpendBranch
import Trading38Frames
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
open Inv39
/-- Only the addressed allowance slot needs separation from the admitted LP footprint. -/
structure Separate (A : Nat → Prop) (owner spender : Nat) : Prop where
  balances : ∀ account,A account → Shared.norm (slot owner spender)≠Shared.norm (balanceSlot account)
  issued : Shared.norm (slot owner spender)≠Shared.norm 2

theorem framed (s : State) (A : Nat → Prop) (b : Balances) (owner spender old value : Nat) (before : Books A s b)
    (separate : old<R-1 → Separate A owner spender) : Books A (afterSpend s owner spender old value) b := by
  unfold afterSpend
  split
  · rename_i finite
    exact before.outside (slot owner spender) (old-value) (separate finite).balances (separate finite).issued
  · exact before
end Trading38.Allowance
