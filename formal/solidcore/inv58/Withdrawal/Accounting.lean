import Inv58

set_option autoImplicit false

namespace Inv58.Withdrawal

structure Accounts where
  holder : Address → Address → Nat
  balances : Address → Address → Nat -- token, then account

def view (e : Escrow) (s : Accounts) : State :=
  ⟨s.holder, fun token => s.balances token e.account⟩

def debit (e : Escrow) (s : Accounts) (token : Address) : Accounts :=
  let remaining := s.holder e.account token - released e (view e s) token
  { s with holder := updateSlot s.holder e.account token remaining }

-- Each write uses the called token's balance map. The destination read
-- follows the source write, which also handles a transfer to the oracle itself.
def move (s : Accounts) (token sender recipient : Address) (amount : Nat) : Accounts :=
  let debited := updateSlot s.balances token sender (s.balances token sender - amount)
  { s with balances := updateSlot debited token recipient (debited token recipient + amount) }

abbrev Frame := Except Accounts Accounts

def send (s : Accounts) (token sender recipient : Address) (amount : Nat)
    (accepted : Bool) : Frame :=
  if amount = 0 then .ok s
  else if accepted && decide (amount ≤ s.balances token sender) &&
      decide (sender = recipient ∨ s.balances token recipient + amount ≤ maxWord) then
    .ok (move s token sender recipient amount)
  else .error s

def runLeg (e : Escrow) (oracle : Address) (s : Accounts) (token recipient : Address)
    (r : Response) : Frame :=
  if recipient = 0 then .error s else
  match send (debit e s token) token oracle recipient
    (released e (view e s) token) r.oracleSend with
  | .error pending => .error pending
  | .ok afterOracle =>
    if r.balanceRead then
      send afterOracle token e.account recipient (afterOracle.balances token e.account) r.escrowSend
    else .error afterOracle

def runSingle (e : Escrow) (oracle : Address) (s : Accounts)
    (caller token recipient : Address) (r : Response) : Frame :=
  if authorized e caller token recipient then runLeg e oracle s token recipient r else .error s

def runBoth (e : Escrow) (oracle : Address) (s : Accounts) (cr rr : Response) : Frame := do
  let middle ← runLeg e oracle s e.collateral e.sponsor cr
  runLeg e oracle middle e.rep e.sponsor rr

def atomic (initial : Accounts) (result : Frame) : Accounts :=
  match result with
  | .error _ => initial
  | .ok final => final

theorem send_success {s out : Accounts} {token sender recipient amount : Nat} {ok : Bool}
    (h : send s token sender recipient amount ok = .ok out) :
    out = move s token sender recipient amount := by
  unfold send at h
  split at h
  next zero =>
    subst amount
    cases h
    cases s
    simp only [move, Nat.sub_zero, Nat.add_zero, Accounts.mk.injEq, true_and]
    funext asset owner
    unfold updateSlot
    by_cases t : asset = token <;> by_cases d : owner = recipient <;>
      by_cases f : owner = sender <;> simp_all
  next =>
    split at h
    next => cases h; rfl
    next => contradiction

theorem leg_success {e : Escrow} {oracle token recipient : Address} {s out : Accounts}
    {r : Response} (h : runLeg e oracle s token recipient r = .ok out) :
    recipient ≠ 0 ∧
    ∃ middle, send (debit e s token) token oracle recipient
        (released e (view e s) token) r.oracleSend = .ok middle ∧
      send middle token e.account recipient (middle.balances token e.account) r.escrowSend = .ok out := by
  by_cases dest : recipient = 0
  · simp [runLeg, dest] at h
  · cases step : send (debit e s token) token oracle recipient
        (released e (view e s) token) r.oracleSend with
    | error pending => simp [runLeg, dest, step] at h
    | ok middle =>
      cases read : r.balanceRead
      · simp [runLeg, dest, step, read] at h
      · exact ⟨dest, middle, rfl, by simpa [runLeg, dest, step, read] using h⟩

