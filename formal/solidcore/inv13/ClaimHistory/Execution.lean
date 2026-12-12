import PublicRecovery

namespace Inv13ClaimHistory

open Inv13Finite

/-- Raw source keys remain separate from the finite coordinates used in the
    published sum. Each coordinate represents one eligible sealed-book row. -/
structure Source (n : Nat) where
  sourceId : Nat
  book : Nat
  key : Fin n → Nat
  distinct : ∀ {i j}, key i = key j → i = j
  snapshot : Snapshot n

structure Call where
  source : Nat
  questionId : Nat
  shares : Nat
  caller : Nat
deriving DecidableEq

/-- Read at the resolved settlement book and question ID. -/
structure QuestionRead where
  book : Nat
  questionId : Nat
  units : Nat
  supply : Nat
  frozenBook : Nat
  cutoff : Nat
  minimumFinalAfter : Nat
  finalAfter : Nat
deriving DecidableEq

def QuestionRead.live (q : QuestionRead) : Prop :=
  q.frozenBook = 0 ∧ q.supply ≠ 0 ∧
    (q.cutoff ≤ q.minimumFinalAfter ∨ q.finalAfter = 0 ∨ q.cutoff ≤ q.finalAfter)

instance (q : QuestionRead) : Decidable q.live := by
  unfold QuestionRead.live
  infer_instance

/-- Observations at Collateral.send, sampled around its transfer. -/
structure Transfer where
  recipientBefore : Nat
  recipientAfter : Nat
  senderBefore : Nat
  senderAfter : Nat
  success : Bool

def checkedSend (amount : Nat) (transfer : Transfer) : Option Nat :=
  if amount = 0 then some 0
  else if transfer.success = true ∧
      transfer.recipientBefore + amount < wordLimit ∧
      transfer.senderAfter + amount < wordLimit ∧
      transfer.recipientAfter = transfer.recipientBefore + amount ∧
      transfer.senderAfter + amount = transfer.senderBefore then
    some (transfer.recipientAfter - transfer.recipientBefore)
  else none

theorem checkedSend_amount {amount paid : Nat} {transfer : Transfer}
    (success : checkedSend amount transfer = some paid) : paid = amount := by
  unfold checkedSend at success
  split at success
  · simp_all
  · split at success
    next congruent =>
      rw [← Option.some.inj success, congruent.2.2.2.1, Nat.add_sub_cancel_left]
    · contradiction

/-- Source basket read after _freeze, before _recoveryQuestion. -/
structure ForkRead where
  cash : Nat
  assigned : Nat
  total : Nat
  recoveryFunded : Bool
  storedNeutral : Nat
  withdrawalSucceeded : Bool

def ForkRead.neutral (f : ForkRead) : Option Nat :=
  if f.recoveryFunded then some f.storedNeutral
  else if f.assigned ≤ f.cash then
    let amount := f.cash - f.assigned
    if amount = 0 ∨ f.withdrawalSucceeded then some amount else none
  else none

/-- A call and observations from its external boundaries. If the enclosing
    transaction reverts, its local writes and transfer do not enter history. -/
structure Attempt where
  call : Call
  timestamp : Nat
  deadline : Nat
  fork : ForkRead
  question : QuestionRead
  consumed : Bool
  transfer : Transfer
  committed : Bool

def selected {n : Nat} (s : Source n) (id : Nat) : Option (Fin n) :=
  (List.finRange n).find? fun i => s.key i == id

theorem selected_key {n : Nat} {s : Source n} {id : Nat} {i : Fin n}
    (found : selected s id = some i) : s.key i = id :=
  Nat.eq_of_beq_eq_true (List.find?_some (p := fun i => s.key i == id) found)

theorem selected_at_key {n : Nat} (s : Source n) (i : Fin n) :
    selected s (s.key i) = some i := by
  cases h : selected s (s.key i) with
  | none =>
    exact absurd (Nat.beq_refl (s.key i)) (List.find?_eq_none.mp h i (List.mem_finRange i))
  | some j => exact congrArg some (s.distinct (selected_key h))

/-- Checked local fragment of _recordRecovery, in the positive-total domain. -/
def record {n : Nat} (neutral total : Nat) (a : Ledger n) (q : QuestionRead) (c : Claim n) :
    Option (Ledger n × Nat) := do
  let before := a.recovered c.question
  let after := before + c.shares
  if after ≥ wordLimit ∨ after > q.supply then none else
    let units ← checkedDelta q.units before after q.supply
    let next := a.recoveredUnits + units
    if next ≥ wordLimit then none else
      let cash ← checkedDelta neutral a.recoveredUnits next total
      some (⟨bump a.recovered c, next, a.paid⟩, cash)

