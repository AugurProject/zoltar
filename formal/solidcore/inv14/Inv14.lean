import Std

namespace Inv14

structure Account where
  balance : Nat
  spent : Nat
  credits : Nat
  locked : Bool

def rights (a : Account) : Nat := a.balance - a.spent + a.credits

def spend (a : Account) (x : Nat) : Option Account :=
  if x ≤ a.credits then some { a with credits := a.credits - x }
  else
    let spent := a.spent + (x - a.credits)
    if spent ≤ a.balance then some { a with spent, credits := 0, locked := true }
    else none

theorem spend_spec {a b : Account} {x : Nat} (valid : a.spent ≤ a.balance)
    (ok : spend a x = some b) :
    rights b + x = rights a ∧ b.spent ≤ b.balance ∧ b.balance = a.balance ∧
    b.credits = a.credits - x ∧ b.spent = a.spent + (x - a.credits) := by
  unfold spend at ok
  split at ok
  · cases ok
    simp [rights] <;> omega
  · dsimp only at ok
    split at ok
    · cases ok
      simp [rights] <;> omega
    · contradiction

def transfer (sender recipient : Account) (x : Nat) : Option (Account × Account) := do
  let sender' ← spend sender x
  return (sender', { recipient with credits := recipient.credits + x })

theorem transfer_spec {a b a' b' : Account} {x : Nat} (valid : a.spent ≤ a.balance)
    (ok : transfer a b x = some (a', b')) :
    rights a' + x = rights a ∧ rights b' = rights b + x ∧
    a'.spent = a.spent + (x - a.credits) ∧ a'.balance = a.balance ∧
    b'.balance = b.balance ∧ b'.spent = b.spent := by
  cases h : spend a x with
  | none => simp [transfer, h] at ok
  | some next =>
    simp [transfer, h] at ok
    obtain ⟨rfl, rfl⟩ := ok
    obtain ⟨total, _, balance, _, spent⟩ := spend_spec valid h
    exact ⟨total, by simp [rights, Nat.add_assoc], spent, balance, rfl, rfl⟩

def wordLimit : Nat := 2 ^ 256

def validAccount (a : Account) : Prop :=
  a.spent ≤ a.balance ∧ (0 < a.spent → a.locked = true)

theorem spend_lock {a b : Account} {x : Nat} (ok : spend a x = some b) :
    b.locked = (a.locked || decide (a.credits < x)) := by
  unfold spend at ok
  split at ok
  · rename_i h
    cases ok
    simp [show ¬ a.credits < x by omega]
  · rename_i h
    dsimp only at ok
    split at ok
    · cases ok
      simp [show a.credits < x by omega]
    · contradiction

/-- Per-key projections of concrete ShareToken writes. A successful sender
debit needs an unlocked source. Credits and recipient ERC1155 increases are
separate writes. Migration can lock an account independently of spending. -/
inductive Writer : Account → Account → Prop where
  | spend (ok : spend a x = some b) : Writer a b
  | credit : Writer a { a with credits := a.credits + x }
  | mintOrReceive : Writer a { a with balance := a.balance + x }
  | burn (bound : x ≤ a.balance - a.spent) :
      Writer a { a with balance := a.balance - x }
  | sendShares (unlocked : a.locked = false) (bound : x ≤ a.balance) :
      Writer a { a with balance := a.balance - x }
  | migrate : Writer a { a with locked := true }

theorem writer_valid {a b : Account} (valid : validAccount a)
    (step : Writer a b) : validAccount b := by
  obtain ⟨floor, lock⟩ := valid
  cases step with
  | spend ok =>
    rename_i x
    obtain ⟨_, bound, _, _, spent⟩ := spend_spec floor ok
    refine ⟨bound, ?_⟩
    rw [spend_lock ok, spent]
    intro positive
    by_cases h : 0 < a.spent
    · simp [lock h]
    · have h' : a.credits < x := by omega
      simp [h']
  | credit => exact ⟨floor, lock⟩
  | mintOrReceive => exact ⟨by dsimp; omega, lock⟩
  | burn bound => exact ⟨by dsimp; omega, lock⟩
  | sendShares unlocked _ =>
    have zero : a.spent = 0 := by
      have notPositive : ¬ 0 < a.spent := by
        intro h
        have conflict := lock h
        simp [unlocked] at conflict
      omega
    exact ⟨by simp [zero], by simp [zero]⟩
  | migrate => exact ⟨floor, by simp⟩

inductive Reachable : Account → Prop where
  | initial : Reachable ⟨0, 0, 0, false⟩
  | write : Reachable a → Writer a b → Reachable b

theorem reachable_valid {a : Account} (trace : Reachable a) : validAccount a := by
  induction trace with
  | initial => simp [validAccount]
  | write _ step ih => exact writer_valid ih step

/-- The sealed book uses its recorded cutoff. An unsealed book uses the fork clock. -/
def liveBook (sealed : Bool) (bookClock forkClock frozenBook supply minimumFinalAfter finalAfter : Nat) :
    Bool :=
  let cutoff := if sealed then bookClock else forkClock
  decide (frozenBook = 0 ∧ supply ≠ 0 ∧
    (cutoff ≤ minimumFinalAfter ∨ finalAfter = 0 ∨ cutoff ≤ finalAfter))

def eligible (canonical backed : Bool) (forkTime : Nat) (live : Bool) : Bool :=
  canonical && backed && decide (forkTime ≠ 0) && live

/-- Includes Solidity's checked subtraction and checked addition. -/
def rightsView (live : Bool) (a : Account) : Option Nat :=
  if !live then some 0
  else if a.spent ≤ a.balance ∧ rights a < wordLimit then some (rights a)
  else none

theorem rights_view {a : Account} (trace : Reachable a)
    (fits : rights a < wordLimit) :
    rightsView true a = some (a.balance - a.spent + a.credits) := by
  change rightsView true a = some (rights a)
  simp [rightsView, (reachable_valid trace).1, fits]

theorem eligible_rights_view {a : Account} (trace : Reachable a)
    {canonical backed live : Bool} {forkTime : Nat}
    (canonicalSource : canonical = true) (poolBacked : backed = true)
    (forked : forkTime ≠ 0) (bookLive : live = true) (fits : rights a < wordLimit) :
    rightsView (eligible canonical backed forkTime live) a =
      some (a.balance - a.spent + a.credits) := by
  have nonzero : decide (forkTime ≠ 0) = true := decide_eq_true forked
  simpa only [eligible, canonicalSource, poolBacked, bookLive,
    nonzero, Bool.true_and] using rights_view trace fits

abbrev Outcome := Fin 3

def tokenId (u : Nat) (outcome : Outcome) : Nat := u * 256 + outcome.val

theorem token_id_injective {u v : Nat} {i j : Outcome}
    (same : tokenId u i = tokenId v j) : u = v ∧ i = j := by
  have hi := i.isLt
  have hj := j.isLt
  unfold tokenId at same
  obtain ⟨hu, hij⟩ : u = v ∧ i.val = j.val := by omega
  exact ⟨hu, Fin.ext hij⟩

def outcomes (invalid yes no : Account) (i : Outcome) : Account :=
  if i = 0 then invalid else if i = 1 then yes else no

structure RecoveryState where
  accounts : Outcome → Account
  childShares : Nat → Outcome → Nat
  materialized : Nat → Outcome → Nat
  recovered : Nat

def childEntitlement (s : RecoveryState) (child : Nat) (i : Outcome) : Nat :=
  (s.accounts i).balance - s.materialized child i

/-- The three IDs are distinct. Failed iterations discard the entire update. -/
def consume (live authority : Bool) (s : RecoveryState) (x : Nat) : Option RecoveryState := do
  if !live || !authority || x == 0 || !(s.recovered + x < wordLimit) then none else
    let invalid ← spend (s.accounts 0) x
    let yes ← spend (s.accounts 1) x
    let no ← spend (s.accounts 2) x
    return { s with accounts := outcomes invalid yes no, recovered := s.recovered + x }

theorem consume_spec {live authority : Bool} {s t : RecoveryState} {x : Nat}
    (trace : ∀ i, Reachable (s.accounts i))
    (ok : consume live authority s x = some t) :
    (∀ i, rights (t.accounts i) = rights (s.accounts i) - x ∧
      rights (t.accounts i) + x = rights (s.accounts i) ∧
      (t.accounts i).balance = (s.accounts i).balance ∧ Reachable (t.accounts i)) ∧
    t.childShares = s.childShares ∧ t.materialized = s.materialized ∧
    (∀ child i, childEntitlement t child i = childEntitlement s child i) ∧
    t.recovered = s.recovered + x := by
  unfold consume at ok
  split at ok
  · contradiction
  cases h0 : spend (s.accounts 0) x with
  | none => simp [h0] at ok
  | some a =>
    cases h1 : spend (s.accounts 1) x with
    | none => simp [h0, h1] at ok
    | some b =>
      cases h2 : spend (s.accounts 2) x with
      | none => simp [h0, h1, h2] at ok
      | some c =>
        simp [h0, h1, h2] at ok
        subst t
        have steps (i : Outcome) : spend (s.accounts i) x = some (outcomes a b c i) := by
          have h : i = 0 ∨ i = 1 ∨ i = 2 := by
            have hi := i.isLt
            rw [← Fin.val_inj, ← Fin.val_inj, ← Fin.val_inj]
            change i.val = 0 ∨ i.val = 1 ∨ i.val = 2
            omega
          rcases h with rfl | rfl | rfl
          · exact h0
          · exact h1
          · exact h2
        have each (i : Outcome) :=
          spend_spec (reachable_valid (trace i)).1 (steps i)
        refine ⟨?_, rfl, rfl, ?_, rfl⟩
        · intro i
          obtain ⟨decrease, _, balance, _, _⟩ := each i
          exact ⟨(Nat.sub_eq_of_eq_add decrease.symm).symm, decrease, balance, .write (trace i) (.spend (steps i))⟩
        · intro child i
          simp only [childEntitlement, (each i).2.2.1]

theorem consume_live_view {authority : Bool} {s t : RecoveryState} {x : Nat}
    (trace : ∀ i, Reachable (s.accounts i))
    (fits : ∀ i, rights (s.accounts i) < wordLimit)
    (ok : consume true authority s x = some t) (i : Outcome) :
    rightsView true (s.accounts i) = some (rights (s.accounts i)) ∧
    rightsView true (t.accounts i) = some (rights (s.accounts i) - x) := by
  obtain ⟨decrease, _, _, next⟩ := (consume_spec trace ok).1 i
  have withinLimit : rights (t.accounts i) < wordLimit := by
    rw [decrease]
    exact Nat.lt_of_le_of_lt (Nat.sub_le _ _) (fits i)
  exact ⟨rights_view (trace i) (fits i), (rights_view next withinLimit).trans (congrArg some decrease)⟩

/-- Checked recipient credit addition on the nonzero transfer iteration. -/
def transferOutcome (sender recipient : Account) (x : Nat) : Option (Account × Account) :=
  if x = 0 then some (sender, recipient)
  else if recipient.credits + x < wordLimit then transfer sender recipient x
  else none

theorem spend_fields {a b : Account} {x : Nat} (ok : spend a x = some b) :
    b.credits = a.credits - x ∧ b.spent = a.spent + (x - a.credits) ∧
    b.balance = a.balance := by
  unfold spend at ok
  split at ok
  · cases ok
    simp <;> omega
  · dsimp only at ok
    split at ok
    · cases ok
      simp <;> omega
    · contradiction

theorem forwarding_spec {sender middle destination sender' middle' middle'' destination' : Account}
    {received forwarded : Nat} (receipt : 0 < received) (forward : 0 < forwarded)
    (first : transferOutcome sender middle received = some (sender', middle'))
    (second : transferOutcome middle' destination forwarded = some (middle'', destination')) :
    middle'.credits = middle.credits + received ∧ middle'.locked = middle.locked ∧
    middle''.credits = middle.credits + received - forwarded ∧
    middle''.spent = middle.spent + (forwarded - (middle.credits + received)) ∧
    middle''.balance = middle.balance ∧
    middle''.locked = (middle.locked || decide (middle.credits + received < forwarded)) := by
  simp only [transferOutcome, Nat.ne_of_gt receipt, Nat.ne_of_gt forward, ite_false] at first second
  split at first
  · split at second
    · cases hs : spend sender received with
      | none => simp [transfer, hs] at first
      | some initial =>
        simp [transfer, hs] at first
        obtain ⟨rfl, rfl⟩ := first
        cases hf : spend { middle with credits := middle.credits + received } forwarded with
        | none => simp [transfer, hf] at second
        | some next =>
          simp [transfer, hf] at second
          obtain ⟨rfl, rfl⟩ := second
          obtain ⟨credit, spent, balance⟩ := spend_fields hf
          exact ⟨rfl, rfl, credit, spent, balance, spend_lock hf⟩
    · contradiction
  · contradiction

private def mixed : RecoveryState where
  accounts := outcomes ⟨7, 0, 3, false⟩ ⟨5, 1, 1, true⟩ ⟨6, 2, 0, true⟩
  childShares := fun _ _ => 2
  materialized := fun _ _ => 1
  recovered := 4

-- Credit-only, mixed, and source-only iterations in one success.
example : (consume true true mixed 3).map (fun s =>
    (rights (s.accounts 0), rights (s.accounts 1), rights (s.accounts 2),
      s.childShares 28 1, childEntitlement s 28 1, s.recovered)) =
    some (7, 2, 1, 2, 4, 7) := by decide

-- The third iteration fails after the first two have sufficient rights.
example : (consume true true mixed 5).isNone = true := by decide

-- The finalAfter boundary is inclusive and a sealed book uses its own clock.
example : liveBook true 6 8 0 1 4 6 = true := by decide
example : liveBook false 6 8 0 1 4 6 = false := by decide

#print axioms rights_view
#print axioms eligible_rights_view
#print axioms writer_valid
#print axioms reachable_valid
#print axioms token_id_injective
#print axioms spend_spec
#print axioms transfer_spec
#print axioms consume_spec
#print axioms consume_live_view
#print axioms forwarding_spec

end Inv14
