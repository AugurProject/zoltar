import Batch

set_option maxRecDepth 10000

namespace AfterFailure
open BatchWindow ProductionWindow

-- The cost depends on the active memory size only when the interval expands it.
-- All touched endpoints, including event data, fit within the 4096-word envelope.
theorem expansion {w d k : Nat} (growth : 0 < d → w + d ≤ 4096) (limit : d ≤ k) :
    (k = 40 → memCost (w + d) - memCost w ≤ 765) ∧
    (k = 18 → memCost (w + d) - memCost w ≤ 345) := by
  by_cases z : d = 0
  · simp [z]
  have wcap : w ≤ 4096 := by have := growth (by omega); omega
  constructor <;> intro hk <;> subst k <;>
    have h₁ := Nat.mul_le_mul wcap limit <;> have h₂ := Nat.mul_le_mul limit wcap <;>
    have h₃ := Nat.mul_le_mul limit limit <;> simp only [memCost, Nat.mul_add, Nat.add_mul] <;> omega

theorem addressExtent (n returned : Nat) (input : n ≤ 512) (output : returned ≤ 512) :
    1 + words n + words (164 + n) + words returned + 2 ≤ 58 := by
  unfold words
  omega

theorem batchHeap (seen : Nat) (slots : seen < 59) :
    4 + 11 * 20 + 1 + seen * 58 + 58 ≤ 4096 := by omega

theorem setupPrice (gas : Nat)
    (bound : gas ≤ entryGas + getterGas + memCost 5 + 800 - 5 * 2500 - 2000) :
    gas ≤ 5224 := by simpa [entryGas, getterGas, memCost] using bound

theorem slotCount (ops : List Slot) (positive : ∀ op ∈ ops, 0 < op.allowance)
    (registration : budget ops ≤ 6000000) : ops.length ≤ 59 := by
  have lower (xs : List Slot) (pos : ∀ op ∈ xs, 0 < op.allowance) :
      100001 * xs.length ≤ budget xs := by
    induction xs with
    | nil => simp [budget]
    | cons x xs ih =>
      have := pos x (by simp)
      have := ih (fun a h => pos a (by simp [h]))
      simp only [budget, List.map_cons, List.sum_cons, List.length_cons, Nat.mul_add] at *
      omega
  have := lower ops positive
  omega

theorem returnedFailure (gas limit access spent bytes used expansionWords : Nat)
    (guard : gas > limit + (limit+62)/63 + 100000) (cold : access ≤ 2600)
    (child : spent ≤ limit) (ordinary : bytes ≤ 512) (eventWords : expansionWords ≤ 18)
    (eventHeap : 0 < expansionWords → used + expansionWords ≤ 4096) :
    gas - (prefixCost + access + spent) >
      dataSuffix + 3 * words bytes + (memCost (used + expansionWords) - memCost used) := by
  have afterCall := ((callWindow gas limit access guard cold).2 spent child).1
  have em := (expansion eventHeap eventWords).2 rfl
  dsimp [dataSuffix, words] at *
  omega

-- Budgets include 100,000 per slot. Every completed slot saves at least
-- 45,000 even if an ordinary failed bounded CALL uses its full allowance.
def costed (op : Slot) : Prop :=
  (op.allowance + 62) / 63 ≤ 93651 ∧
  (op.eligible = true → op.before ≤ 49000 ∧ op.attempt ≤ op.allowance + 5800) ∧
  (op.eligible = false → op.before ≤ 51200 ∧ op.attempt = 0)

def warm (op : Slot) : Prop := op.eligible = true → op.before ≤ 43000

theorem localPrices {eligibleGas returnedGas skippedGas postEligibleGas n w d x y : Nat}
    (returns : n ≤ 512) (dslot : d ≤ 40) (devent : y ≤ 18)
    (slotMem : 0 < d → w + d ≤ 4096) (eventMem : 0 < y → x + y ≤ 4096)
    (first : eligibleGas ≤ slotGas - 4 * 2000 + (memCost (w+d) - memCost w))
    (after : postEligibleGas ≤ slotGas - 7 * 2000 + (memCost (w+d) - memCost w))
    (skipped : skippedGas ≤ slotGas - 4 * 2000 + skipEvent + (memCost (w+d) - memCost w))
    (event : returnedGas ≤ prefixCost + 2600 + dataSuffix + 3 * words n + (memCost (x+y) - memCost x)) :
    eligibleGas ≤ 49000 ∧ postEligibleGas ≤ 43000 ∧ skippedGas ≤ 51200 ∧ returnedGas ≤ 5800 := by
  have sm := (expansion slotMem dslot).1 rfl
  have em := (expansion eventMem devent).2 rfl
  dsimp [slotGas, skipEvent, prefixCost, dataSuffix, words] at *
  omega

theorem saved (op : Slot) (h : costed op) : op.before + op.attempt ≤ op.allowance + 55000 := by
  cases b : op.eligible
  · have := h.2.2 b; omega
  · have := h.2.1 b; omega

