import Std
import Inv46Source

namespace Inv46

structure Target where
  numerator : Nat
  denominator : Nat

structure Book where
  units : Nat
  cash : Nat
  carry : Nat
  target : Target

def ceilDiv (a d : Nat) : Nat := (a + (d - 1)) / d

def required (u : Nat) (t : Target) (r : Nat) : Nat :=
  ceilDiv (ceilDiv (u * t.numerator) t.denominator + r) scale

def Book.requiredCash (b : Book) : Nat := required b.units b.target b.carry
def Book.funded (b : Book) : Prop := b.requiredCash ≤ b.cash
def Book.runoff (b : Book) : Prop := b.cash < b.requiredCash

def root : Book := ⟨0, 0, 0, ⟨rootNumerator, rootDenominator⟩⟩

def Book.childTarget (b : Book) : Target :=
  if b.units ≠ 0 ∧ b.requiredCash ≤ b.cash then
    ⟨b.cash * scale, b.units⟩
  else b.target

def Book.requiredForkCash (b : Book) : Nat := required b.units b.childTarget 0

def Book.child (b : Book) (funding : Nat) : Book :=
  ⟨b.units, funding, 0, b.childTarget⟩

def Book.topUp (b : Book) (delta : Nat) : Book := { b with cash := b.cash + delta }

theorem scale_pos : 0 < scale := by decide

theorem ceilDiv_le {a d k : Nat} (hd : 0 < d) :
    ceilDiv a d ≤ k ↔ a ≤ k * d := by
  rw [ceilDiv, ← Nat.lt_succ_iff, Nat.div_lt_iff_lt_mul hd, Nat.succ_mul]
  omega

theorem ceilDiv_multiple (k : Nat) {d : Nat} (hd : 0 < d) :
    ceilDiv (k * d) d = k := by
  apply Nat.le_antisymm
  · exact (ceilDiv_le hd).2 (Nat.le_refl _)
  · apply Nat.le_of_not_gt
    intro h
    have := (ceilDiv_le hd).1 (Nat.le_refl (ceilDiv (k * d) d))
    have := Nat.mul_lt_mul_of_pos_right h hd
    omega

-- Rounding inequalities used to justify the mint and release projections.
theorem ceil_mint_credit (added net units : Nat) (hu : 0 < units) :
    added * net ≤ ceilDiv (added * net) units * units :=
  (ceilDiv_le hu).1 (Nat.le_refl _)

theorem floor_release_debit (removed net units : Nat) :
    (removed * net / units) * units ≤ removed * net :=
  Nat.div_mul_le_self _ _

theorem raw_release_debit (removed net units : Nat) :
    ((removed * net / units) / scale * scale) * units ≤ removed * net :=
  Nat.le_trans (Nat.mul_le_mul_right units (Nat.div_mul_le_self _ _))
    (floor_release_debit removed net units)

-- Fee escrow moves whole raw cash and stores the residual scaled carry.
theorem carry_decomposition (raw carry : Nat) (fits : carry ≤ raw * scale) :
    (raw - carry / scale) * scale - carry % scale + carry = raw * scale := by
  have quotient : carry / scale ≤ raw := by
    apply Nat.le_of_lt_succ
    rw [Nat.div_lt_iff_lt_mul scale_pos, Nat.succ_mul]
    have := scale_pos
    omega
  have split := Nat.div_add_mod carry scale
  rw [Nat.mul_comm scale] at split
  have cash := congrArg (· * scale) (Nat.sub_add_cancel quotient)
  dsimp only at cash
  rw [Nat.add_mul] at cash
  omega

theorem funded_iff {b : Book} (hd : 0 < b.target.denominator) :
    b.funded ↔ b.carry ≤ b.cash * scale ∧
      b.units * b.target.numerator ≤ (b.cash * scale - b.carry) * b.target.denominator := by
  unfold Book.funded Book.requiredCash required
  rw [ceilDiv_le scale_pos]
  constructor
  · intro h
    refine ⟨by omega, (ceilDiv_le hd).1 ?_⟩
    omega
  · rintro ⟨hr, h⟩
    have := (ceilDiv_le hd).2 h
    omega

def Book.valid (b : Book) : Prop :=
  0 < b.target.denominator ∧ (b.carry = 0 ∨ b.funded)

theorem snapshot_threshold {b : Book} (hu : 0 < b.units) (hf : b.funded) :
    b.requiredForkCash = b.cash := by
  have guard : b.units ≠ 0 ∧ b.requiredCash ≤ b.cash := ⟨Nat.ne_of_gt hu, hf⟩
  unfold Book.requiredForkCash Book.childTarget
  rw [if_pos guard]
  simp only [required, Nat.add_zero]
  rw [Nat.mul_comm b.units _, ceilDiv_multiple _ hu, ceilDiv_multiple _ scale_pos]

