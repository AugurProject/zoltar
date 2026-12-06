import Lean

set_option autoImplicit false

namespace Inv58

abbrev Address := Nat

structure Escrow where
  account : Address
  sponsor : Address
  collateral : Address
  rep : Address

structure State where
  oracleCredit : Address → Address → Nat
  escrowBalance : Address → Nat

inductive Origin where
  | oracle
  | escrow

structure Transfer where
  origin : Origin
  token : Address
  recipient : Address
  amount : Nat

structure Response where
  oracleSend : Bool
  balanceRead : Bool
  escrowSend : Bool

abbrev Result := Option (State × List Transfer)

def maxWord : Nat := 2 ^ 256 - 1

def released (e : Escrow) (s : State) (token : Address) : Nat :=
  min maxWord (s.oracleCredit e.account token - 1)

def updateSlot (slots : Address → Address → Nat) (account token : Address)
    (value : Nat) : Address → Address → Nat :=
  fun owner asset => if owner = account ∧ asset = token then value else slots owner asset

def sends (origin : Origin) (token recipient : Address) (amount : Nat) : List Transfer :=
  if amount = 0 then [] else [⟨origin, token, recipient, amount⟩]

def delivery (e : Escrow) (s : State) (token recipient : Address) : List Transfer :=
  sends .oracle token recipient (released e s token) ++
  sends .escrow token recipient (s.escrowBalance token)

def post (e : Escrow) (s : State) (token : Address) : State :=
  { oracleCredit := updateSlot s.oracleCredit e.account token
      (s.oracleCredit e.account token - released e s token)
    escrowBalance := fun asset => if asset = token then 0 else s.escrowBalance asset }

abbrev canDeliver (e : Escrow) (s : State) (token recipient : Address)
    (r : Response) : Prop :=
  recipient ≠ 0 ∧ (released e s token = 0 ∨ r.oracleSend = true) ∧
    r.balanceRead = true ∧ (s.escrowBalance token = 0 ∨ r.escrowSend = true)

-- Oracle withdrawal precedes the escrow balance read and optional transfer.
def leg (e : Escrow) (s : State) (token recipient : Address) (r : Response) : Result :=
  if canDeliver e s token recipient r
  then some (post e s token, delivery e s token recipient)
  else none

abbrev authorized (e : Escrow) (caller token recipient : Address) : Prop :=
  (caller = e.sponsor ∨ recipient = e.sponsor) ∧ recipient ≠ e.account ∧
    (token = e.collateral ∨ token = e.rep)

def single (e : Escrow) (s : State) (caller token recipient : Address) (r : Response) : Result :=
  if authorized e caller token recipient then leg e s token recipient r else none

def both (e : Escrow) (s : State) (collateralResponse repResponse : Response) : Result :=
  match leg e s e.collateral e.sponsor collateralResponse with
  | none => none
  | some (middle, first) =>
    match leg e middle e.rep e.sponsor repResponse with
    | none => none
    | some (out, second) => some (out, first ++ second)

def committed (s : State) (result : Result) : State :=
  match result with
  | none => s
  | some (out, _) => out

theorem single_success {e : Escrow} {s out : State} {caller token recipient : Address}
    {r : Response} {trace : List Transfer}
    (h : single e s caller token recipient r = some (out, trace)) :
    authorized e caller token recipient ∧ recipient ≠ 0 ∧
      out = post e s token ∧ trace = delivery e s token recipient := by
  unfold single leg at h
  split at h
  next auth =>
    split at h
    next ok =>
      cases h
      exact ⟨auth, ok.1, rfl, rfl⟩
    next => contradiction
  next => contradiction

theorem trace_destination {e : Escrow} {s : State} {token recipient : Address}
    {send : Transfer} (h : send ∈ delivery e s token recipient) :
    send.token = token ∧ send.recipient = recipient := by
  simp only [delivery, List.mem_append, sends] at h
  rcases h with h | h <;> (split at h <;> simp_all [List.mem_cons])

