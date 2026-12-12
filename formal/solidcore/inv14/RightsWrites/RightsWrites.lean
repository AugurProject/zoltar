import Inv14

namespace Inv14.RightsWrites

abbrev Address := Fin (2 ^ 160)
abbrev Universe := Fin (2 ^ 248)
abbrev Key := Nat × Address
abbrev CounterKey := Universe × Address

def key (u : Universe) (i : Outcome) (holder : Address) : Key :=
  (tokenId u.val i, holder)

theorem key_packing (u : Universe) (i : Outcome) (holder : Address) :
    (key u i holder).1 = (u.val <<< 8) ||| i.val ∧
    (key u i holder).1 < wordLimit := by
  have outcomeBound : i.val < 2 ^ 8 := by have := i.isLt; omega
  have universeBound := u.isLt
  constructor
  · simpa only [key, tokenId, Nat.shiftLeft_eq] using
      (Nat.shiftLeft_add_eq_or_of_lt outcomeBound u.val)
  · change u.val * 256 + i.val < 2 ^ 256
    omega

theorem key_eq {u v : Universe} {i j : Outcome} {a b : Address}
    (h : key u i a = key v j b) : u = v ∧ i = j ∧ a = b := by
  obtain ⟨uv, ij⟩ := token_id_injective (congrArg Prod.fst h)
  exact ⟨Fin.ext uv, ij, congrArg Prod.snd h⟩

structure Storage where
  balances : Key → Nat
  sourceAccounts : Key → Nat × Nat × Bool
  migrated : Key → Universe → Nat
  recovered : CounterKey → Nat

def readAccount (s : Storage) (k : Key) : Account :=
  ⟨s.balances k, (s.sourceAccounts k).2.1, (s.sourceAccounts k).1, (s.sourceAccounts k).2.2⟩

def replace [DecidableEq α] (f : α → β) (k : α) (v : β) : α → β :=
  fun j => if j = k then v else f j

inductive Write where
  | credits (key : Key) (value : Nat)
  | spent (key : Key) (value : Nat)
  | lock (key : Key)
  | counter (key : CounterKey) (value : Nat)
  deriving DecidableEq

def applyWrite (s : Storage) : Write → Storage
  | .credits k v => { s with
      sourceAccounts :=
        replace s.sourceAccounts k (v, (s.sourceAccounts k).2) }
  | .spent k v => { s with
      sourceAccounts :=
        replace s.sourceAccounts k ((s.sourceAccounts k).1, v, (s.sourceAccounts k).2.2) }
  | .lock k => { s with
      sourceAccounts :=
        replace s.sourceAccounts k ((s.sourceAccounts k).1, (s.sourceAccounts k).2.1, true) }
  | .counter k v => { s with recovered := replace s.recovered k v }

def commit (s : Storage) (writes : List Write) : Storage :=
  writes.foldl applyWrite s

theorem commit_frame (s : Storage) (writes : List Write) :
    (commit s writes).balances = s.balances ∧ (commit s writes).migrated = s.migrated := by
  induction writes generalizing s with
  | nil => exact ⟨rfl, rfl⟩
  | cons w tail ih =>
      change (commit (applyWrite s w) tail).balances = s.balances ∧
        (commit (applyWrite s w) tail).migrated = s.migrated
      obtain ⟨balance, migration⟩ := ih (applyWrite s w)
      cases w <;> exact ⟨balance, migration⟩

/-- Journal of successful writes in the private helper, in statement order. -/
def debit (s : Storage) (k : Key) (x : Nat) : Option (List Write) :=
  let a := readAccount s k
  if x ≤ a.credits then some [.credits k (a.credits - x)]
  else
    let spent := a.spent + (x - a.credits)
    if spent ≤ a.balance then some [.credits k 0, .spent k spent, .lock k]
    else none