theorem inherit_target {b : Book} (hr : b.runoff) : b.childTarget = b.target := by
  exact if_neg (fun h => Nat.not_le_of_lt hr h.2)

theorem runoff_carry_zero {b : Book} (hv : b.valid) (hr : b.runoff) :
    b.carry = 0 :=
  hv.2.resolve_right (Nat.not_le_of_lt hr)

theorem runoff_fork {b : Book} (hv : b.valid) (hr : b.runoff) (cash : Nat) :
    b.requiredForkCash = b.requiredCash ∧
      (b.child cash).requiredCash = b.requiredCash ∧
      (b.child cash).target = b.target ∧ (b.child cash).units = b.units := by
  simp [Book.requiredForkCash, Book.requiredCash, Book.child, inherit_target hr,
    runoff_carry_zero hv hr]

-- The book projection of successful source operations before the fixed-units interval.
-- A funded mint credits net cash at least proportionate to added units.
-- A funded fee or partial release debits net cash at most proportionate to removed units.
-- Amount is the scaled net change; raw cash and carry are taken from the post-state.
inductive HistoryStep : Book → Book → Prop where
  | frame (b : Book) : HistoryStep b b
  | fork {b : Book} (cash : Nat) (h : cash ≤ b.requiredForkCash) :
      HistoryStep b (b.child cash)
  | topUp (b : Book) (delta : Nat) :
      HistoryStep b (b.topUp delta)
  | reset (b : Book) : HistoryStep b root
  | zeroCarry {b next : Book} (ht : next.target = b.target) (hr : next.carry = 0) :
      HistoryStep b next
  | fundedMint {b next : Book} (added amount : Nat) (hu : 0 < b.units)
      (hf : b.funded) (ht : next.target = b.target)
      (hr : next.carry ≤ next.cash * scale)
      (units : next.units = b.units + added)
      (net : next.cash * scale - next.carry = b.cash * scale - b.carry + amount)
      (credit : added * (b.cash * scale - b.carry) ≤ amount * b.units) :
      HistoryStep b next
  | fundedRelease {b next : Book} (removed amount : Nat) (hu : 0 < b.units)
      (hf : b.funded) (ht : next.target = b.target)
      (hr : next.carry ≤ next.cash * scale)
      (units : b.units = next.units + removed)
      (net : b.cash * scale - b.carry = next.cash * scale - next.carry + amount)
      (debit : amount * b.units ≤ removed * (b.cash * scale - b.carry)) :
      HistoryStep b next