def paid (e : Escrow) (oracle : Address) (s : Accounts) (token recipient : Address) : Nat :=
  (if recipient = oracle then 0 else released e (view e s) token) + s.balances token e.account

def Accounting (e : Escrow) (oracle : Address) (s out : Accounts) (token recipient : Address) : Prop :=
  out.holder e.account token = min 1 (s.holder e.account token) ∧
  out.balances token e.account = 0 ∧
  out.balances token recipient = s.balances token recipient + paid e oracle s token recipient ∧
  (∀ owner asset, owner ≠ e.account ∨ asset ≠ token → out.holder owner asset = s.holder owner asset) ∧
  (∀ asset owner, asset ≠ token ∨ (owner ≠ oracle ∧ owner ≠ e.account ∧ owner ≠ recipient) →
    out.balances asset owner = s.balances asset owner)

theorem leg_accounting {e : Escrow} {oracle token recipient : Address} {s out : Accounts}
    {r : Response} (h : runLeg e oracle s token recipient r = .ok out)
    (separate : oracle ≠ e.account) (outside : recipient ≠ e.account)
    (word : s.holder e.account token ≤ maxWord) :
    Accounting e oracle s out token recipient := by
  obtain ⟨_, middle, first, second⟩ := leg_success h
  have funded : released e (view e s) token ≤ s.balances token oracle := by
    unfold send at first
    split at first
    next zero => simp [zero]
    next =>
      split at first
      next accepted =>
        simp only [Bool.and_eq_true, decide_eq_true_eq] at accepted
        exact accepted.1.2
      next => contradiction
  have credit := (max_withdrawal e (view e s) token word).2.1
  change (debit e s token).holder e.account token = _ at credit
  rw [send_success second, send_success first]
  refine ⟨credit, ?_, ?_, ?_, ?_⟩
  · simp [move, updateSlot, Ne.symm outside, Ne.symm separate]
  · by_cases alias : recipient = oracle
    · subst recipient
      simp [move, debit, updateSlot, paid, separate, Ne.symm separate, Nat.sub_add_cancel funded]
    · simp [move, debit, updateSlot, paid, outside, alias, Ne.symm outside, Ne.symm separate,
        Nat.add_assoc]
  · intro owner asset frame
    rcases frame with different | different <;> simp [move, debit, updateSlot, different]
  · intro asset owner frame
    rcases frame with different | ⟨oracleOther, escrowOther, recipientOther⟩
    · simp [move, debit, updateSlot, different]
    · simp [move, debit, updateSlot, oracleOther, escrowOther, recipientOther]

theorem single_accounting {e : Escrow} {oracle caller token recipient : Address}
    {s out : Accounts} {r : Response} (h : runSingle e oracle s caller token recipient r = .ok out)
    (separate : oracle ≠ e.account) (word : s.holder e.account token ≤ maxWord) :
    authorized e caller token recipient ∧
      (recipient ≠ e.sponsor → caller = e.sponsor) ∧ Accounting e oracle s out token recipient := by
  unfold runSingle at h
  split at h
  next auth => exact ⟨auth, auth.1.resolve_right, leg_accounting h separate auth.2.1 word⟩
  next => contradiction