theorem debit_effect {s : Storage} {k : Key} {x : Nat} {ws : List Write}
    (ok : debit s k x = some ws) :
    spend (readAccount s k) x = some (readAccount (commit s ws) k) ∧
    (∀ j, j ≠ k → readAccount (commit s ws) j = readAccount s j) ∧
    (commit s ws).recovered = s.recovered := by
  simp only [debit] at ok
  split at ok
  · cases ok
    rename_i enough
    refine ⟨?_, ?_, rfl⟩
    · simp only [spend, ite_eq_left enough]
      simp [commit, applyWrite, readAccount, replace]
    · intro j other
      simp [commit, applyWrite, readAccount, replace, other]
  · rename_i short
    split at ok
    · cases ok
      rename_i bound
      refine ⟨?_, ?_, rfl⟩
      · simp only [spend, ite_eq_right short, ite_eq_left bound]
        simp [commit, applyWrite, readAccount, replace]
      · intro j other
        simp [commit, applyWrite, readAccount, replace, other]
    · contradiction

def project (s : Storage) (u : Universe) (holder : Address) : RecoveryState where
  accounts i := readAccount s (key u i holder)
  childShares child i :=
    if h : child < 2 ^ 248 then s.balances (key ⟨child, h⟩ i holder) else 0
  materialized child i :=
    if h : child < 2 ^ 248 then s.migrated (key u i holder) ⟨child, h⟩ else 0
  recovered := s.recovered (u, holder)

/-- The three debits run on successive stores. The counter write follows all three. -/
def consumeWrites (live authority : Bool) (s : Storage) (u : Universe)
    (holder : Address) (x : Nat) : Option (List Write) := do
  if !live || !authority || x == 0 then none else
    let invalid ← debit s (key u 0 holder) x
    let s0 := commit s invalid
    let yes ← debit s0 (key u 1 holder) x
    let s1 := commit s0 yes
    let no ← debit s1 (key u 2 holder) x
    let s2 := commit s1 no
    let total := s2.recovered (u, holder) + x
    if total < wordLimit then
      return invalid ++ yes ++ no ++ [.counter (u, holder) total]
    else none

theorem consume_refines {live authority : Bool} {s : Storage} {u : Universe}
    {holder : Address} {x : Nat} {ws : List Write}
    (ok : consumeWrites live authority s u holder x = some ws) :
    consume live authority (project s u holder) x = some (project (commit s ws) u holder) := by
  unfold consumeWrites at ok
  split at ok
  · contradiction
  rename_i guards
  cases h0 : debit s (key u 0 holder) x with
  | none => simp [h0] at ok
  | some invalid =>
    cases h1 : debit (commit s invalid) (key u 1 holder) x with
    | none => simp [h0, h1] at ok
    | some yes =>
      cases h2 : debit (commit (commit s invalid) yes) (key u 2 holder) x with
      | none => simp [h0, h1, h2] at ok
      | some no =>
        obtain ⟨step0, frame0, counter0⟩ := debit_effect h0
        obtain ⟨step1, frame1, counter1⟩ := debit_effect h1
        obtain ⟨step2, frame2, counter2⟩ := debit_effect h2
        have distinct (i j : Outcome) (h : i ≠ j) : key u i holder ≠ key u j holder :=
          fun eq => h (key_eq eq).2.1
        simp only [h0, h1, h2, Option.bind_some, bind, counter2, counter1, counter0] at ok
        split at ok
        · rename_i fits
          simp only [pure, Option.some.injEq] at ok
          subst ws
          rw [frame0 _ (distinct 1 0 (by decide))] at step1
          rw [frame1 _ (distinct 2 1 (by decide)), frame0 _ (distinct 2 0 (by decide))] at step2
          have guard : (!live || !authority || x == 0 || !(decide (s.recovered (u, holder) + x < wordLimit))) = false := by
            simp [fits, Bool.eq_false_iff.mpr guards]
          simp only [consume, project, step0, step1, step2, Option.bind_some, bind, pure]
          split
          · rename_i blocked
            exact absurd blocked (by rw [Bool.not_eq_true]; exact guard)
          simp only [Option.some.injEq, commit, List.foldl_append]
          have frame := commit_frame s (invalid ++ yes ++ no)
          simp only [commit, List.foldl_append] at frame
          congr 1
          · funext i
            have hi : i = 0 ∨ i = 1 ∨ i = 2 := by
              have := i.isLt
              rw [← Fin.val_inj, ← Fin.val_inj, ← Fin.val_inj]
              change i.val = 0 ∨ i.val = 1 ∨ i.val = 2
              omega
            rcases hi with rfl | rfl | rfl
            · simpa [outcomes, applyWrite] using!
                (frame2 _ (distinct 0 2 (by decide))).trans (frame1 _ (distinct 0 1 (by decide))) |>.symm
            · simpa [outcomes, applyWrite] using! (frame2 _ (distinct 1 2 (by decide))).symm
            · rfl
          · simp [applyWrite, frame.1]
          · simp [applyWrite, frame.2]
          · simp [applyWrite, replace]
        · contradiction