theorem single_transfer {e : Escrow} {s out : State} {caller token recipient : Address}
    {r : Response} {trace : List Transfer} {send : Transfer}
    (success : single e s caller token recipient r = some (out, trace))
    (sent : send ∈ trace) :
    send.token = token ∧ send.recipient = recipient ∧
      (send.recipient ≠ e.sponsor → caller = e.sponsor) := by
  obtain ⟨auth, _, _, traceEq⟩ := single_success success
  rw [traceEq] at sent
  obtain ⟨asset, dest⟩ := trace_destination sent
  exact ⟨asset, dest, fun different => auth.1.resolve_right (dest ▸ different)⟩

theorem anyone_delivers_to_sponsor (e : Escrow) (s : State) (caller token : Address)
    (r : Response) (supported : token = e.collateral ∨ token = e.rep)
    (distinct : e.sponsor ≠ e.account) :
    single e s caller token e.sponsor r = leg e s token e.sponsor r := by
  simp [single, authorized, distinct, supported]

theorem unauthorized_redirect (e : Escrow) (s : State) (caller token recipient : Address)
    (r : Response) (callerOther : caller ≠ e.sponsor) (recipientOther : recipient ≠ e.sponsor) :
    single e s caller token recipient r = none := by
  simp [single, callerOther, recipientOther]

theorem both_success {e : Escrow} {s out : State} {cr rr : Response} {trace : List Transfer}
    (h : both e s cr rr = some (out, trace)) :
    out = post e (post e s e.collateral) e.rep ∧
    trace = delivery e s e.collateral e.sponsor ++
      delivery e (post e s e.collateral) e.rep e.sponsor := by
  by_cases first : canDeliver e s e.collateral e.sponsor cr
  · by_cases second : canDeliver e (post e s e.collateral) e.rep e.sponsor rr
    · simp only [both, leg, ite_eq_left first, ite_eq_left second, Option.some.injEq, Prod.mk.injEq] at h
      exact ⟨h.1.symm, h.2.symm⟩
    · simp only [both, leg, ite_eq_left first, ite_eq_right second, reduceCtorEq] at h
  · simp only [both, leg, ite_eq_right first, reduceCtorEq] at h

theorem both_transfer {e : Escrow} {s out : State} {cr rr : Response} {trace : List Transfer}
    {send : Transfer} (success : both e s cr rr = some (out, trace)) (sent : send ∈ trace) :
    send.recipient = e.sponsor ∧ (send.token = e.collateral ∨ send.token = e.rep) := by
  rw [(both_success success).2, List.mem_append] at sent
  rcases sent with sent | sent
  · exact ⟨(trace_destination sent).2, Or.inl (trace_destination sent).1⟩
  · exact ⟨(trace_destination sent).2, Or.inr (trace_destination sent).1⟩

theorem post_frame (e : Escrow) (s : State) (token other : Address)
    (different : other ≠ token) :
    (post e s token).oracleCredit e.account other = s.oracleCredit e.account other ∧
    (post e s token).escrowBalance other = s.escrowBalance other := by
  simp [post, updateSlot, different]

theorem single_preserves_other (e : Escrow) (s : State) (caller chosen other recipient : Address)
    (r : Response) (different : other ≠ chosen) :
    (committed s (single e s caller chosen recipient r)).oracleCredit e.account other =
      s.oracleCredit e.account other ∧
    (committed s (single e s caller chosen recipient r)).escrowBalance other =
      s.escrowBalance other := by
  cases h : single e s caller chosen recipient r with
  | none => exact ⟨rfl, rfl⟩
  | some result =>
    obtain ⟨out, trace⟩ := result
    simpa [committed, h, (single_success h).2.2.1] using
      post_frame e s chosen other different

theorem failed_first_leg {e : Escrow} {s : State} {cr rr : Response}
    (failure : leg e s e.collateral e.sponsor cr = none) :
    both e s cr rr = none := by
  simp [both, failure]