structure Receipt (n : Nat) where
  claim : Claim n
  caller : Nat
  credit : Nat

def Receipt.callerCredit {n : Nat} (r : Receipt n) : Nat × Nat :=
  (r.caller, r.credit)

/-- The selected coordinate and shares are outputs of the call projection.
    The paid field credits the observed transfer, separately from funding. -/
def execute {n : Nat} (s : Source n) (a : Ledger n) (e : Attempt) :
    Option (Receipt n × Ledger n) := do
  if e.call.source ≠ s.sourceId ∨ e.timestamp < e.deadline ∨
      e.committed = false then none else
    let neutral ← e.fork.neutral
    let i ← selected s e.call.questionId
    let q := e.question
    if neutral ≠ s.snapshot.neutral ∨ e.fork.total ≠ s.snapshot.total ∨
        q.book ≠ s.book ∨ q.questionId ≠ e.call.questionId ∨
        q.units ≠ s.snapshot.units i ∨ q.supply ≠ s.snapshot.supply i ∨
        ¬q.live ∨ e.call.shares = 0 ∨ e.consumed = false then none else
      let c : Claim n := ⟨i, e.call.shares⟩
      let (recorded, cash) ← record neutral e.fork.total a q c
      let paid ← checkedSend cash e.transfer
      some (⟨c, e.call.caller, paid⟩, { recorded with paid := a.paid + paid })

theorem execute_observed {n : Nat} {s : Source n} {a b : Ledger n} {e : Attempt}
    {r : Receipt n} (success : execute s a e = some (r, b)) :
    (s.key r.claim.question, r.claim.shares, r.caller) =
      (e.call.questionId, e.call.shares, e.call.caller) ∧
    ObservedClaim s.snapshot a r.claim b r.credit ∧
    (r.credit = 0 ∨ r.credit = e.transfer.recipientAfter - e.transfer.recipientBefore) := by
  unfold execute at success
  split at success
  · contradiction
  · cases hn : e.fork.neutral with
    | none => simp [hn] at success
    | some neutral =>
      simp only [hn, Bind.bind, Option.bind] at success
      cases h : selected s e.call.questionId with
      | none => simp [h] at success
      | some i =>
        simp only [h] at success
        split at success
        · contradiction
        next valid =>
          simp only [not_or, Decidable.not_not] at valid
          obtain ⟨neutralEq, totalEq, _, _, unitsEq, supplyEq, _, _, _⟩ := valid
          by_cases cap : a.recovered i + e.call.shares ≥ wordLimit ∨
              a.recovered i + e.call.shares > e.question.supply
          · simp [record, cap] at success
          · cases hu : checkedDelta e.question.units (a.recovered i)
                (a.recovered i + e.call.shares) e.question.supply with
            | none => simp [record, cap, hu, Bind.bind, Option.bind] at success
            | some units =>
              by_cases fit : a.recoveredUnits + units ≥ wordLimit
              · simp [record, cap, hu, fit, Bind.bind, Option.bind] at success
              · cases hc : checkedDelta neutral a.recoveredUnits
                    (a.recoveredUnits + units) e.fork.total with
                | none => simp [record, cap, hu, fit, hc, Bind.bind, Option.bind] at success
                | some cash =>
                  cases hp : checkedSend cash e.transfer with
                  | none => simp [record, cap, hu, fit, hc, hp, Bind.bind, Option.bind] at success
                  | some transferred =>
                    simp [record, cap, hu, fit, hc, hp, Bind.bind, Option.bind] at success
                    obtain ⟨rfl, rfl⟩ := success
                    refine ⟨by simp [selected_key h], ⟨fun _ => rfl, ?_, ?_, rfl⟩, ?_⟩
                    · exact ⟨units, by simpa [unitsEq, supplyEq] using hu, rfl⟩
                    · simpa [neutralEq, totalEq, checkedSend_amount hp] using hc
                    · unfold checkedSend at hp
                      split at hp
                      · exact Or.inl (Option.some.inj hp).symm
                      · split at hp
                        · exact Or.inr (Option.some.inj hp).symm
                        · contradiction

def inScope {n : Nat} (s : Source n) (e : Attempt) : Bool :=
  e.call.source == s.sourceId && e.committed

/-- An inconsistent observation of a committed source call fails the replay.
    Reverted calls and calls to other source universes do not supply claims. -/
def replay {n : Nat} (s : Source n) (a : Ledger n) :
    List Attempt → Option (List (Receipt n) × Ledger n)
  | [] => some ([], a)
  | e :: rest =>
    if inScope s e then do
      let (receipt, b) ← execute s a e
      let (receipts, final) ← replay s b rest
      some (receipt :: receipts, final)
    else replay s a rest