def liveRightsView (s : Storage) (u : Universe) (i : Outcome) (holder : Address) : Option Nat :=
  if holder = 0 then none else rightsView true (readAccount s (key u i holder))

def migrationAmount (s : Storage) (k : Key) (child : Universe) : Option Nat :=
  if s.migrated k child ≤ s.balances k then some (s.balances k - s.migrated k child) else none

example (s : Storage) (u : Universe) (i : Outcome) : liveRightsView s u i 0 = none := by
  simp [liveRightsView]

theorem consumed_at_keys {s : Storage} {u : Universe} {holder : Address}
    {x : Nat} {ws : List Write}
    (nonzero : holder ≠ 0) (ok : consumeWrites true true s u holder x = some ws)
    (reachable : ∀ i, Reachable (readAccount s (key u i holder)))
    (readable : ∀ i, rights (readAccount s (key u i holder)) < wordLimit) :
    let t := commit s ws;
    (∀ i, liveRightsView s u i holder =
      some (s.balances (key u i holder) - (s.sourceAccounts (key u i holder)).2.1 +
        (s.sourceAccounts (key u i holder)).1)) ∧
    (∀ i, liveRightsView t u i holder =
      some (rights (readAccount s (key u i holder)) - x) ∧
      rights (readAccount t (key u i holder)) + x = rights (readAccount s (key u i holder))) ∧
    t.balances = s.balances ∧ t.migrated = s.migrated ∧
    (∀ (child : Universe) i,
      migrationAmount t (key u i holder) child =
      migrationAmount s (key u i holder) child) ∧
    t.recovered (u, holder) = s.recovered (u, holder) + x := by
  simp only [liveRightsView, ite_eq_right nonzero]
  have refined := consume_refines ok
  have spec := consume_spec reachable refined
  obtain ⟨balances, migrated⟩ := commit_frame s ws
  refine ⟨fun i => (consume_live_view reachable readable refined i).1, fun i => ?_,
    balances, migrated, by simp only [migrationAmount, balances, migrated, implies_true], spec.2.2.2.2⟩
  exact ⟨(consume_live_view reachable readable refined i).2, (spec.1 i).2.1⟩

/-- One transfer iteration, after the entrypoint's eligibility and address guards. -/
def transferWrites (s : Storage) (u : Universe) (i : Outcome)
    (sender recipient : Address) (x : Nat) : Option (List Write) := do
  if x = 0 then return []
  else
    let ws ← debit s (key u i sender) x
    let target := key u i recipient
    let credits := (readAccount (commit s ws) target).credits + x
    if credits < wordLimit then return ws ++ [.credits target credits] else none