theorem failed_second_leg {e : Escrow} {s middle : State} {cr rr : Response}
    {first : List Transfer}
    (firstOk : leg e s e.collateral e.sponsor cr = some (middle, first))
    (failure : leg e middle e.rep e.sponsor rr = none) :
    both e s cr rr = none := by
  simp [both, firstOk, failure]

theorem blocked_oracle_send {e : Escrow} {s : State} {token recipient : Address} {r : Response}
    (positive : released e s token ≠ 0) (blocked : r.oracleSend = false) :
    leg e s token recipient r = none := by
  simp [leg, positive, blocked]

theorem blocked_escrow_send {e : Escrow} {s : State} {token recipient : Address} {r : Response}
    (positive : s.escrowBalance token ≠ 0) (blocked : r.escrowSend = false) :
    leg e s token recipient r = none := by
  simp [leg, positive, blocked]

theorem failed_single_restores {e : Escrow} {s : State} {caller token recipient : Address}
    {r : Response} (failure : leg e s token recipient r = none) :
    committed s (single e s caller token recipient r) = s := by
  simp [single, failure, committed]

theorem independent_after_failed_batch {e : Escrow} {s : State}
    {chosen other : Address} {cr rr r : Response}
    (failed : both e s cr rr = none)
    (auth : authorized e e.sponsor chosen e.sponsor)
    (ready : e.sponsor ≠ 0 ∧ r.oracleSend = true ∧ r.balanceRead = true ∧ r.escrowSend = true)
    (different : other ≠ chosen) :
    ∀ caller, single e (committed s (both e s cr rr)) caller chosen e.sponsor r =
      some (post e s chosen, delivery e s chosen e.sponsor) ∧
      (post e s chosen).oracleCredit e.account other = s.oracleCredit e.account other ∧
      (post e s chosen).escrowBalance other = s.escrowBalance other := by
  intro caller
  refine ⟨?_, post_frame e s chosen other different⟩
  simp [failed, committed, anyone_delivers_to_sponsor e s caller chosen r auth.2.2 auth.2.1,
    leg, ready.1, ready.2.1, ready.2.2.1, ready.2.2.2]

theorem max_withdrawal (e : Escrow) (s : State) (token : Address)
    (word : s.oracleCredit e.account token ≤ maxWord) :
    released e s token = s.oracleCredit e.account token - 1 ∧
      (post e s token).oracleCredit e.account token = min 1 (s.oracleCredit e.account token) ∧
      (post e s token).escrowBalance token = 0 := by
  have cap : s.oracleCredit e.account token - 1 ≤ maxWord := by omega
  have full : released e s token = s.oracleCredit e.account token - 1 :=
    Nat.min_eq_right cap
  refine ⟨full, ?_⟩
  simp [post, updateSlot, full]
  omega

-- Account 7 is another escrow. Both REP transfers increase its external
-- balance under exact delivery; the withdrawing escrow retains its collateral.
example :
    let e : Escrow := ⟨1, 2, 3, 4⟩
    let s : State := ⟨fun _ _ => 6, fun _ => 8⟩
    match single e s 2 4 7 ⟨true, true, true⟩ with
    | none => False
    | some (out, trace) =>
      (trace.filter (fun t => t.recipient == 7 && t.token == 4)).map Transfer.amount = [5, 8] ∧
      out.escrowBalance 3 = 8 ∧ out.oracleCredit 1 3 = 6 := by exact ⟨rfl, rfl, rfl⟩

#print axioms single_success
#print axioms single_transfer
#print axioms anyone_delivers_to_sponsor
#print axioms unauthorized_redirect
#print axioms both_transfer
#print axioms single_preserves_other
#print axioms failed_first_leg
#print axioms failed_second_leg
#print axioms blocked_oracle_send
#print axioms blocked_escrow_send
#print axioms failed_single_restores
#print axioms independent_after_failed_batch
#print axioms max_withdrawal

end Inv58
