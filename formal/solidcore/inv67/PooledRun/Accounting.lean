import Combined.Accounting
import PooledFrozen.Accounting

namespace Inv67.PooledRun

open Inv66 Inv07.Current Portfolio

-- Projection of the post-accrual clock, deadline index and frozen history.
structure Checkpoint where
  previousTime : Nat
  timestamp : Nat
  blockTime : Nat
  minimumFinalAfter : Nat
  previousCutoff : Nat
  maturityPrefix : Nat
  finalizedPrefix : Nat
  deadline : Nat → Nat
  explicitFrozen : Nat → Nat

def Checkpoint.reservedUnits (c : Checkpoint) : Nat :=
  (c.maturityPrefix + 2^256 - c.finalizedPrefix) % 2^256

def Checkpoint.newlyFrozen (c : Checkpoint) (q : Question) : Prop :=
  c.explicitFrozen q.id = 0 ∧ c.previousCutoff < c.deadline q.id ∧
    c.deadline q.id < c.timestamp

structure Checkpoint.Selects (c : Checkpoint) (b : Book)
    (cohort remaining : List Question) : Prop where
  clock : c.previousTime ≤ c.timestamp ∧ c.timestamp ≤ c.blockTime
  cutoff : c.previousCutoff < c.timestamp
  mature : c.minimumFinalAfter < c.timestamp
  word : c.maturityPrefix < 2^256 ∧ c.finalizedPrefix < 2^256
  partition : b.questions.Perm (cohort ++ remaining)
  membership : ∀ q ∈ b.questions, q ∈ cohort ↔ c.newlyFrozen q
  weight : c.reservedUnits = units cohort
  positive : 0 < c.reservedUnits

private def reserveUnits (b : Book) (u : Nat) (remaining cohort : List Question) :
    Book × PooledFrozen.Pool :=
  let result := reservation ⟨b.cash, b.escrow, b.carry, b.weight⟩
    u true true
  let active := result.1
  (⟨active.cash, active.fees, active.remainder, active.units,
    if active.units = 0 then 1 else b.targetNum,
    if active.units = 0 then 1 else b.targetDen, remaining⟩, ⟨result.2, cohort⟩)

def reserve (b : Book) (c : Checkpoint) (remaining cohort : List Question) :
    Book × PooledFrozen.Pool :=
  reserveUnits b c.reservedUnits remaining cohort

private theorem release_accounting (base : ActiveBook) (u : Nat) (fits : u ≤ base.units)
    (backed : base.remainder ≤ base.cash * scale) :
    let r := release base u true true
    r.2.units + u = base.units ∧
      r.2.cash + r.2.fees + r.1 = base.cash + base.fees ∧ base.fees ≤ r.2.fees := by
  by_cases full : u = base.units
  · simp [release, full, Nat.add_comm]
  · have cash := (funded_release base.cash base.fees base.remainder u base.units backed
      (Nat.lt_of_le_of_ne fits full)).2.2.2.1
    simp only [release, if_neg full, Bool.and_self]
    exact ⟨Nat.sub_add_cancel fits, cash, Nat.le_add_right _ _⟩

private theorem reserve_units_accounting (valid : b.WellFormed)
    (partition : b.questions.Perm (cohort ++ remaining))
    (weight : u = units cohort) (positive : 0 < u) :
    let result := reserveUnits b u remaining cohort
    let active := result.1
    let pool := result.2
    pool.WellFormed ∧ active.weight + pool.tranche.units = b.weight ∧
      active.cash + active.escrow + pool.tranche.cash = b.cash + b.escrow ∧
      b.escrow ≤ active.escrow := by
  have split : units b.questions = units cohort + units remaining := by
    simpa [units, List.sum_append_nat] using (partition.map Question.units).sum_nat
  have fits : u ≤ b.weight := by
    rw [weight]
    exact Nat.le_trans (Nat.le_add_right _ _) (split ▸ valid.2.2.1)
  -- Extract distinct IDs from the permuted active question list.
  have ids := (partition.map Question.id).nodup valid.1
  have poolValid : (reserveUnits b u remaining cohort).2.WellFormed := by
    refine ⟨(List.nodup_append.mp (by simpa using ids)).1, ?_, ?_, ?_⟩
    · intro q member
      exact valid.2.1 q (partition.mem_iff.mpr (List.mem_append_left _ member))
    · exact Nat.le_of_eq weight.symm
    · exact fun zero => False.elim (Nat.ne_of_gt positive zero)
  exact ⟨poolValid, release_accounting ⟨b.cash, b.escrow, b.carry, b.weight⟩
    _ fits valid.2.2.2.2.1⟩