theorem transfer_refines {s : Storage} {u : Universe} {i : Outcome}
    {sender recipient : Address} {x : Nat} {ws : List Write}
    (distinct : sender ≠ recipient) (ok : transferWrites s u i sender recipient x = some ws) :
    transferOutcome (readAccount s (key u i sender)) (readAccount s (key u i recipient)) x =
      some (readAccount (commit s ws) (key u i sender),
        readAccount (commit s ws) (key u i recipient)) ∧
    (∀ j, j ≠ key u i sender → j ≠ key u i recipient →
      readAccount (commit s ws) j = readAccount s j) := by
  have separate : key u i sender ≠ key u i recipient := fun eq => distinct (key_eq eq).2.2
  unfold transferWrites at ok
  split at ok
  · rename_i zero
    subst x
    cases ok
    exact ⟨rfl, fun _ _ _ => rfl⟩
  · rename_i nonzero
    cases h : debit s (key u i sender) x with
    | none => simp [h] at ok
    | some debitWrites =>
      obtain ⟨spent, frame, _⟩ := debit_effect h
      have recipientRead := frame _ (Ne.symm separate)
      simp only [h, Option.bind_some, bind, recipientRead] at ok
      split at ok
      · rename_i fits
        simp only [pure, Option.some.injEq] at ok
        subst ws
        refine ⟨?_, ?_⟩
        · simp only [transferOutcome, nonzero, ite_false, fits, ite_true, transfer, spent,
            Option.bind_some, bind, pure]
          simp only [commit, List.foldl_append, List.foldl_cons, List.foldl_nil, applyWrite]
          simp [readAccount, replace, separate]
          simp only [readAccount, Account.mk.injEq, commit] at recipientRead
          exact ⟨recipientRead.1.symm, recipientRead.2.1.symm, recipientRead.2.2.2.symm⟩
        · intro j notSender notRecipient
          simpa [commit, List.foldl_append, applyWrite, readAccount, replace, notRecipient] using
            frame j notSender
      · contradiction

/-- Complete transfer, including zero skips and the final all-zero rejection. -/
def transferAllWrites (live : Bool) (s : Storage) (u : Universe)
    (sender recipient : Address) (amount : Outcome → Nat) : Option (List Write) := do
  if !live || recipient == 0 || recipient == sender then none else
    let invalid ← transferWrites s u 0 sender recipient (amount 0)
    let s0 := commit s invalid
    let yes ← transferWrites s0 u 1 sender recipient (amount 1)
    let s1 := commit s0 yes
    let no ← transferWrites s1 u 2 sender recipient (amount 2)
    if amount 0 == 0 && amount 1 == 0 && amount 2 == 0 then none
    else return invalid ++ yes ++ no

theorem transfer_all_refines {live : Bool} {s : Storage} {u : Universe}
    {sender recipient : Address} {amount : Outcome → Nat} {ws : List Write}
    (ok : transferAllWrites live s u sender recipient amount = some ws) (i : Outcome) :
    transferOutcome (readAccount s (key u i sender)) (readAccount s (key u i recipient)) (amount i) =
      some (readAccount (commit s ws) (key u i sender),
        readAccount (commit s ws) (key u i recipient)) := by
  unfold transferAllWrites at ok
  split at ok
  · contradiction
  rename_i guards
  have distinct : sender ≠ recipient := by
    rintro rfl
    simp at guards
  cases h0 : transferWrites s u 0 sender recipient (amount 0) with
  | none => simp [h0] at ok
  | some invalid =>
    cases h1 : transferWrites (commit s invalid) u 1 sender recipient (amount 1) with
    | none => simp [h0, h1] at ok
    | some yes =>
      cases h2 : transferWrites (commit (commit s invalid) yes) u 2 sender recipient (amount 2) with
      | none => simp [h0, h1, h2] at ok
      | some no =>
        simp only [h0, h1, h2, bind, Option.bind_some] at ok
        split at ok
        · contradiction
        simp only [pure, Option.some.injEq] at ok
        subst ws
        have separate {a b : Outcome} (ne : a ≠ b) (h g : Address) :
            key u a h ≠ key u b g := fun eq => ne (key_eq eq).2.1
        obtain ⟨step0, frame0⟩ := transfer_refines distinct h0
        obtain ⟨step1, frame1⟩ := transfer_refines distinct h1
        obtain ⟨step2, frame2⟩ := transfer_refines distinct h2
        have other {a b : Outcome} (ne : a ≠ b) {before after : Storage}
            (frame : ∀ j, j ≠ key u b sender → j ≠ key u b recipient →
              readAccount after j = readAccount before j) (h : Address) :
            readAccount after (key u a h) = readAccount before (key u a h) :=
          frame _ (separate ne _ _) (separate ne _ _)
        have hi : i = 0 ∨ i = 1 ∨ i = 2 := by
          have := i.isLt
          rw [← Fin.val_inj, ← Fin.val_inj, ← Fin.val_inj]
          change i.val = 0 ∨ i.val = 1 ∨ i.val = 2
          omega
        have append (a b : List Write) (state : Storage) :
            commit state (a ++ b) = commit (commit state a) b := List.foldl_append
        rcases hi with rfl | rfl | rfl
        · simpa only [append, other (show (0 : Outcome) ≠ 2 by decide) frame2,
            other (show (0 : Outcome) ≠ 1 by decide) frame1] using step0
        · simpa only [append, other (show (1 : Outcome) ≠ 2 by decide) frame2,
            other (show (1 : Outcome) ≠ 0 by decide) frame0] using step1
        · simpa only [append, other (show (2 : Outcome) ≠ 1 by decide) frame1,
            other (show (2 : Outcome) ≠ 0 by decide) frame0] using step2