theorem both_accounting {e : Escrow} {oracle : Address} {s out : Accounts} {cr rr : Response}
    (h : runBoth e oracle s cr rr = .ok out)
    (separate : oracle ≠ e.account) (outside : e.sponsor ≠ e.account)
    (distinct : e.rep ≠ e.collateral)
    (cw : s.holder e.account e.collateral ≤ maxWord) (rw : s.holder e.account e.rep ≤ maxWord) :
    ∃ middle, Accounting e oracle s middle e.collateral e.sponsor ∧
      Accounting e oracle middle out e.rep e.sponsor ∧
      out.holder e.account e.collateral = min 1 (s.holder e.account e.collateral) ∧
      out.holder e.account e.rep = min 1 (s.holder e.account e.rep) ∧
      out.balances e.collateral e.account = 0 ∧ out.balances e.rep e.account = 0 ∧
      out.balances e.collateral e.sponsor = s.balances e.collateral e.sponsor + paid e oracle s e.collateral e.sponsor ∧
      out.balances e.rep e.sponsor = s.balances e.rep e.sponsor + paid e oracle s e.rep e.sponsor := by
  cases first : runLeg e oracle s e.collateral e.sponsor cr with
  | error pending => simp [runBoth, first, bind, Except.bind] at h
  | ok middle =>
    have c := leg_accounting first separate outside cw
    have oldRep := c.2.2.2.1 e.account e.rep (.inr distinct)
    have oldRepBalance := fun owner => c.2.2.2.2 e.rep owner (.inl distinct)
    have r := leg_accounting (by simpa [runBoth, first, bind, Except.bind] using h :
      runLeg e oracle middle e.rep e.sponsor rr = .ok out) separate outside (oldRep ▸ rw)
    refine ⟨middle, c, r, ?_, r.1.trans (congrArg (min 1) oldRep), ?_, r.2.1, ?_, ?_⟩
    · exact (r.2.2.2.1 _ _ (.inr (Ne.symm distinct))).trans c.1
    · exact (r.2.2.2.2 _ _ (.inl (Ne.symm distinct))).trans c.2.1
    · exact (r.2.2.2.2 _ _ (.inl (Ne.symm distinct))).trans c.2.2.1
    · simpa only [paid, released, view, oldRep, oldRepBalance] using r.2.2.1

theorem rejected_oracle {e : Escrow} {oracle token recipient : Address} {s : Accounts}
    {r : Response} (dest : recipient ≠ 0) (positive : released e (view e s) token ≠ 0)
    (blocked : r.oracleSend = false) :
    runLeg e oracle s token recipient r = .error (debit e s token) := by
  simp [runLeg, dest, send, positive, blocked]

theorem rejected_residual {e : Escrow} {oracle token recipient : Address} {s middle : Accounts}
    {r : Response} (dest : recipient ≠ 0)
    (first : send (debit e s token) token oracle recipient (released e (view e s) token)
      r.oracleSend = .ok middle)
    (read : r.balanceRead = true) (positive : middle.balances token e.account ≠ 0)
    (blocked : r.escrowSend = false) :
    runLeg e oracle s token recipient r = .error middle := by
  simp only [runLeg, ite_eq_right dest, first, read, ite_true]
  simp [send, positive, blocked]

theorem single_rollback {e : Escrow} {oracle caller token recipient : Address} {s pending : Accounts}
    {r : Response} (failure : runLeg e oracle s token recipient r = .error pending) :
    atomic s (runSingle e oracle s caller token recipient r) = s := by
  unfold runSingle
  split
  · rw [failure]
    rfl
  · rfl

theorem batch_rollback {e : Escrow} {oracle : Address} {s middle pending : Accounts} {cr rr : Response}
    (failure : runLeg e oracle s e.collateral e.sponsor cr = .error pending ∨
      (runLeg e oracle s e.collateral e.sponsor cr = .ok middle ∧
        runLeg e oracle middle e.rep e.sponsor rr = .error pending)) :
    atomic s (runBoth e oracle s cr rr) = s := by
  rcases failure with first | ⟨first, second⟩
  · simp [runBoth, first, bind, Except.bind, atomic]
  · simp [runBoth, first, second, bind, Except.bind, atomic]

