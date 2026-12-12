/-! INV-59 on main `4e35331bcc`: deferred fee cash.

`check.py` binds every definition below to main's statements: settlement's owed fees
(`SecurityPoolSettlement._collectFees`, `withdrawCapitalFees`, `_payCapitalFees`), the
capital ledger's payout path (`SecurityPoolCapitalState._sendCollateral`), its burn queue
(`_creditEarnings`, `flushBurn`) and owner earnings (`claimEarnings`). A transaction is
atomic: a failed transfer reverts every write of the call. -/

namespace Inv59Main

/-- One collateral transfer. -/
structure Payment where
  recipient : Nat
  amount : Nat
  deriving DecidableEq, Repr

/-- A token transfer attempt: `none` reverts. -/
abbrev Deliver := Payment → Option Unit

def put (f : Nat → Nat) (key value : Nat) : Nat → Nat :=
  fun i => if i = key then value else f i

/-- Settlement custody. `owed u` is the earned fee cash owed to universe `u`'s capital
    ledger. `feeEscrow` is books' uncollected fee cash. `claims` is all claim cash
    (book cash, frozen claims and fork cash), which owed-fee operations never touch. -/
structure Settlement where
  owed : Nat → Nat
  feeEscrow : Nat
  claims : Nat
  custody : Nat

/-- `_collectFees`: Services moves a book's earned fees from its escrow to universe `u`. -/
def collect (s : Settlement) (services caller u fees : Nat) : Option Settlement :=
  if fees = 0 then some s
  else if caller ≠ services ∨ s.feeEscrow < fees then none
  else some { s with feeEscrow := s.feeEscrow - fees, owed := put s.owed u (s.owed u + fees) }

/-- `withdrawCapitalFees(u)` with `_payCapitalFees`: nothing owed is a no-op; otherwise only
    the universe's canonical ledger may withdraw, and it receives exactly what is owed. -/
def withdraw (s : Settlement) (canonical : Nat → Nat) (caller u : Nat) (send : Deliver) :
    Option (Settlement × List Payment) :=
  let amount := s.owed u
  if amount = 0 then some (s, [])
  else if caller ≠ canonical u ∨ s.custody < amount then none
  else do
    send ⟨caller, amount⟩
    pure ({ s with owed := put s.owed u 0, custody := s.custody - amount }, [⟨caller, amount⟩])

/-- Total owed over a list of universes. -/
def owedTotal (f : Nat → Nat) : List Nat → Nat
  | [] => 0
  | u :: us => f u + owedTotal f us

/-- Settlement custody covers its claim cash, its fee escrow and every listed universe's owed fees. -/
def Covers (s : Settlement) (us : List Nat) : Prop :=
  s.claims + s.feeEscrow + owedTotal s.owed us ≤ s.custody

/-- A capital ledger for universe `u` at address `self`. `fees o` is owner `o`'s stored
    earnings; `indexFees` is the cash the commitment index assigned to positions; `pendingBurn`
    is unassigned cash bound for the burn address; `balance` is its collateral. -/
structure Ledger where
  self : Nat
  uni : Nat
  fees : Nat → Nat
  indexFees : Nat
  pendingBurn : Nat
  balance : Nat

/-- `_creditEarnings(e)`: `creditProportionalFees` assigns `e - unassigned` to positions
    and returns `unassigned`, which joins the burn queue. -/
def credit (l : Ledger) (e unassigned : Nat) : Ledger :=
  { l with indexFees := l.indexFees + (e - unassigned), pendingBurn := l.pendingBurn + unassigned }

/-- `_sendCollateral(recipient, amount)`: nothing for zero; otherwise the ledger first
    withdraws its universe's owed fees from settlement, then sends `amount`. -/
