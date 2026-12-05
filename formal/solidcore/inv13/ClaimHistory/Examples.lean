import Execution

namespace Inv13ClaimHistory

open Inv13Finite

private def source : Source 2 where
  sourceId := 9
  book := 3
  key i := 41 + i.val
  distinct h := Fin.ext (Nat.add_left_cancel h)
  snapshot := ⟨1, 2, fun _ => 1, fun _ => 2, by decide, fun _ => by simp⟩

private def attempt (questionId shares caller payout : Nat) (funded : Bool) : Attempt :=
  { call := ⟨9, questionId, shares, caller⟩
    timestamp := 10
    deadline := 10
    fork := ⟨3, 2, 2, funded, if funded then 1 else 0, true⟩
    question := ⟨3, questionId, 1, 2, 0, 7, 0, 7⟩
    consumed := true
    transfer := ⟨20, 20 + payout, 1, 1 - payout, true⟩
    committed := true }

private def failed : Attempt :=
  { attempt 42 2 103 1 true with committed := false }

private def splitHistory :=
  [attempt 41 1 101 0 false, failed, attempt 41 1 102 0 true, attempt 42 2 103 1 true]

private def reordered :=
  [attempt 42 2 103 0 false, attempt 41 2 102 1 true]

private def result (attempts : List Attempt) :
    Option (List (Nat × Nat) × List (Nat × Nat) × (Nat × Nat) × Nat × Nat) :=
  (history source attempts).map fun (receipts, final) =>
    (receipts.map fun (r : Receipt 2) => (source.key r.claim.question, r.claim.shares),
      receipts.map Receipt.callerCredit,
      (final.recovered 0, final.recovered 1), final.recoveredUnits, final.paid)

example : result splitHistory =
    some ([(41, 1), (41, 1), (42, 2)], [(101, 0), (102, 0), (103, 1)], (2, 2), 2, 1) ∧
    result reordered =
      some ([(42, 2), (41, 2)], [(103, 0), (102, 1)], (2, 2), 2, 1) := by constructor <;> decide

private def finalSplitAttempt := attempt 42 2 103 1 true

private def forgedRecipientCredit : Attempt :=
  { finalSplitAttempt with
    transfer := { finalSplitAttempt.transfer with
      recipientAfter := finalSplitAttempt.transfer.recipientBefore } }

-- Undercredit the recipient by one while preserving the exact sender debit.
example :
    forgedRecipientCredit.transfer.senderAfter + 1 = forgedRecipientCredit.transfer.senderBefore ∧
    checkedSend 1 finalSplitAttempt.transfer = some 1 ∧
    checkedSend 1 forgedRecipientCredit.transfer = none ∧
    result [attempt 41 2 102 0 false, finalSplitAttempt] =
      some ([(41, 2), (42, 2)], [(102, 0), (103, 1)], (2, 2), 2, 1) ∧
    (result [attempt 41 2 102 0 false, forgedRecipientCredit]).isNone := by decide

-- Stale selector operands and an excessive claim fail the committed replay.
example :
    (result [{ attempt 41 1 101 0 false with
      question := ⟨3, 42, 1, 2, 0, 7, 0, 7⟩ }]).isNone ∧
    (result [attempt 41 3 101 0 false]).isNone := by decide

end Inv13ClaimHistory
