import Trading38ContextHistory
import Trading38TokenHistory
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Trading38
open Inv39
/-- The prior fixed-context history is a special case, with every premise retained. -/
theorem TokenHistory.contextual {A : Nat → Prop} {P : Nat → Nat → Prop} {N : Nat → Prop} {self : Nat}
    {initial post : State} {start final : Balances} {initialAuth finalAuth : Allowances}
    (history : TokenHistory A P N self initial start initialAuth post final finalAuth) :
    ContextHistory A P N self initial start initialAuth post final finalAuth := by
  have ctx (sender : Nat) : PublicContext (Transfer.callContext sender self) := ⟨rfl,rfl,rfl⟩
  induction history with
  | refl => exact .refl _ _ _
  | approve history owner spender value out ow sw vf ordinary seen run ih =>
    exact .approve ih (Transfer.callContext owner self) (ctx owner) rfl spender value out ow sw vf ordinary seen run
  | transfer history src dst value out xw yw vf ordinary X Y run ih =>
    exact .transfer ih (Transfer.callContext src self) (ctx src) rfl dst value out xw yw vf ordinary X Y run
  | transferFrom history src dst caller value out xw yw cw vf X Y seen run ih =>
    exact .transferFrom ih (Transfer.callContext caller self) (ctx caller) rfl src dst value out xw yw cw vf X Y seen run
  | permit history owner spender value deadline vv rr ss caller out ow sw vf df byte ordinary seen nonceSeen run ih =>
    exact .permit ih (Transfer.callContext caller self) (ctx caller) rfl owner spender value deadline vv rr ss out ow sw vf df byte ordinary seen nonceSeen run
end Trading38