theorem sponsor_delivery_after_failed_batch {e : Escrow} {oracle chosen other : Address}
    {s middle pending out : Accounts} {cr rr r : Response}
    (failure : runLeg e oracle s e.collateral e.sponsor cr = .error pending ∨
      (runLeg e oracle s e.collateral e.sponsor cr = .ok middle ∧
        runLeg e oracle middle e.rep e.sponsor rr = .error pending))
    (supported : chosen = e.collateral ∨ chosen = e.rep)
    (ready : runLeg e oracle s chosen e.sponsor r = .ok out)
    (separate : oracle ≠ e.account) (outside : e.sponsor ≠ e.account)
    (word : s.holder e.account chosen ≤ maxWord) (different : other ≠ chosen) :
    ∀ caller, runSingle e oracle (atomic s (runBoth e oracle s cr rr)) caller chosen e.sponsor r = .ok out ∧
      Accounting e oracle s out chosen e.sponsor ∧
      out.holder e.account other = s.holder e.account other ∧
      ∀ account, out.balances other account = s.balances other account := by
  intro caller
  have auth : authorized e caller chosen e.sponsor := ⟨.inr rfl, outside, supported⟩
  have account := leg_accounting ready separate outside word
  refine ⟨?_, account, account.2.2.2.1 _ _ (.inr different), ?_⟩
  · rw [batch_rollback failure]
    simpa only [runSingle, ite_eq_left auth] using ready
  · intro owner
    exact account.2.2.2.2 _ _ (.inl different)

private def escrow : Escrow := ⟨1, 2, 3, 4⟩
private def funded : Accounts :=
  ⟨fun owner token => if owner = 1 then (if token = 3 then 6 else 11) else 19,
    fun token owner =>
      if owner = 1 then (if token = 3 then 2 else 4)
      else if owner = 9 then 100
      else if owner = 7 then 13
      else 23⟩

private def ready : Response := ⟨true, true, true⟩
private def blocked : Response := ⟨true, true, false⟩

-- The sponsor redirects REP to account 7. Other token and recipient keys retain
-- their previous values, and the recipient's own oracle slot is untouched.
example :
    match runSingle escrow 9 funded 2 4 7 ready with
    | .error _ => False
    | .ok out =>
      out.holder 1 4 = 1 ∧ out.holder 7 4 = 19 ∧ out.holder 1 3 = 6 ∧
      out.balances 4 7 = 27 ∧ out.balances 4 2 = 23 ∧
      out.balances 3 7 = 13 ∧ out.balances 4 1 = 0 ∧ out.balances 4 9 = 90 := by
  exact ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩

example :
    match runBoth escrow 9 funded ready ready with
    | .error _ => False
    | .ok out =>
      out.holder 1 3 = 1 ∧ out.holder 1 4 = 1 ∧
      out.balances 3 2 = 30 ∧ out.balances 4 2 = 37 := by
  exact ⟨rfl, rfl, rfl, rfl⟩

-- A rejected REP residual send occurs after the collateral leg completed and
-- the oracle moved REP. Rollback restores both maps before independent delivery.
example :
    (match runBoth escrow 9 funded ready blocked with
      | .error pending =>
        pending.holder 1 3 = 1 ∧ pending.holder 1 4 = 1 ∧
        pending.balances 3 2 = 30 ∧ pending.balances 4 2 = 33
      | .ok _ => False) ∧
    atomic funded (runBoth escrow 9 funded ready blocked) = funded ∧
    (match runSingle escrow 9 (atomic funded (runBoth escrow 9 funded ready blocked)) 17 3 2 ready with
      | .error _ => False
      | .ok out =>
        out.balances 3 2 = 30 ∧ out.holder 1 4 = 11 ∧ out.balances 4 1 = 4 ∧
        out.balances 4 2 = 23) := by
  exact ⟨⟨rfl, rfl, rfl, rfl⟩, rfl, ⟨rfl, rfl, rfl, rfl⟩⟩

example :
    (match runSingle escrow 9 funded 2 4 7 ⟨false, true, true⟩ with
      | .error pending => pending.holder 1 4 = 1 ∧ pending.balances 4 7 = 13
      | .ok _ => False) ∧
    atomic funded (runSingle escrow 9 funded 2 4 7 ⟨false, true, true⟩) = funded := by
  exact ⟨⟨rfl, rfl⟩, rfl⟩

example : runSingle escrow 9 funded 17 4 7 ready = .error funded := rfl

#print axioms single_accounting
#print axioms both_accounting
#print axioms rejected_oracle
#print axioms rejected_residual
#print axioms single_rollback
#print axioms batch_rollback
#print axioms sponsor_delivery_after_failed_batch

end Inv58.Withdrawal