theorem reserve_accounting (valid : b.WellFormed)
    (selected : c.Selects b cohort remaining) :
    let result := reserve b c remaining cohort
    let active := result.1
    let pool := result.2
    pool.WellFormed ∧ active.weight + pool.tranche.units = b.weight ∧
      active.cash + active.escrow + pool.tranche.cash = b.cash + b.escrow ∧
      b.escrow ≤ active.escrow :=
  reserve_units_accounting valid selected.partition selected.weight selected.positive

structure Tranche where
  id : Nat
  pool : PooledFrozen.Pool

structure State where
  active : Book
  tranches : List Tranche

def State.Valid (s : State) : Prop :=
  s.active.WellFormed ∧ (∀ t ∈ s.tranches, t.pool.WellFormed)

def State.budget (s : State) : Nat :=
  s.active.cash + (s.tranches.map fun t => t.pool.budget).sum

def State.quote (s : State) : Nat :=
  s.active.aggregateQuote + (s.tranches.map fun t => t.pool.quotes).sum

inductive Step : State → Nat → Nat → State → Prop where
  | ordinary : Portfolio.Step s.active d p b → Step s d p {s with active := b}
  | freeze (c : Checkpoint) (cohort remaining : List Question) (id : Nat)
      (selected : c.Selects s.active cohort remaining)
      (fresh : id ≠ 0 ∧ id ∉ s.tranches.map Tranche.id) :
      Step s 0 0
        ⟨(reserve s.active c remaining cohort).1,
          ⟨id, (reserve s.active c remaining cohort).2⟩ :: s.tranches⟩
  | burn (left right : List Tranche) (t : Tranche) (next : PooledFrozen.Pool)
      (selected : s.tranches = left ++ t :: right)
      (burn : PooledFrozen.Step t.pool paid next) :
      Step s 0 paid {s with tranches := left ++ {t with pool := next} :: right}

inductive Run (opening : State) : Nat → Nat → State → Prop where
  | nil : opening.Valid → Run opening 0 0 opening
  | snoc : Run opening d p s → Step s deposit payout z → z.active.WellFormed →
      Run opening (d + deposit) (p + payout) z