theorem forwarded_at_keys {s : Storage} {u : Universe} {i : Outcome}
    {sender middle destination : Address} {received forwarded : Outcome → Nat}
    {receipt forwarding : List Write}
    (positiveReceipt : 0 < received i) (positiveForward : 0 < forwarded i)
    (first : transferAllWrites true s u sender middle received = some receipt)
    (second : transferAllWrites true (commit s receipt) u middle destination forwarded = some forwarding) :
    let k := key u i middle
    let original := readAccount s k
    let credited := readAccount (commit s receipt) k
    let next := readAccount (commit (commit s receipt) forwarding) k
    credited.credits = original.credits + received i ∧ credited.locked = original.locked ∧
    next.credits = original.credits + received i - forwarded i ∧
    next.spent = original.spent + (forwarded i - (original.credits + received i)) ∧
    next.balance = original.balance ∧
    next.locked = (original.locked || decide (original.credits + received i < forwarded i)) :=
  forwarding_spec positiveReceipt positiveForward (transfer_all_refines first i)
    (transfer_all_refines second i)

private def mixedStorage : Storage where
  balances k := if k = key 7 0 1 then 7 else if k = key 7 1 1 then 5 else 6
  sourceAccounts k :=
    if k = key 7 0 1 then (3, 0, false)
    else if k = key 7 1 1 then (1, 1, true) else (0, 2, true)
  migrated := fun _ _ => 1
  recovered := fun _ => 4

-- Invalid is credit-only, Yes is mixed, and No is source-only.
example : consumeWrites true true mixedStorage 7 1 3 = some
    [.credits (key 7 0 1) 0,
     .credits (key 7 1 1) 0, .spent (key 7 1 1) 3, .lock (key 7 1 1),
     .credits (key 7 2 1) 0, .spent (key 7 2 1) 5, .lock (key 7 2 1),
     .counter (7, 1) 7] := by decide

-- Invalid and Yes can debit five, but No cannot. No journal commits.
example : consumeWrites true true mixedStorage 7 1 5 = none := by decide

-- Counter overflow occurs after all three debits and also commits no journal.
example : consumeWrites true true
    { mixedStorage with recovered := fun _ => wordLimit - 1 } 7 1 3 = none := by decide

-- Credit-only forwarding from an account that also has its own shares.
example : (do
    let received ← transferAllWrites true mixedStorage 7 1 2 (fun i => if i = 0 then 3 else 0)
    transferAllWrites true (commit mixedStorage received) 7 2 3
      (fun i => if i = 0 then 2 else 0)) =
    some [.credits (key 7 0 2) 1, .credits (key 7 0 3) 2] := by decide

#print axioms key_eq
#print axioms key_packing
#print axioms commit_frame
#print axioms debit_effect
#print axioms consume_refines
#print axioms consumed_at_keys
#print axioms transfer_refines
#print axioms transfer_all_refines
#print axioms forwarded_at_keys

end Inv14.RightsWrites
