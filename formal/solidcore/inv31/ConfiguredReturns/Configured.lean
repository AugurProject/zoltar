import Recovery
import AfterFailure

set_option maxRecDepth 10000

namespace ConfiguredReturns
open OrdinaryRecovery ProductionWindow BatchWindow

-- The audited edges either produce a canonical local error, return a WETH9
-- getter exception, normalize a token transfer result, or forward the bytes.
inductive Failure where
  | localError {n : Nat} (error : OrdinaryError n)
  | wethRead
  | transferRevert
  | forward (child : Failure)

def Failure.bytes : Failure → Nat
  | .localError (n := n) _ => n
  | .wethRead => 0
  | .transferRevert => 68 + 32 * words "SafeERC20Ops token call reverted".utf8ByteSize
  | .forward child => child.bytes

theorem classified (f : Failure) : OrdinaryError f.bytes := by
  induction f with
  | localError error => exact error
  | wethRead => exact .empty
  | transferRevert => exact .reason _ (by decide)
  | forward _ ih => exact .forwarded ih

-- Each item represents a completed low-level ledger CALL. Its successful
-- wrapper has no ABI returns, even if the inner operation returned an array.
def returned : Option Failure → Nat
  | none => 0
  | some e => e.bytes

theorem everyReturn (xs : List (Option Failure)) :
    ∀ n ∈ xs.map returned, n ≤ 164 ∧ n ≤ 512 := by
  intro n mem
  obtain ⟨x, _, rfl⟩ := List.mem_map.mp mem
  cases x with
  | none => decide
  | some e =>
    have bound := errorLength (classified e)
    exact ⟨bound, by exact Nat.le_trans bound (by decide)⟩

inductive Outcome where
  | skipped
  | success
  | failed (error : Failure)

def Outcome.attempted : Outcome → Bool
  | .skipped => false
  | _ => true

def Outcome.bytes : Outcome → Nat
  | .failed e => e.bytes
  | _ => 0

theorem returnBound (outcome : Outcome) : outcome.bytes ≤ 512 := by
  cases outcome with
  | skipped | success => decide
  | failed e => exact Nat.le_trans (errorLength (classified e)) (by decide)

structure Measurement where
  outcome : Outcome
  allowance : Nat
  inputBytes : Nat
  preparation : Nat
  childSpent : Nat
  callerAttempt : Nat
  prepStart : Nat
  prepGrowth : Nat
  eventStart : Nat
  eventGrowth : Nat

def Measurement.slot (m : Measurement) : Slot :=
  ⟨m.allowance, m.outcome.attempted, m.preparation,
    if m.outcome.attempted then m.childSpent + m.callerAttempt else 0⟩

-- These are the bytecode census intervals before rounding to per-slot costs.
-- The output-dependent COPY term uses the outcome of this specific slot.
-- A skipped slot's preparation includes its event.
structure Interval (seen : Bool) (index : Nat) (m : Measurement) : Prop where
  child : m.childSpent ≤ m.allowance
  input : m.inputBytes ≤ 512
  prepWords : m.prepGrowth ≤ 1 + words m.inputBytes + words (164 + m.inputBytes)
  eventWords : m.eventGrowth ≤ words m.outcome.bytes + 2
  prepEnd : 0 < m.prepGrowth →
    m.prepStart + m.prepGrowth ≤ 4 + 17 * 20 + 1 + index * 58 +
      (1 + words m.inputBytes + words (164 + m.inputBytes) + words m.outcome.bytes + 2)
  eventEnd : 0 < m.eventGrowth →
    m.eventStart + m.eventGrowth ≤ 4 + 17 * 20 + 1 + index * 58 +
      (1 + words m.inputBytes + words (164 + m.inputBytes) + words m.outcome.bytes + 2)
  first : (if m.outcome.attempted then m.preparation else 0) ≤ slotGas - 4 * 2000 +
    (memCost (m.prepStart + m.prepGrowth) - memCost m.prepStart)
  hot : (if seen && m.outcome.attempted then m.preparation else 0) ≤ slotGas - 7 * 2000 +
    (memCost (m.prepStart + m.prepGrowth) - memCost m.prepStart)
  skip : (if m.outcome.attempted then 0 else m.preparation) ≤ slotGas - 4 * 2000 + skipEvent +
    (memCost (m.prepStart + m.prepGrowth) - memCost m.prepStart)
  event : (if m.outcome.attempted then m.callerAttempt else 0) ≤ prefixCost + 2600 + dataSuffix +
    3 * words m.outcome.bytes + (memCost (m.eventStart + m.eventGrowth) - memCost m.eventStart)