private theorem reserveRun (ops : List Slot) (gas reserve tailBudget : Nat)
    (source : ∀ a ∈ ops, costed a) (base : 94701 ≤ reserve)
    (gate : 100000 ≤ tailBudget ∨ (136651 ≤ reserve ∧ ∀ a ∈ ops, warm a))
    (funded : gas > budget ops + tailBudget + reserve) :
    ∃ left, run gas ops = some left ∧ left > tailBudget + reserve + 45000 * ops.length := by
  induction ops generalizing gas reserve with
  | nil => exact ⟨gas, rfl, by simpa [budget] using funded⟩
  | cons op rest ih =>
    have h := source op (by simp)
    have bill := saved op h
    have cap := h.1
    have eq : budget (op :: rest) = op.allowance + 100000 + budget rest := by simp [budget]
    rw [eq] at funded
    have check : op.eligible = true → gas - op.before > op.allowance + (op.allowance+62)/63 + 100000 := by
      intro yes
      have pre := (h.2.1 yes).1
      rcases gate with tail | ⟨reserveOk, hot⟩
      · omega
      · have := hot op (by simp) yes; omega
    have restGate : 100000 ≤ tailBudget ∨ (136651 ≤ reserve + 45000 ∧ ∀ a ∈ rest, warm a) := by
      rcases gate with tail | ⟨r, hot⟩
      · exact Or.inl tail
      · exact Or.inr ⟨by omega, fun a mem => hot a (by simp [mem])⟩
    obtain ⟨left, success, spare⟩ := ih (gas-op.before-op.attempt) (reserve+45000)
      (fun a mem => source a (by simp [mem])) (by omega) restGate (by omega)
    refine ⟨left, ?_, ?_⟩
    · rw [run, ite_eq_left ⟨by omega, check, by omega⟩]
      exact success
    · simp [Nat.mul_add] at *
      omega

-- At least one later slot remains. Its budget paid for all nonfinal guards.
-- The failing eligible slot has finished its ordinary return handling and event.
-- No previously completed report, successful batch result, or cap-sized retry is assumed.
theorem suffix (prior : List Slot) (failed next : Slot) (rest : List Slot)
    (registered entry prelude : Nat)
    (admission : budget ((prior ++ [failed]) ++ next :: rest) ≤ registered)
    (passed : entry > registered + 100000) (setup : prelude ≤ 5299)
    (ordinary : ∀ op ∈ ((prior ++ [failed]) ++ next :: rest), costed op)
    (warmed : ∀ op ∈ next :: rest, warm op) :
    ∃ atEvent left, run (entry - prelude) (prior ++ [failed]) = some atEvent ∧
      run atEvent (next :: rest) = some left ∧ left > finishGas + recoveryGas + 15800 := by
  have splitBudget : budget ((prior ++ [failed]) ++ next :: rest) =
      budget (prior ++ [failed]) + budget (next :: rest) := by simp [budget, Nat.add_assoc]
  have laterBudget : budget (next :: rest) = next.allowance + 100000 + budget rest := by simp [budget]
  obtain ⟨atEvent, prefixRan, spare⟩ := reserveRun (prior ++ [failed]) (entry-prelude) 94701
    (budget (next :: rest)) (fun op mem => ordinary op (List.mem_append_left _ mem))
    (by decide) (Or.inl (by omega)) (by omega)
  have length : 0 < (prior ++ [failed]).length := by simp
  obtain ⟨left, done_, remaining⟩ := reserveRun (next :: rest) atEvent 136651 0
    (fun op mem => ordinary op (List.mem_append_right _ mem)) (by decide)
    (Or.inr ⟨by decide, warmed⟩) (by omega)
  -- Lean 4.36: omega overflows here; the reserve bound follows directly from `remaining`.
  exact ⟨atEvent, left, prefixRan, done_,
    finish left (Nat.lt_of_le_of_lt (Nat.le_trans (by decide) (Nat.le_add_right _ _)) remaining)⟩

-- EIP-2929 keeps reads by the feed parent when a ledger child returns false.
-- An eligible slot touched all three price/deadline keys before entering CALL.
def history (seen : Bool) : List Slot → Prop
  | [] => True
  | op :: tail =>
    costed op ∧ (seen = true → warm op) ∧ history (seen || op.eligible) tail

private theorem allCosted (seen : Bool) (ops : List Slot) (h : history seen ops) :
    ∀ op ∈ ops, costed op := by
  induction ops generalizing seen with
  | nil => simp
  | cons a rest ih =>
    intro op mem
    rcases List.mem_cons.mp mem with eq | later
    · simpa [eq] using h.1
    · exact ih _ h.2.2 _ later

private theorem cutHistory (prior tail : List Slot) (op : Slot) (seen : Bool)
    (h : history seen ((prior ++ [op]) ++ tail)) (attempted : op.eligible = true) :
    history true tail := by
  induction prior generalizing seen with
  | nil => simpa [attempted] using h.2.2
  | cons a rest ih => exact ih _ h.2.2

private theorem allWarm (ops : List Slot) (h : history true ops) :
    ∀ op ∈ ops, warm op := by
  induction ops with
  | nil => simp
  | cons a rest ih =>
    intro op mem
    rcases List.mem_cons.mp mem with eq | later
    · simpa [eq] using h.2.1 rfl
    · exact ih h.2.2 _ later

theorem afterOrdinaryReturn (prior : List Slot) (failed next : Slot) (rest : List Slot)
    (registered entry prelude : Nat) (eligible : failed.eligible = true)
    (admission : budget ((prior ++ [failed]) ++ next :: rest) ≤ registered)
    (passed : entry > registered + 100000) (setup : prelude ≤ 5299)
    (ordinary : history false ((prior ++ [failed]) ++ next :: rest)) :
    ∃ atEvent left, run (entry - prelude) (prior ++ [failed]) = some atEvent ∧
      run atEvent (next :: rest) = some left ∧ left > finishGas + recoveryGas + 15800 :=
  suffix prior failed next rest registered entry prelude admission passed setup
    (allCosted _ _ ordinary) (allWarm _ (cutHistory _ _ _ _ ordinary eligible))

#print axioms afterOrdinaryReturn
#print axioms setupPrice
#print axioms slotCount
#print axioms returnedFailure
#print axioms addressExtent
#print axioms expansion
#print axioms batchHeap
#print axioms localPrices
#print axioms saved
#print axioms reserveRun
#print axioms suffix
end AfterFailure