theorem replay_observed {n : Nat} (s : Source n) (a final : Ledger n)
    (attempts : List Attempt) (receipts : List (Receipt n))
    (success : replay s a attempts = some (receipts, final)) :
    ObservedRun s.snapshot a (receipts.map Receipt.claim) final ∧
    receipts.map (fun r => (s.key r.claim.question, r.claim.shares, r.caller)) =
      (attempts.filter (inScope s)).map (fun e => (e.call.questionId, e.call.shares, e.call.caller)) ∧
    receipts.map Receipt.callerCredit =
      (receipts.zip (attempts.filter (inScope s))).map (fun (r, e) =>
        (e.call.caller, if r.credit = 0 then 0
          else e.transfer.recipientAfter - e.transfer.recipientBefore)) ∧
    final.paid = a.paid + (receipts.map (Prod.snd ∘ Receipt.callerCredit)).sum := by
  induction attempts generalizing a receipts final with
  | nil =>
    simp [replay] at success
    obtain ⟨rfl, rfl⟩ := success
    exact ⟨.nil a, rfl, rfl, by simp⟩
  | cons e rest ih =>
    cases included : inScope s e with
    | false =>
      simp [replay, included] at success
      simpa [included] using ih a final receipts success
    | true =>
      simp [replay, included] at success
      cases executed : execute s a e with
      | none => simp [executed] at success
      | some step =>
        obtain ⟨r, b⟩ := step
        cases continued : replay s b rest with
        | none => simp [executed, continued] at success
        | some result =>
          obtain ⟨tail, last⟩ := result
          simp [executed, continued] at success
          obtain ⟨rfl, rfl⟩ := success
          obtain ⟨inputs, observed, credit⟩ := execute_observed executed
          obtain ⟨trace, tailInputs, tailCredits, total⟩ := ih b last tail continued
          refine ⟨.cons observed trace, by simp [included, inputs, tailInputs], ?_, ?_⟩
          · have headCredit : r.credit =
                if r.credit = 0 then 0 else e.transfer.recipientAfter - e.transfer.recipientBefore := by
              split
              · assumption
              · exact credit.resolve_left (by assumption)
            have caller : r.caller = e.call.caller :=
              congrArg (fun input : Nat × Nat × Nat => input.2.2) inputs
            simp [included, ← headCredit, ← tailCredits, Receipt.callerCredit, caller]
          · simpa [Receipt.callerCredit, observed.paid, Nat.add_assoc] using total

def history {n : Nat} (s : Source n) (attempts : List Attempt) :=
  replay s (initial n) attempts

theorem catalogue_of_history {n : Nat} (s : Source n) (attempts : List Attempt)
    (receipts : List (Receipt n)) (final : Ledger n)
    (success : history s attempts = some (receipts, final)) :
    (∀ i, final.recovered i = sharesOf i (receipts.map Receipt.claim)) ∧ Tracks s.snapshot final := by
  have observed := (replay_observed s _ _ attempts receipts success).1
  constructor
  · intro i
    rw [observed_run s.snapshot _ _ _ observed]
    exact final_shares s.snapshot _ i
  · exact observed_catalogue s.snapshot _ _ observed

theorem split_or_reorder {n : Nat} (s : Source n) (left right : List Attempt)
    (leftReceipts rightReceipts : List (Receipt n)) (a b : Ledger n)
    (leftOK : history s left = some (leftReceipts, a))
    (rightOK : history s right = some (rightReceipts, b))
    (same : ∀ i, sharesOf i (leftReceipts.map Receipt.claim) = sharesOf i (rightReceipts.map Receipt.claim)) :
    a.recoveredUnits = b.recoveredUnits ∧ a.paid = b.paid :=
  observed_order_and_split s.snapshot _ _ _ _
    (replay_observed s _ _ left _ leftOK).1 (replay_observed s _ _ right _ rightOK).1 same

theorem same_recovered_vector {n : Nat} (s : Source n) (left right : List Attempt)
    (leftReceipts rightReceipts : List (Receipt n)) (a b : Ledger n)
    (leftOK : history s left = some (leftReceipts, a))
    (rightOK : history s right = some (rightReceipts, b))
    (same : ∀ i, a.recovered i = b.recovered i) :
    a.recoveredUnits = b.recoveredUnits ∧ a.paid = b.paid :=
  observed_equal_vectors s.snapshot a b (leftReceipts.map Receipt.claim) (rightReceipts.map Receipt.claim)
    (replay_observed s _ _ left _ leftOK).1 (replay_observed s _ _ right _ rightOK).1 same

#print axioms execute_observed
#print axioms replay_observed
#print axioms catalogue_of_history
#print axioms split_or_reorder
#print axioms same_recovered_vector

end Inv13ClaimHistory