private theorem localBudget (m : Measurement) (seen : Bool) (index : Nat)
    (bound : m.allowance ≤ 5900000) (valid : index < 59) (h : Interval seen index m) :
    AfterFailure.costed m.slot ∧ (seen = true → AfterFailure.warm m.slot) := by
  have heap := AfterFailure.batchHeap index valid
  have bytes := returnBound m.outcome
  have extent := AfterFailure.addressExtent _ _ h.input bytes
  have prep := Nat.le_trans h.prepWords (slotWords _ h.input).1
  have event : m.eventGrowth ≤ 18 := by
    have := h.eventWords
    unfold words at this
    omega
  have prices := AfterFailure.localPrices bytes prep event
    (fun p => by have := h.prepEnd p; omega) (fun p => by have := h.eventEnd p; omega)
    h.first h.hot h.skip h.event
  have child := h.child
  cases verdict : m.outcome.attempted <;> cases seen <;>
    simp [Measurement.slot, AfterFailure.costed, AfterFailure.warm, verdict] at prices ⊢ <;> omega

def intervals (seen : Bool) (index : Nat) : List Measurement → Prop
  | [] => True
  | m :: tail => Interval seen index m ∧ intervals (seen || m.outcome.attempted) (index + 1) tail

private theorem toHistory (xs : List Measurement) (seen : Bool) (index : Nat)
    (bounds : ∀ m ∈ xs, m.allowance ≤ 5900000) (count : index + xs.length ≤ 59)
    (receipts : intervals seen index xs) : AfterFailure.history seen (xs.map Measurement.slot) := by
  induction xs generalizing index seen with
  | nil => trivial
  | cons m tail ih =>
    have cap : index < 59 := by simp at count; omega
    obtain ⟨cost, warm⟩ := localBudget m seen index (bounds m (by simp)) cap receipts.1
    exact ⟨cost, warm, ih _ _ (fun a mem => bounds a (by simp [mem]))
      (by simp at count; omega) receipts.2⟩

private theorem included (xs : List Measurement) (m : Measurement) (mem : m ∈ xs) :
    m.allowance + 100000 ≤ budget (xs.map Measurement.slot) := by
  induction xs with
  | nil => simp at mem
  | cons head tail ih =>
    have eq : budget ((head :: tail).map Measurement.slot) =
        head.allowance + 100000 + budget (tail.map Measurement.slot) := by simp [budget, Measurement.slot]
    rw [eq]
    rcases List.mem_cons.mp mem with rfl | later
    · omega
    · have := ih later; omega

-- One list drives registration accounting, memory endpoints, returned bytes,
-- the false result at the selected index, and remaining gas at every cut.
theorem configuredSuffix (prior : List Measurement) (failed next : Measurement) (rest : List Measurement)
    (failure : Failure) (returnedFalse : failed.outcome = .failed failure)
    (registered entry prelude : Nat)
    (admission : budget (((prior ++ [failed]) ++ next :: rest).map Measurement.slot) ≤ registered)
    (positive : ∀ m ∈ (prior ++ [failed]) ++ next :: rest, 0 < m.allowance)
    (cap : registered ≤ 6000000) (passed : entry > registered + 100000)
    (setup : prelude ≤ entryGas + getterGas + memCost 5 + 800 - 3 * 2500 - 2000)
    (observations : intervals false 0 ((prior ++ [failed]) ++ next :: rest)) :
    ∃ atEvent left, run (entry - prelude) ((prior ++ [failed]).map Measurement.slot) = some atEvent ∧
      run atEvent ((next :: rest).map Measurement.slot) = some left ∧ left > finishGas + recoveryGas + 15800 := by
  let xs := (prior ++ [failed]) ++ next :: rest
  have length := AfterFailure.slotCount (xs.map Measurement.slot)
    (by intro op h; obtain ⟨m, hm, rfl⟩ := List.mem_map.mp h; exact positive m hm)
    (Nat.le_trans admission cap)
  have receipt := toHistory xs false 0 (by
    intro m hm
    have bill := included xs m hm
    have b : budget (xs.map Measurement.slot) ≤ 6000000 := Nat.le_trans admission cap
    omega) (by simpa using length) observations
  have eligible : failed.slot.eligible = true := by simp [Measurement.slot, returnedFalse, Outcome.attempted]
  simp only [List.map_append, List.map_cons, List.map_nil]
  apply AfterFailure.afterOrdinaryReturn (prior.map Measurement.slot) failed.slot next.slot
    (rest.map Measurement.slot) registered entry prelude eligible
  · simpa using admission
  · exact passed
  · exact AfterFailure.setupPrice prelude setup
  · simpa [xs] using receipt

#print axioms configuredSuffix
#print axioms classified
#print axioms everyReturn
end ConfiguredReturns