theorem Step.accounting (step : Step s d p z) (valid : s.Valid)
    (active : z.active.WellFormed) :
    z.Valid ∧ p + z.budget ≤ s.budget + d := by
  cases step with
  | ordinary ordinary =>
    have initial : (⟨s.active, []⟩ : Combined.State).Valid := by
      simpa [Combined.State.Valid, Combined.State.questionIds] using
        And.intro valid.1 valid.1.1
    obtain ⟨_, cash, escrow⟩ := (Combined.Step.ordinary ordinary).accounting initial active
    simp [Combined.State.cash, Combined.State.excluded] at cash escrow
    exact ⟨⟨active, valid.2⟩, by simp only [State.budget]; omega⟩
  | freeze c cohort remaining id selected fresh =>
    let result := reserve s.active c remaining cohort
    obtain ⟨pool, _, cash, escrow⟩ := reserve_accounting valid.1 selected
    change result.1.cash + result.1.escrow + result.2.tranche.cash =
      s.active.cash + s.active.escrow at cash
    change s.active.escrow ≤ result.1.escrow at escrow
    have budget := (PooledFrozen.budget_source result.2 pool).2
    exact ⟨⟨active, by simpa using And.intro pool valid.2⟩, by
      change 0 + (result.1.cash + (result.2.budget +
        (s.tranches.map fun t => t.pool.budget).sum)) ≤ s.budget + 0
      unfold State.budget
      omega⟩
  | burn left right t next selected burn =>
    obtain ⟨pool, _, bound⟩ := burn.accounting (valid.2 t (by simp [selected]))
    refine ⟨⟨active, ?_⟩, ?_⟩
    · intro entry member
      simp only [List.mem_append, List.mem_cons] at member
      rcases member with inLeft | rfl | inRight
      · exact valid.2 entry (by simp [selected, inLeft])
      · exact pool
      · exact valid.2 entry (by simp [selected, inRight])
    · simp [State.budget, selected, List.sum_append_nat]
      omega

theorem Run.accounting (run : Run a d p z) :
    z.Valid ∧ p + z.budget ≤ a.budget + d := by
  induction run with
  | nil valid => exact ⟨valid, by simp⟩
  | snoc _ step active ih =>
    obtain ⟨valid, bound⟩ := step.accounting ih.1 active
    exact ⟨valid, by have := ih.2; omega⟩

theorem State.quote_le_budget {s : State} (valid : s.Valid) : s.quote ≤ s.budget := by
  have initial : (⟨s.active, []⟩ : Combined.State).Valid := by
    simpa [Combined.State.Valid, Combined.State.questionIds] using
      And.intro valid.1 valid.1.1
  have active := Combined.State.quote_backed ⟨s.active, []⟩ initial
  simp [Combined.State.quote, Combined.State.excluded, Combined.State.cash] at active
  have pools : ∀ ts : List Tranche, (∀ t ∈ ts, t.pool.WellFormed) →
      (ts.map fun t => t.pool.quotes).sum ≤ (ts.map fun t => t.pool.budget).sum := by
    intro ts
    induction ts with
    | nil => simp
    | cons t ts ih =>
      intro valid
      exact Nat.add_le_add (PooledFrozen.quotes_le_budget _ (valid t (by simp)))
        (ih fun x hx => valid x (by simp [hx]))
  exact Nat.add_le_add (by omega) (pools s.tranches valid.2)

theorem deposits_of_zero_opening_cash (run : Run a d p z)
    (emptyCash : a.active.cash = 0)
    (emptyFrozen : ∀ t ∈ a.tranches, ∀ q ∈ t.pool.questions, q.held = 0) :
    p + z.quote ≤ d := by
  have valid : a.Valid := by
    induction run with
    | nil valid => exact valid
    | snoc _ _ _ ih => exact ih
  have budgets : (a.tranches.map fun t => t.pool.budget) = a.tranches.map (fun _ => 0) := by
    apply List.map_congr_left
    intro t member
    have zeroClaims : claims t.pool.questions = 0 := by
      have zero := List.map_congr_left (l := t.pool.questions) (g := fun _ => 0)
        (fun q hq => show q.claim = 0 by simp [Question.claim, emptyFrozen t member q hq])
      simp [claims, zero, List.map_const']
    simp [(PooledFrozen.budget_source _ (valid.2 t member)).1, zeroClaims]
  obtain ⟨valid, bound⟩ := run.accounting
  have quote := State.quote_le_budget valid
  have opening : a.budget = 0 := by
    simp [State.budget, emptyCash, budgets, List.map_const']
  simpa [opening] using Nat.le_trans (Nat.add_le_add_left quote p) bound

#print axioms reserve_accounting
#print axioms Step.accounting
#print axioms Run.accounting
#print axioms State.quote_le_budget
#print axioms deposits_of_zero_opening_cash

end Inv67.PooledRun
