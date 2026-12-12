import Batch

namespace BatchWindow

/-- Raw gas left unspent by a completed slot compared to its conservative
    price. The observation includes all parent work through its event. -/
def spare (op : Slot) := op.allowance + 83114 - (op.before + op.attempt)

private theorem paid (op : Slot) (h : priced op) :
    op.before + op.attempt + spare op = op.allowance + 83114 := by
  obtain ⟨_, cost⟩ := h
  cases b : op.eligible <;> simp [b, slotGas, skipEvent] at cost <;> unfold spare <;> omega

/-- Every nonfinal eligible guard is covered by the still-unspent budget of
    its successor. At the final slot the unused gas from all earlier events
    joins the registration surplus. A skipped final slot has no gas guard. -/
def finalGate (reserve : Nat) : List Slot → Prop
  | [] => True
  | [op] => op.eligible = true → op.before + (op.allowance + 62) / 63 ≤ reserve
  | op :: next :: rest => finalGate (reserve + 16886 + spare op) (next :: rest)

theorem finalSlotCheck (prior : List Slot) (last : Slot) (r : Nat) :
    finalGate r (prior ++ [last]) ↔
      (last.eligible = true → last.before + (last.allowance + 62) / 63 ≤
        r + prior.length * 16886 + (prior.map spare).sum) := by
  induction prior generalizing r with
  | nil => simp [finalGate]
  | cons op rest ih =>
    have step : finalGate r (op :: (rest ++ [last])) =
        finalGate (r + 16886 + spare op) (rest ++ [last]) := by cases rest <;> rfl
    simp only [List.cons_append, List.length_cons, Nat.succ_mul, List.map_cons, List.sum_cons]
    rw [step, ih]
    constructor <;> intro cond eligible <;> specialize cond eligible <;> omega

theorem reserveLoop (ops : List Slot) (gas reserve : Nat) (base : 80276 ≤ reserve)
    (source : ∀ op ∈ ops, priced op) (gate : finalGate reserve ops)
    (funded : gas > budget ops + reserve) :
    ∃ left, run gas ops = some left ∧ left > reserve := by
  induction ops generalizing reserve gas with
  | nil => exact ⟨gas, rfl, by simpa [budget] using funded⟩
  | cons op rest ih =>
    have h := source op (by simp)
    have cap := h.1
    have bill := paid op h
    have sum : budget (op :: rest) = op.allowance + 100000 + budget rest := by simp [budget]
    rw [sum] at funded
    have guard : op.eligible = true → gas - op.before > op.allowance + (op.allowance + 62) / 63 + 100000 := by
      intro yes
      have pre := h.2
      simp [yes, slotGas] at pre
      cases rest with
      | nil =>
        have last := gate yes
        simp [budget] at funded
        omega
      | cons second tail =>
        have nextBudget : budget (second :: tail) = second.allowance + 100000 + budget tail := by simp [budget]
        omega
    have nextGate : finalGate (reserve + 16886 + spare op) rest := by
      cases rest with
      | nil => trivial
      | cons second tail => exact gate
    obtain ⟨left, success, remains⟩ := ih (gas - op.before - op.attempt) (reserve + 16886 + spare op)
      (by omega) (fun a ha => source a (by simp [ha])) nextGate (by omega)
    exact ⟨left, by rw [run, ite_eq_left ⟨by omega, guard, by omega⟩]; exact success, by omega⟩

theorem registeredReserve (ops : List Slot) (registered gas prelude : Nat)
    (admitted : budget ops ≤ registered) (entry : gas > registered + 100000)
    (cost : prelude ≤ entryGas + getterGas + ProductionWindow.memCost 5 + 800)
    (source : ∀ op ∈ ops, priced op)
    (finalSlot : finalGate (80276 + (registered - budget ops)) ops) :
    ∃ left, run (gas - prelude) ops = some left ∧ left > finishGas + recoveryGas + 15800 := by
  dsimp [entryGas, getterGas, ProductionWindow.memCost] at cost
  obtain ⟨left, done, remains⟩ := reserveLoop ops (gas-prelude) _ (by omega) source finalSlot (by omega)
  exact ⟨left, done, finish left (by omega)⟩

/-- The nonfinal prefix completes independently of the final guard. -/
theorem prefixProgress (prior : List Slot) (last : Slot) (registered gas prelude : Nat)
    (admitted : budget (prior ++ [last]) ≤ registered) (entry : gas > registered + 100000)
    (cost : prelude ≤ entryGas + getterGas + ProductionWindow.memCost 5 + 800)
    (source : ∀ op ∈ prior, priced op) :
    ∃ left, run (gas - prelude) prior = some left ∧ left > last.allowance + 180276 := by
  have sum : budget (prior ++ [last]) = budget prior + (last.allowance + 100000) := by
    simp [budget]
  dsimp [entryGas, getterGas, ProductionWindow.memCost] at cost
  have reserve := longSchedule prior (last.allowance + 180276) source (by omega) (by omega)
  apply scheduledLoop _ _ _ source reserve
  -- Lean 4.36: omega exceeds the recursion limit on this goal; chain the linear bounds directly.
  apply Nat.lt_sub_of_add_lt
  have paid : budget prior + (last.allowance + 100000) ≤ registered := sum ▸ admitted
  calc budget prior + (last.allowance + 180276) + prelude
      ≤ budget prior + (last.allowance + 180276) + 19724 := Nat.add_le_add_left cost _
    _ = budget prior + (last.allowance + 100000) + 100000 := by simp only [Nat.add_assoc, Nat.reduceAdd]
    _ ≤ registered + 100000 := Nat.add_le_add_right paid _
    _ < gas := entry

/-- After at least one preceding attempt, 67,027 extra gas suffices even
    at the largest registered final allowance and maximum preparation cost. -/
theorem afterPrefix (prior : List Slot) (last : Slot) (slack : Nat)
    (nonempty : 0 < prior.length) (bounded : priced last)
    (saved : 67027 ≤ slack + (prior.map spare).sum) :
    finalGate (80276 + slack) (prior ++ [last]) := by
  apply (finalSlotCheck ..).2
  intro eligible
  obtain ⟨margin, cost⟩ := bounded
  simp [eligible, slotGas] at cost
  omega

end BatchWindow

#print axioms BatchWindow.finalSlotCheck
#print axioms BatchWindow.reserveLoop
#print axioms BatchWindow.registeredReserve
#print axioms BatchWindow.afterPrefix
#print axioms BatchWindow.prefixProgress
