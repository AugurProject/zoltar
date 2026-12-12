import Window

namespace BatchWindow
open ProductionWindow

def entryGas : Nat := 15809
def getterGas : Nat := 3100

def slotGas : Nat := 54738
-- On main a skipped slot is never dearer than the eligible path to its guard.
def skipEvent : Nat := 0
def finishGas : Nat := 26423
def recoveryGas : Nat := 13116

-- The ABI encoder copies at most 16 storage words of owner bytes directly after the
-- 132-byte head, so its writes end by base + 164 + n. The first term keeps the
-- 1 + ceil(n/32) words that a separate memory copy of the owner bytes would use,
-- an allowance main no longer needs. A skipped event also fits this envelope.
theorem slotWords (n : Nat) (bounded : n ≤ 512) :
    1 + words n + words (164 + n) ≤ 40 ∧ 1 + words n + 1 ≤ 40 := by
  unfold words
  omega

theorem slotExpansion (w d : Nat) (paid : memCost w ≤ 16777216) (extent : d ≤ 40) :
    memCost (w + d) - memCost w ≤ 15800 := by
  have cap := memoryCap w paid
  have cross := Nat.mul_le_mul cap extent
  have cross' := Nat.mul_le_mul extent cap
  have small := Nat.mul_le_mul extent extent
  simp only [memCost, Nat.add_mul, Nat.mul_add]
  omega

structure Slot where
  allowance : Nat
  eligible : Bool
  /-- Costs up to and including GAS, or through the event for a skipped slot. -/
  before : Nat
  /-- From the gas sample through the attempted event, zero for skipped slots. -/
  attempt : Nat

def budget (ops : List Slot) := (ops.map (fun op => op.allowance + 100000)).sum

def priced (op : Slot) : Prop :=
  (op.allowance + 62) / 63 ≤ 93651 ∧
  if op.eligible then op.before ≤ slotGas + 15800 ∧ op.attempt ≤ op.allowance + 12576
  else op.before ≤ slotGas + skipEvent + 15800 ∧ op.attempt = 0

def run (gas : Nat) : List Slot → Option Nat
  | [] => some gas
  | op :: rest =>
    if op.before ≤ gas ∧
      (op.eligible = true → gas - op.before > op.allowance + (op.allowance + 62) / 63 + 100000) ∧
      op.attempt ≤ gas - op.before
    then run (gas - op.before - op.attempt) rest
    else none

-- The prelude has reached the loop. Each future eligible guard passes.
-- Skipped operations are included with their individual event and loop charge.
theorem wholeLoop (ops : List Slot) (gas : Nat)
    (source : ∀ op ∈ ops, priced op) (funded : gas > budget ops + 164189) :
    ∃ left, run gas ops = some left ∧ left > 164189 := by
  induction ops generalizing gas with
  | nil => exact ⟨gas, rfl, by simpa [budget] using funded⟩
  | cons op rest ih =>
    have p := source op (by simp)
    have tail : ∀ a ∈ rest, priced a := fun a h => source a (by simp [h])
    have b : budget (op :: rest) = op.allowance + 100000 + budget rest := by simp [budget]
    rw [b] at funded
    obtain ⟨margin, cost⟩ := p
    have facts : op.before ≤ gas ∧
        (op.eligible = true → gas - op.before > op.allowance + (op.allowance + 62) / 63 + 100000) ∧
        op.attempt ≤ gas - op.before ∧ gas - op.before - op.attempt > budget rest + 164189 := by
      cases h : op.eligible <;> simp [h, slotGas, skipEvent] at cost ⊢ <;> omega
    obtain ⟨left, success, reserve⟩ := ih _ tail facts.2.2.2
    refine ⟨left, ?_, reserve⟩
    rw [run, ite_eq_left ⟨facts.1, facts.2.1, facts.2.2.1⟩]
    exact success

-- Unspent per-slot overhead increases the reserve by at least 16,886 at
-- each step. An unprocessed later slot contributes its own entire budget.
def schedule (reserve : Nat) : List Slot → Prop
  | [] => True
  | op :: rest => (op.allowance + 62) / 63 + 70538 ≤ reserve + budget rest ∧
                  schedule (reserve + 16886) rest

theorem scheduledLoop (ops : List Slot) (gas reserve : Nat)
    (source : ∀ op ∈ ops, priced op) (gate : schedule reserve ops)
    (funded : gas > budget ops + reserve) :
    ∃ left, run gas ops = some left ∧ left > reserve := by
  induction ops generalizing gas reserve with
  | nil => exact ⟨gas, rfl, by simpa [budget] using funded⟩
  | cons op rest ih =>
    obtain ⟨margin, cost⟩ := source op (by simp)
    obtain ⟨headGate, tailGate⟩ := gate
    have tail : ∀ a ∈ rest, priced a := fun a h => source a (by simp [h])
    have b : budget (op :: rest) = op.allowance + 100000 + budget rest := by simp [budget]
    rw [b] at funded
    have facts : op.before ≤ gas ∧
        (op.eligible = true → gas - op.before > op.allowance + (op.allowance + 62) / 63 + 100000) ∧
        op.attempt ≤ gas - op.before ∧ gas - op.before - op.attempt > budget rest + (reserve + 16886) := by
      cases h : op.eligible <;> simp [h, slotGas, skipEvent] at cost ⊢ <;> omega
    obtain ⟨left, success, spare⟩ := ih _ _ tail tailGate facts.2.2.2
    refine ⟨left, ?_, by omega⟩
    rw [run, ite_eq_left ⟨facts.1, facts.2.1, facts.2.2.1⟩]
    exact success

