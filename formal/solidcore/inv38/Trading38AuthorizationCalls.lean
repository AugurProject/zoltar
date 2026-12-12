import Trading38PublicApproveWf
import Trading38PublicPermitWf
import Trading38PermitBooks
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Auth
open Inv39
/-- Actual ordinary approval/permit calls, with no intermediate readback or WF premises. -/
inductive AuthorizationCalls (P : Nat → Nat → Prop) (N : Nat → Prop) (self : Nat) :
    State → Allowances → State → Allowances → Prop where
  | refl (s : State) (a : Allowances) : AuthorizationCalls P N self s a s a
  | approve {initial s post : State} {start a : Allowances}
      (history : AuthorizationCalls P N self initial start s a)
      (owner spender value : Nat) (out : List Source.Value)
      (ow : owner<2^160) (sw : spender<2^160) (vf : value<R) (ordinary : owner≠lock) (seen : P owner spender)
      (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "approve") (Transfer.callContext owner self) s [.word spender,.word value]=some (.returned post out)) :
      AuthorizationCalls P N self initial start post (Trading38.approve a owner spender value)
  | permit {initial s post : State} {start a : Allowances}
      (history : AuthorizationCalls P N self initial start s a)
      (owner spender value deadline vv rr ss caller : Nat) (out : List Source.Value)
      (ow : owner<2^160) (sw : spender<2^160) (vf : value<R) (df : deadline<R) (byte : vv<256)
      (ordinary : owner≠lock) (seen : P owner spender) (nonceSeen : N owner)
      (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "permit") (Transfer.callContext caller self) s
        (permitArgs owner spender value deadline vv rr ss)=some (.returned post out)) :
      AuthorizationCalls P N self initial start post (Trading38.approve a owner spender value)

theorem AuthorizationCalls.preserves {P : Nat → Nat → Prop} {N : Nat → Prop} {self : Nat}
    {initial post : State} {start final : Allowances}
    (history : AuthorizationCalls P N self initial start post final) (A : Nat → Prop) (b : Balances)
    (allowSep : Trading38.Allowance.AllowanceSeparation P)
    (apart : ∀ owner spender,P owner spender → Trading38.Allowance.Separate A owner spender)
    (nonceApart : ∀ owner,N owner → NonceSeparation A P owner)
    (lp : Books A initial b) (readback : Trading38.Allowance.AllowanceBooks P initial start)
    (auth : AuthorizationHistory start) (wellFormed : TwinWf initial) :
    Books A post b ∧ Trading38.Allowance.AllowanceBooks P post final ∧ AuthorizationHistory final ∧ TwinWf post := by
  induction history generalizing b with
  | refl => exact ⟨lp,readback,auth,wellFormed⟩
  | approve history owner spender value out ow sw vf ordinary seen run ih =>
    obtain ⟨beforeLP,beforeRead,beforeAuth,beforeWf⟩ := ih b lp readback auth
    have written := Trading38.Allowance.publicApprovalBooks _ _ A P b _ owner self spender value out ow sw vf
      allowSep seen beforeRead beforeLP (apart owner spender seen).balances (apart owner spender seen).issued run
    have nextWf := Trading38.Allowance.actualApprovalWf _ _ owner self spender value out ow sw vf beforeWf.1 beforeWf.2 run
    exact ⟨written.2,written.1,.approve beforeAuth owner spender value ordinary vf,nextWf⟩
  | permit history owner spender value deadline vv rr ss caller out ow sw vf df byte ordinary seen nonceSeen run ih =>
    obtain ⟨beforeLP,beforeRead,beforeAuth,beforeWf⟩ := ih b lp readback auth
    have written := actualPermitBooks (Transfer.callContext caller self) _ _ A P b _ owner spender value deadline vv rr ss out
      ow sw vf df byte beforeWf.1 beforeWf.2 rfl rfl rfl beforeLP beforeRead beforeAuth ordinary allowSep seen
      (nonceApart owner nonceSeen) (apart owner spender seen) run
    have nextWf := actualPermitWf (Transfer.callContext caller self) _ _ owner spender value deadline vv rr ss out
      ow sw vf df byte beforeWf.1 beforeWf.2 rfl rfl rfl run
    exact ⟨written.1,written.2.1,written.2.2,nextWf⟩
end Trading38.Auth
