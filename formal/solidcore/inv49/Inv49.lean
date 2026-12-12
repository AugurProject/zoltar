import Inv49Source

namespace Inv49

abbrev Key := Nat × Nat -- (universeId ID, question ID)

structure Question where
  balance : Nat
  sourceGame : Nat
  deadline : Nat
  haircutPaid : Bool

structure ReporterState where
  questions : Key → Question
  -- Earliest checkpoint for that deadline. A checkpoint belongs to a universe.
  checkpoint : Nat → Nat → Option Nat
  -- Winning claim inventory, including local deposits and carried principal.
  claims : Key → Nat → Nat

def visible (question : Question) (universeId : Nat) (checkpoint : Option Nat) : Nat :=
  if question.deadline = 0 then question.balance else
  match checkpoint with
  | none => question.balance
  | some owner => if owner = universeId then question.balance else 0

def readBalance (state : ReporterState) (key : Key) : Nat :=
  let q := state.questions key
  visible q key.1 (state.checkpoint key.1 q.deadline)

-- An append can supply a first checkpoint only in the current universe.
-- An existing ceiling precedes the append and is still the first checkpoint.
def freeze (state : ReporterState) (universeId tick : Nat) (append : Bool) : ReporterState :=
  { state with checkpoint := fun u deadline =>
      match state.checkpoint u deadline with
      | some owner => some owner
      | none => if append = true ∧ u = universeId ∧ deadline < tick then some u else none }

theorem freeze_balance (state : ReporterState) (universeId tick : Nat) (append : Bool)
    (key : Key) : readBalance (freeze state universeId tick append) key = readBalance state key := by
  unfold readBalance freeze visible
  dsimp only
  cases h : state.checkpoint key.1 (state.questions key).deadline with
  | none =>
    by_cases hAppend : append = true ∧ key.1 = universeId ∧ (state.questions key).deadline < tick
    · simp [hAppend]
    · simp [hAppend]
  | some owner => simp

def writeTrigger (state : ReporterState) (key : Key) (threshold divisor : Nat) :
    ReporterState :=
  let q := state.questions key
  let updated := { q with
    balance := Source.funded q.balance threshold - Source.haircut threshold divisor
    haircutPaid := true }
  { state with questions := fun k => if k = key then updated else state.questions k }

def finish (state : ReporterState) (key : Key) (threshold divisor tick : Nat)
    (beforeAppend sealAppend : Bool) : ReporterState :=
  freeze (writeTrigger (freeze state key.1 tick beforeAppend) key threshold divisor)
    key.1 tick sealAppend

theorem successfulAdmission (state : ReporterState) (key : Key)
    (payer threshold divisor tick : Nat) (append sealAppend : Bool)
    (live : (freeze state key.1 tick append).checkpoint key.1 (state.questions key).deadline = none ∨
      (state.questions key).deadline = 0)
    (positive : 0 < (state.questions key).balance) (divisorValid : 0 < divisor) :
    let escrow := readBalance state key
    let final := finish state key threshold divisor tick append sealAppend
    Source.pulls payer escrow threshold =
        (if threshold - escrow = 0 then [] else [(payer, threshold - escrow)]) ∧
    final.claims = state.claims ∧
    readBalance final key = max escrow threshold - threshold / divisor ∧
    (final.questions key).haircutPaid = true ∧
    (∀ other, other ≠ key → readBalance final other = readBalance state other) ∧
    (0 < escrow ∧ 0 < divisor ∧ threshold / divisor ≤ max escrow threshold) := by
  have funded : Source.funded (state.questions key).balance threshold =
      max (state.questions key).balance threshold := by
    unfold Source.funded
    split <;> omega
  have visibleLive (q : Question) (deadline : q.deadline = (state.questions key).deadline) :
      visible q key.1 ((freeze state key.1 tick append).checkpoint key.1 q.deadline) =
        q.balance := by
    rcases live with live | live
    · simp [visible, deadline, live]
    · simp [visible, deadline, live]
  have escrow : readBalance state key = (state.questions key).balance := by
    rw [← freeze_balance state key.1 tick append key]
    exact visibleLive (state.questions key) rfl
  dsimp only
  rw [escrow]
  refine ⟨?_, rfl, ?_, ?_, ?_, ?_⟩
  · unfold Source.pulls
    split <;> split <;> simp_all <;> omega
  · unfold finish
    rw [freeze_balance]
    let updated : Question := { (state.questions key) with
      balance := Source.funded (state.questions key).balance threshold - Source.haircut threshold divisor
      haircutPaid := true }
    simp only [readBalance, writeTrigger, ite_true]
    change visible updated key.1 ((freeze state key.1 tick append).checkpoint key.1 updated.deadline) = _
    rw [visibleLive updated rfl]
    simp [updated, funded, Source.haircut]
  · simp [finish, writeTrigger, freeze]
  · intro other distinct
    calc
      readBalance (finish state key threshold divisor tick append sealAppend) other =
          readBalance (freeze state key.1 tick append) other := by
            unfold finish
            rw [freeze_balance]
            simp [readBalance, writeTrigger, distinct]
      _ = readBalance state other := freeze_balance state key.1 tick append other
  · exact ⟨positive, divisorValid, Nat.le_trans (Nat.div_le_self _ _) (Nat.le_max_right _ _)⟩

-- Sealing tops up migration credit with the post-maturity live inventory.
-- The additional burn is credited one for one, so it causes no further haircut.
theorem seal_credit (threshold divisor live : Nat)
    (covered : threshold - threshold / divisor ≤ live) :
    (threshold - threshold / divisor) + (live - (threshold - threshold / divisor)) = live := by
  omega

end Inv49

#print axioms Inv49.successfulAdmission
#print axioms Inv49.seal_credit