theorem backing_of_index {u v net net' n d : Nat} (hu : 0 < u)
    (hb : u * n ≤ net * d) (hi : v * net ≤ u * net') :
    v * n ≤ net' * d := by
  apply Nat.le_of_mul_le_mul_left _ hu
  calc
    u * (v * n) = v * (u * n) := by ac_rfl
    _ ≤ v * (net * d) := Nat.mul_le_mul_left _ hb
    _ = (v * net) * d := by ac_rfl
    _ ≤ (u * net') * d := Nat.mul_le_mul_right _ hi
    _ = u * (net' * d) := by ac_rfl

theorem history_preserves_valid {b next : Book} (hv : b.valid)
    (step : HistoryStep b next) : next.valid := by
  cases step with
  | frame => exact hv
  | fork cash _ =>
    refine ⟨?_, Or.inl rfl⟩
    simp only [Book.child, Book.childTarget]
    split <;> rename_i h
    · exact Nat.pos_of_ne_zero h.1
    · exact hv.1
  | topUp delta =>
    refine ⟨hv.1, hv.2.imp_right ?_⟩
    intro hf
    exact Nat.le_trans hf (Nat.le_add_right _ delta)
  | reset => exact ⟨by decide, Or.inl rfl⟩
  | zeroCarry ht hr => exact ⟨ht ▸ hv.1, Or.inl hr⟩
  | @fundedMint next added amount hu hf ht hr units net credit =>
    have hd : 0 < next.target.denominator := ht ▸ hv.1
    refine ⟨hd, Or.inr ((funded_iff hd).2 ⟨hr, ?_⟩)⟩
    rw [ht]
    apply backing_of_index hu ((funded_iff hv.1).1 hf).2
    rw [units, net, Nat.add_mul, Nat.mul_add]
    rw [Nat.mul_comm b.units amount]
    exact Nat.add_le_add_left credit _
  | @fundedRelease next removed amount hu hf ht hr units net debit =>
    have hd : 0 < next.target.denominator := ht ▸ hv.1
    refine ⟨hd, Or.inr ((funded_iff hd).2 ⟨hr, ?_⟩)⟩
    rw [ht]
    apply backing_of_index hu ((funded_iff hv.1).1 hf).2
    have left := congrArg (· * (b.cash * scale - b.carry)) units
    have right := congrArg (b.units * ·) net
    dsimp only at left right
    rw [Nat.add_mul] at left
    rw [Nat.mul_add, Nat.mul_comm b.units amount] at right
    omega

inductive Reachable : Book → Prop where
  | origin : Reachable root
  | step {b next : Book} : Reachable b → HistoryStep b next → Reachable next

theorem reachable_valid {b : Book} (h : Reachable b) : b.valid := by
  induction h with
  | origin => exact ⟨by decide, Or.inl rfl⟩
  | step _ op ih => exact history_preserves_valid ih op

-- Successful fixed-liability calls. Seal/clock updates and purely observational
-- operations are frames when they remove no live units. A top-up in this
-- interval cannot exceed the deficit. Child funding is bounded by the fork read.
inductive Step : Book → Book → Prop where
  | frame (b : Book) : Step b b
  | fork {b : Book} (cash : Nat) (ok : cash ≤ b.requiredForkCash) : Step b (b.child cash)
  | topUp {b : Book} (amount : Nat) (ok : b.cash + amount ≤ b.requiredCash) :
      Step b (b.topUp amount)

def AtTarget (u t : Nat) (b : Book) : Prop :=
  b.units = u ∧ b.carry = 0 ∧ b.requiredCash = t ∧ b.cash ≤ t

theorem fork_read_at_target {u t : Nat} {b : Book} (hu : 0 < u)
    (h : AtTarget u t b) : b.requiredForkCash = t := by
  obtain ⟨units, carry, req, cash⟩ := h
  by_cases hf : b.funded
  · rw [snapshot_threshold (units ▸ hu) hf]
    change b.requiredCash ≤ b.cash at hf
    omega
  · have hr : b.runoff := Nat.lt_of_not_ge hf
    rw [← req]
    simp [Book.requiredForkCash, Book.requiredCash, inherit_target hr, carry]

theorem snapshot_start {b : Book} (hu : 0 < b.units) (hf : b.funded)
    {funding : Nat} (cap : funding ≤ b.cash) :
    AtTarget b.units b.cash (b.child funding) :=
  ⟨rfl, rfl, snapshot_threshold hu hf, cap⟩

theorem preserves {u t : Nat} {b next : Book} (hu : 0 < u)
    (before : AtTarget u t b) (op : Step b next) : AtTarget u t next := by
  obtain ⟨units, carry, req, cash⟩ := before
  cases op with
  | frame => exact ⟨units, carry, req, cash⟩
  | topUp amount ok => exact ⟨units, carry, req, req ▸ ok⟩
  | fork funding ok =>
    have read := fork_read_at_target hu ⟨units, carry, req, cash⟩
    exact ⟨units, rfl, read, read ▸ ok⟩

inductive Trace : Book → List Book → Prop where
  | nil (b : Book) : Trace b []
  | next {b c : Book} {rest : List Book} : Step b c → Trace c rest → Trace b (c :: rest)

theorem every_prefix {u t : Nat} {b : Book} {rest : List Book}
    (hu : 0 < u) (before : AtTarget u t b) (h : Trace b rest) :
    ∀ c ∈ b :: rest, AtTarget u t c := by
  induction h with
  | nil => simpa
  | next op _ ih =>
    intro c hc
    rcases List.mem_cons.mp hc with rfl | hc
    · exact before
    · exact ih (preserves hu before op) c hc

theorem threshold {u t : Nat} {b : Book} (h : AtTarget u t b) :
    (b.funded ↔ b.cash = t) ∧ (b.runoff ↔ b.cash < t) := by
  obtain ⟨_, _, req, cap⟩ := h
  unfold Book.funded Book.runoff
  omega

theorem one_below {u t : Nat} {b : Book} (h : AtTarget u t b) (ht : 0 < t)
    (hc : b.cash = t - 1) : b.runoff :=
  (threshold h).2.mpr (by omega)

theorem catalogue {b : Book} {rest : List Book} (reach : Reachable b)
    (live : 0 < b.units) (runoff : b.runoff) (h : Trace b rest) :
    b.requiredForkCash = b.requiredCash ∧
      ∀ c ∈ b :: rest,
        AtTarget b.units b.requiredCash c ∧
        c.requiredForkCash = b.requiredCash ∧
        (c.funded ↔ c.cash = b.requiredCash) ∧
        (c.runoff ↔ c.cash < b.requiredCash) := by
  have valid := reachable_valid reach
  refine ⟨(runoff_fork valid runoff 0).1, ?_⟩
  have before : AtTarget b.units b.requiredCash b :=
    ⟨rfl, runoff_carry_zero valid runoff, rfl, Nat.le_of_lt runoff⟩
  intro c hc
  have atTarget := every_prefix live before h c hc
  exact ⟨atTarget, fork_read_at_target live atTarget, threshold atTarget⟩

#print axioms catalogue
#print axioms runoff_fork
#print axioms snapshot_start
#print axioms one_below
#print axioms reachable_valid

end Inv46