def sendCollateral (l : Ledger) (s : Settlement) (canonical : Nat → Nat) (send : Deliver)
    (recipient amount : Nat) : Option (Ledger × Settlement × List Payment) :=
  if amount = 0 then some (l, s, [])
  else do
    let (s', ps) ← withdraw s canonical l.self l.uni send
    let refill := s.owed l.uni
    if l.balance + refill < amount then none
    else do
      send ⟨recipient, amount⟩
      pure ({ l with balance := l.balance + refill - amount }, s', ps ++ [⟨recipient, amount⟩])

/-- The fixed burn address, `Constants.BURN_ADDRESS`. -/
def burnAddress : Nat := 0xDeaDbeefdEAdbeefdEadbEEFdeadbeEFdEaDbeeF

/-- `flushBurn()`: clear the queue, then pay it to the burn address. -/
def flush (l : Ledger) (s : Settlement) (canonical : Nat → Nat) (send : Deliver) :
    Option (Ledger × Settlement × List Payment) :=
  sendCollateral { l with pendingBurn := 0 } s canonical send burnAddress l.pendingBurn

/-- `claimEarnings(recipient)` for owner `o` after settlement: clear the stored earnings,
    then pay them to the owner's chosen recipient. -/
def claim (l : Ledger) (s : Settlement) (canonical : Nat → Nat) (send : Deliver) (o recipient : Nat) :
    Option (Ledger × Settlement × List Payment) :=
  sendCollateral { l with fees := put l.fees o 0 } s canonical send recipient (l.fees o)

/-- A transaction commits its result or, on revert, keeps the state it started from. -/
def committed {α : Type} (before : α) (attempt : Option (α × List Payment)) : α × List Payment :=
  attempt.getD (before, [])

/-! Sentence 1: owed only to the universe's canonical ledger, which alone can withdraw it,
and only when a payout needs cash. -/

theorem collect_owes_universe (s t : Settlement) (services caller u fees v : Nat)
    (ok : collect s services caller u fees = some t) (other : v ≠ u) :
    t.owed v = s.owed v ∧ t.owed u = s.owed u + fees ∧ t.claims = s.claims ∧ t.custody = s.custody := by
  unfold collect at ok
  by_cases zero : fees = 0
  · simp [zero] at ok; subst ok; simp [zero]
  · simp only [zero, ↓reduceIte] at ok
    split at ok
    · cases ok
    · cases ok; simp [put, other]

theorem withdraw_only_canonical (s t : Settlement) (canonical : Nat → Nat) (caller u : Nat)
    (send : Deliver) (ps : List Payment) (ok : withdraw s canonical caller u send = some (t, ps))
    (nonzero : s.owed u ≠ 0) :
    caller = canonical u ∧ ps = [⟨caller, s.owed u⟩] := by
  unfold withdraw at ok
  simp only [nonzero, ↓reduceIte] at ok
  split at ok
  · cases ok
  · rename_i guard
    simp only [not_or, Decidable.not_not] at guard
    cases h : send ⟨caller, s.owed u⟩ <;> simp [h] at ok
    exact ⟨guard.1, ok.2.symm⟩

theorem payout_needs_cash (l : Ledger) (s : Settlement) (canonical : Nat → Nat) (send : Deliver)
    (recipient : Nat) :
    sendCollateral l s canonical send recipient 0 = some (l, s, []) := by
  simp [sendCollateral]

/-! Sentence 2: withdrawing cannot consume another universe's owed fees or claim cash. -/

theorem withdraw_frame (s t : Settlement) (canonical : Nat → Nat) (caller u : Nat) (send : Deliver)
    (ps : List Payment) (ok : withdraw s canonical caller u send = some (t, ps)) :
    (∀ v, v ≠ u → t.owed v = s.owed v) ∧ t.claims = s.claims ∧ t.feeEscrow = s.feeEscrow ∧
      t.owed u = 0 ∧ t.custody + s.owed u = s.custody := by
  unfold withdraw at ok
  by_cases zero : s.owed u = 0
  · simp [zero] at ok; obtain ⟨rfl, -⟩ := ok
    exact ⟨fun _ _ => rfl, rfl, rfl, zero, by simp [zero]⟩
  · simp only [zero, ↓reduceIte] at ok
    split at ok
    · cases ok
    · rename_i guard
      simp only [not_or, Decidable.not_not, Nat.not_lt] at guard
      cases h : send ⟨caller, s.owed u⟩ <;> simp [h] at ok
      obtain ⟨rfl, -⟩ := ok
      refine ⟨fun v hv => by simp [put, hv], rfl, rfl, by simp [put], ?_⟩
      simp only
      omega

private theorem owedTotal_put_zero (f : Nat → Nat) (u : Nat) :
    ∀ us : List Nat, u ∉ us → owedTotal (put f u 0) us = owedTotal f us
  | [] , _ => rfl
  | v :: vs, h => by
    simp only [List.mem_cons, not_or] at h
    simp [owedTotal, put, Ne.symm h.1, owedTotal_put_zero f u vs h.2]

private theorem owedTotal_split (f : Nat → Nat) (u : Nat) :
    ∀ us : List Nat, us.Nodup → u ∈ us → owedTotal f us = f u + owedTotal (put f u 0) us - 0
  | [], _, h => by cases h
  | v :: vs, nd, h => by
    rcases List.nodup_cons.mp nd with ⟨notMem, nd'⟩
    rcases List.mem_cons.mp h with rfl | h'
    · simp [owedTotal, put, owedTotal_put_zero f u vs notMem]
    · have ne : v ≠ u := fun e => notMem (e ▸ h')
      have ih := owedTotal_split f u vs nd' h'
      simp only [owedTotal, put, ne, ↓reduceIte, Nat.sub_zero] at ih ⊢
      omega

/-- A withdrawal leaves claim cash, fee escrow and every other listed universe's owed fees
    fully covered whenever custody covered them before. -/
theorem withdraw_preserves_cover (s t : Settlement) (canonical : Nat → Nat) (caller u : Nat)
    (send : Deliver) (ps : List Payment) (us : List Nat) (nd : us.Nodup) (mem : u ∈ us)
    (ok : withdraw s canonical caller u send = some (t, ps)) (cover : Covers s us) :
    Covers t us := by
  obtain ⟨_, claims, escrow, zeroed, custody⟩ := withdraw_frame s t canonical caller u send ps ok
  have owedT : t.owed = put s.owed u 0 ∨ t = s := by
    unfold withdraw at ok
    by_cases zero : s.owed u = 0
    · simp [zero] at ok; exact .inr ok.1.symm
    · simp only [zero, ↓reduceIte] at ok
      split at ok
      · cases ok
      · cases h : send ⟨caller, s.owed u⟩ <;> simp [h] at ok
        obtain ⟨rfl, -⟩ := ok
        exact .inl rfl
  unfold Covers at cover ⊢
  rcases owedT with eq | rfl
  · have split := owedTotal_split s.owed u us nd mem
    rw [eq, claims, escrow]
    omega
  · exact cover

/-! Sentence 3: deferred capital cash has an owner or a fixed burn destination. -/

theorem credit_split (l : Ledger) (e unassigned : Nat) (bound : unassigned ≤ e) :
    (credit l e unassigned).indexFees + (credit l e unassigned).pendingBurn =
      l.indexFees + l.pendingBurn + e := by
  simp [credit]; omega

/-- Every payment of a payout goes to the ledger (its settlement refill) or to the payout's
    recipient. -/
theorem send_recipients (l l' : Ledger) (s s' : Settlement) (canonical : Nat → Nat) (send : Deliver)
    (recipient amount : Nat) (ps : List Payment)
    (ok : sendCollateral l s canonical send recipient amount = some (l', s', ps)) :
    ∀ p ∈ ps, p.recipient = l.self ∨ (p.recipient = recipient ∧ p.amount = amount) := by
  unfold sendCollateral at ok
  by_cases zero : amount = 0
  · simp [zero] at ok; obtain ⟨-, -, rfl⟩ := ok; simp
  · simp only [zero, ↓reduceIte] at ok
    cases hw : withdraw s canonical l.self l.uni send with
    | none => simp [hw] at ok
    | some r =>
      obtain ⟨s1, ws⟩ := r
      simp only [hw, Option.bind_eq_bind, Option.bind_some] at ok
      have refill : ∀ p ∈ ws, p.recipient = l.self := by
        intro p hp
        by_cases owed : s.owed l.uni = 0
        · unfold withdraw at hw; simp [owed] at hw; obtain ⟨-, rfl⟩ := hw; simp at hp
        · obtain ⟨-, rfl⟩ := withdraw_only_canonical s s1 canonical l.self l.uni send ws hw owed
          simp at hp; simp [hp]
      split at ok
      · cases ok
      · cases h : send ⟨recipient, amount⟩ <;> simp [h] at ok
        obtain ⟨-, -, rfl⟩ := ok
        intro p hp
        rcases List.mem_append.mp hp with hp | hp
        · exact .inl (refill p hp)
        · simp at hp; exact .inr ⟨by rw [hp], by rw [hp]⟩

/-! Sentence 4: flushing a pending burn pays only the burn address. -/

theorem flush_pays_burn (l l' : Ledger) (s s' : Settlement) (canonical : Nat → Nat) (send : Deliver)
    (ps : List Payment) (ok : flush l s canonical send = some (l', s', ps)) :
    l'.pendingBurn = 0 ∧
      ∀ p ∈ ps, p.recipient = l.self ∨ (p.recipient = burnAddress ∧ p.amount = l.pendingBurn) := by
  unfold flush at ok
  refine ⟨?_, send_recipients { l with pendingBurn := 0 } l' s s' canonical send burnAddress l.pendingBurn ps ok⟩
  unfold sendCollateral at ok
  split at ok
  · simp at ok; rw [← ok.1]
  · cases hw : withdraw s canonical l.self l.uni send with
    | none => simp [hw] at ok
    | some r =>
      simp only [hw, Option.bind_eq_bind, Option.bind_some] at ok
      split at ok
      · cases ok
      · cases h : send ⟨burnAddress, l.pendingBurn⟩ <;> simp [h] at ok
        rw [← ok.1]

/-! Sentence 5: if delivery reverts, the pending amount remains, and a flush or claim after
delivery resumes pays it. -/

theorem flush_revert_keeps_pending (l : Ledger) (s : Settlement) (canonical : Nat → Nat)
    (send : Deliver) (refused : send ⟨burnAddress, l.pendingBurn⟩ = none) (pending : l.pendingBurn ≠ 0) :
    committed (l, s) ((flush l s canonical send).map fun r => ((r.1, r.2.1), r.2.2)) = ((l, s), []) := by
  unfold flush sendCollateral
  simp only [pending, ↓reduceIte]
  cases hw : withdraw s canonical l.self l.uni send with
  | none => simp [committed]
  | some r =>
    simp only [Option.bind_eq_bind, Option.bind_some]
    split
    · simp [committed]
    · simp [refused, committed]

theorem flush_after_resume (l : Ledger) (s : Settlement) (canonical : Nat → Nat) (send : Deliver)
    (pending : l.pendingBurn ≠ 0) (owner : l.self = canonical l.uni)
    (custody : s.owed l.uni ≤ s.custody)
    (funds : l.pendingBurn ≤ l.balance + s.owed l.uni)
    (accepts : ∀ p, send p = some ()) :
    ∃ l' s' ps, flush l s canonical send = some (l', s', ps) ∧ l'.pendingBurn = 0 ∧
      ⟨burnAddress, l.pendingBurn⟩ ∈ ps := by
  have covered : ¬ s.custody < s.owed l.uni := by omega
  by_cases zero : s.owed l.uni = 0
  · have fits : ¬ l.balance < l.pendingBurn := by omega
    simp [flush, sendCollateral, withdraw, pending, zero, fits, accepts]
    exact ⟨_, _, _, ⟨rfl, rfl, rfl⟩, rfl, by simp⟩
  · have fits : ¬ l.balance + s.owed l.uni < l.pendingBurn := by omega
    simp [flush, sendCollateral, withdraw, pending, zero, fits, covered, owner, accepts]
    exact ⟨_, _, _, ⟨rfl, rfl, rfl⟩, rfl, by simp⟩

theorem claim_revert_keeps_earnings (l : Ledger) (s : Settlement) (canonical : Nat → Nat)
    (send : Deliver) (o recipient : Nat) (refused : send ⟨recipient, l.fees o⟩ = none) (earned : l.fees o ≠ 0) :
    committed (l, s) ((claim l s canonical send o recipient).map fun r => ((r.1, r.2.1), r.2.2)) = ((l, s), []) := by
  unfold claim sendCollateral
  simp only [earned, ↓reduceIte]
  cases hw : withdraw s canonical l.self l.uni send with
  | none => simp [committed]
  | some r =>
    simp only [Option.bind_eq_bind, Option.bind_some]
    split
    · simp [committed]
    · simp [refused, committed]

#print axioms collect_owes_universe
#print axioms withdraw_only_canonical
#print axioms payout_needs_cash
#print axioms withdraw_frame
#print axioms withdraw_preserves_cover
#print axioms credit_split
#print axioms send_recipients
#print axioms flush_pays_burn
#print axioms flush_revert_keeps_pending
#print axioms flush_after_resume
#print axioms claim_revert_keeps_earnings

end Inv59Main
