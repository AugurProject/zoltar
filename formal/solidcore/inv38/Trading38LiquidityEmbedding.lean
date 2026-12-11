import Trading38LiquidityHistory
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Trading38
open Inv39
/-- Every prior actual token history is admitted with all its premises unchanged. -/
theorem ContextHistory.liquidity {A : Nat → Prop} {P : Nat → Nat → Prop} {N : Nat → Prop} {self : Nat}
    {initial post : State} {start final : Balances} {initialAuth finalAuth : Allowances}
    (history : ContextHistory A P N self initial start initialAuth post final finalAuth) :
    LiquidityHistory A P N self initial start initialAuth post final finalAuth :=
  .token (.refl _ _ _) history
end Trading38
