import Trading38DelegateAllowanceDenied
import Trading38ApprovalHistory
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
/-- Actual ordinary approval histories derive authorization readback independently of LP books. -/
theorem PublicApprovals.authorizationReadback {P : Nat → Nat → Prop} {self : Nat} {initial post : State} {start final : Allowances}
    (history : PublicApprovals P self initial start post final) (sep : AllowanceSeparation P)
    (before : AllowanceBooks P initial start) (auth : AuthorizationHistory start) :
    AllowanceBooks P post final ∧ AuthorizationHistory final := by
  induction history with
  | refl => exact ⟨before,auth⟩
  | approve history owner spender value out ownerFit spenderFit valueFit ordinary seen called ih =>
    obtain ⟨readback,previous⟩ := ih before auth
    have stored := actualApproval _ _ owner self spender value out ownerFit spenderFit valueFit called
    exact ⟨AllowanceBooks.ofStorageEq stored (replacedBooks P _ _ owner spender value sep seen readback valueFit),
      .approve previous owner spender value ordinary valueFit⟩

/-- The current public spending rejection follows from actual ordinary approval histories;
    final physical zero allowance is derived rather than assumed. -/
theorem PublicApprovals.noPositiveLockDebit {P : Nat → Nat → Prop} {self : Nat} {initial post : State} {start final : Allowances}
    (history : PublicApprovals P self initial start post final) (sep : AllowanceSeparation P)
    (before : AllowanceBooks P initial start) (auth : AuthorizationHistory start)
    (caller dst value : Nat) (spenderSeen : P lock caller) (valueFit : value<R) (positive : 0<value) :
    TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transferFrom") (Transfer.callContext caller self) post [.word lock,.word dst,.word value]=
      some (.reverted post lowAllowance) := by
  obtain ⟨readback,authorized⟩ := history.authorizationReadback sep before auth
  have zero := representedLockZero P post final readback authorized.locked caller spenderSeen
  exact publicLockDebitDenied post caller dst value self valueFit positive zero
end Trading38.Allowance
