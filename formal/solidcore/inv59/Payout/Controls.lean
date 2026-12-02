import Proof

namespace Inv59.Payout

private def custody : Custody := ⟨1, 2⟩
private def original : State :=
  ⟨fun _ => 17, fun _ => 13, fun _ => 11, fun _ => 5, 23,
    fun _ => 7, fun key => key.2, fun key => key.2 + 100,
    fun key => if key = (3, 104) then 3 else 19⟩

private def accept : Deliver := fun _ => some ()
private def reject : Deliver := fun _ => none

-- Both funding legs can succeed before the owner transfer refuses.
example : (fundLedger accept accept custody 3 (clearedEntitlement 3 4 original)).isSome = true := rfl
example : claimEarnings accept accept reject custody 3 4 5 original = none := rfl
example :
    let rolledBack := committed original (claimEarnings accept accept reject custody 3 4 5 original)
    rolledBack.1.owners (3, 4) = 7 ∧ rolledBack.1.leafFees (3, 104) = 3 ∧
    rolledBack.2 = [] := ⟨rfl, rfl, rfl⟩

-- Acceptance of the final send alone cannot compensate for rejected funding,
-- and an invalid recipient cannot claim even when every transfer would succeed.
example : claimEarnings accept reject accept custody 3 4 5 original = none := rfl
example : claimEarnings accept accept accept custody 3 4 3 original = none := rfl
example : claimEarnings accept accept accept custody 3 4 0 original = none := rfl

example :
    let restored := (committed original (claimEarnings accept accept reject custody 3 4 5 original)).1
    let first := committed restored (claimEarnings accept accept accept custody 3 4 5 restored)
    first.1.owners (3, 4) = 0 ∧ first.1.owners (3, 6) = 7 ∧
    first.1.leafFees (3, 104) = 0 ∧ first.1.leafFees (3, 106) = 19 ∧
    first.1.leafFees (8, 104) = 19 ∧
    first.2 = [⟨1, 2, 23⟩, ⟨2, 3, 17⟩, ⟨3, 5, 10⟩] ∧
    (claimEarnings accept accept accept custody 3 4 5 first.1).map Prod.snd = some [] :=
  ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩

private def ledgerLocal : State :=
  {original with localService := fun _ => 0}

-- A refusal rolls back the same fee slots with zero pendingServiceCash.
-- The retry can pay the owner even when both funding calls would refuse.
example :
    let failed := claimEarnings reject reject reject custody 3 4 5 ledgerLocal
    let restored := committed ledgerLocal failed
    let retry := committed restored.1 (claimEarnings reject reject accept custody 3 4 5 restored.1)
    failed = none ∧ restored = (ledgerLocal, []) ∧
    retry.2 = [⟨3, 5, 10⟩] ∧ retry.1.owners (3, 4) = 0 ∧ retry.1.leafFees (3, 104) = 0 :=
  ⟨rfl, rfl, rfl, rfl, rfl⟩

-- Omit the selected leaf write while clearing the owner slot and paying the full claim.
-- The same leaf is then payable a second time.
example :
    let first := committed ledgerLocal (do
      let (fees, _) := claimPositionFees 3 4 ledgerLocal
      let amount ← checkedAdd (ledgerLocal.owners (3, 4)) fees
      sendCollateral reject reject accept custody 3 5 amount (clearOwner 3 4 ledgerLocal))
    first.2 = [⟨3, 5, 10⟩] ∧
    (claimEarnings accept accept accept custody 3 4 5 first.1).map Prod.snd =
      some [⟨3, 5, 3⟩] := ⟨rfl, rfl⟩

-- An owner without a position collects only stored fees and leaves the index untouched.
example :
    let noPosition := {ledgerLocal with positionOf := fun _ => 0}
    let paid := committed noPosition (claimEarnings reject reject accept custody 3 4 5 noPosition)
    paid.2 = [⟨3, 5, 7⟩] ∧ paid.1.leafFees = noPosition.leafFees := ⟨rfl, rfl⟩

private def serviceTrace : List Payment :=
  (committed original (flushServiceBurn accept accept custody 9 original)).2

private def localTrace : List Payment :=
  (committed original (flushLocalBurn accept accept accept custody 3 original)).2

example : serviceTrace = [⟨1, 2, 23⟩, ⟨2, burnAddress, 13⟩] := rfl
example : localTrace = [⟨1, 2, 23⟩, ⟨2, 3, 17⟩, ⟨3, burnAddress, 11⟩] := rfl

-- Reject truncated or reordered custody traces and altered final transfers.
example : serviceTrace ≠ [⟨2, burnAddress, 13⟩] := by decide
example : localTrace ≠ [⟨2, 3, 17⟩, ⟨1, 2, 23⟩, ⟨3, burnAddress, 11⟩] := by decide
example : localTrace.getLast? ≠ some ⟨2, burnAddress, 11⟩ := by decide
example : localTrace.getLast? ≠ some ⟨3, 5, 11⟩ := by decide
example : localTrace.getLast? ≠ some ⟨3, burnAddress, 17⟩ := by decide

example :
    (committed original (flushLocalBurn reject reject accept custody 3
      {original with localService := fun _ => 0})).2 = [⟨3, burnAddress, 11⟩] := rfl
example :
    (committed original (flushServiceBurn reject accept custody 9
      {original with settlementFees := 0})).2 = [⟨2, burnAddress, 13⟩] := rfl

end Inv59.Payout