-- All nonfinal slots automatically satisfy schedule. For a final slot after
-- five or more predecessors even the largest registered margin fits.
theorem longSchedule (ops : List Slot) (reserve : Nat)
    (source : ∀ op ∈ ops, priced op) (base : reserve ≥ 80276)
    (capacity : reserve + (ops.length - 1) * 16886 ≥ 164189) : schedule reserve ops := by
  induction ops generalizing reserve with
  | nil => trivial
  | cons op rest ih =>
    have margin := (source op (by simp)).1
    have tail : ∀ a ∈ rest, priced a := fun a h => source a (by simp [h])
    constructor
    · cases rest with
      | nil => simp [budget] at *; omega
      | cons second later =>
        have b : budget (second :: later) = second.allowance + 100000 + budget later := by simp [budget]
        omega
    · cases rest with
      | nil => trivial
      | cons second later =>
        apply ih _ tail (by omega)
        simp at capacity ⊢
        omega

theorem smallSchedule (ops : List Slot) (reserve : Nat) (base : reserve ≥ 80276)
    (limited : ∀ op ∈ ops, op.allowance ≤ 613432) : schedule reserve ops := by
  induction ops generalizing reserve with
  | nil => trivial
  | cons op rest ih =>
    have lim := limited op (by simp)
    exact ⟨by omega, ih _ (by omega) (fun a h => limited a (by simp [h]))⟩

def remainingAfter (gas : Nat) : List Slot → Nat
  | [] => gas
  | op :: rest => remainingAfter (gas - op.before - op.attempt) rest

-- Select any later slot, with an arbitrary prefix of failed, successful or
-- skipped slots. Its sample strictly clears the exact source threshold.
theorem laterGuard (before after : List Slot) (op : Slot) (gas left : Nat)
    (completed : run gas (before ++ op :: after) = some left) (eligible : op.eligible = true) :
    remainingAfter gas before - op.before > op.allowance + (op.allowance + 62) / 63 + 100000 := by
  induction before generalizing gas with
  | nil =>
    simp only [List.nil_append, run] at completed
    split at completed
    · rename_i h
      exact h.2.1 eligible
    · contradiction
  | cons first rest ih =>
    simp only [List.cons_append, run] at completed
    split at completed
    · exact ih _ completed
    · contradiction

-- The feed reads its two clone binding words through scratch memory and the
-- 32-byte getter call buffer at the previous event's free pointer. The getter
-- starts with fresh memory and returns one word at 0x80 (five words paid in total).
theorem entryExpansion (w d : Nat) (paid : memCost w ≤ 16777216) (extent : d ≤ 2) :
    memCost (w + d) - memCost w ≤ 800 := by
  have cap := memoryCap w paid
  have cross := Nat.mul_le_mul cap extent
  have cross' := Nat.mul_le_mul extent cap
  have small := Nat.mul_le_mul extent extent
  simp only [memCost, Nat.add_mul, Nat.mul_add]
  omega

theorem dispatchFromEntry (ops : List Slot) (gas prelude : Nat)
    (source : ∀ op ∈ ops, priced op)
    (cost : prelude ≤ entryGas + getterGas + memCost 5 + 800)
    (funded : gas > budget ops + 183913) :
    ∃ left, run (gas - prelude) ops = some left ∧ left > 164189 := by
  apply wholeLoop _ _ source
  dsimp [entryGas, getterGas, memCost] at cost
  omega

theorem admittedEntry (ops : List Slot) (gas prelude registered : Nat)
    (source : ∀ op ∈ ops, priced op) (admitted : budget ops ≤ registered)
    (cost : prelude ≤ entryGas + getterGas + memCost 5 + 800)
    (entryGuard : gas > registered + 100000) (gate : schedule 80276 ops) :
    ∃ left, run (gas - prelude) ops = some left ∧ left > 80276 := by
  apply scheduledLoop _ _ _ source gate
  dsimp [entryGas, getterGas, memCost] at cost
  omega

theorem getterForwarding (gas costBeforeCall : Nat) (available : gas > 100000)
    (prefixBound : costBeforeCall ≤ entryGas + 800) :
    (gas - costBeforeCall) - (gas - costBeforeCall) / 64 ≥ getterGas + memCost 5 := by
  dsimp [entryGas, getterGas, memCost] at *
  omega

-- The callback stops immediately; recovery may emit a 160-byte event at the
-- current free pointer. Five words are within the same expansion envelope.
theorem finish (left : Nat) (reserve : left > 80276) :
    left > finishGas + recoveryGas + 15800 := by
  dsimp [finishGas, recoveryGas]
  omega

#print axioms admittedEntry
#print axioms longSchedule
#print axioms smallSchedule
#print axioms laterGuard
#print axioms dispatchFromEntry
#print axioms getterForwarding
#print axioms entryExpansion
#print axioms wholeLoop
#print axioms finish
#print axioms slotExpansion
#print axioms slotWords

end BatchWindow
