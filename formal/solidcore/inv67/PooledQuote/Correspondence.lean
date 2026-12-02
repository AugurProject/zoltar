import PooledRun.Accounting
import PublicQuote.Correspondence

namespace Inv67.PooledQuote

open Inv66 Portfolio PublicQuote

def questionIds (s : PooledRun.State) : List Nat :=
  s.active.questions.map Question.id ++
    s.tranches.flatMap (fun t => t.pool.questions.map Question.id)

-- Both routes use one endpoint's holdings and accounting rows.
structure Endpoint (s : PooledRun.State) where
  bookId : Nat
  through : Bool
  storedClock : Nat
  timestamp : Nat
  blockTime : Nat
  minimumFinalAfter : Nat
  deadline : Nat → Nat
  resolved : Nat → Option (Nat × Nat)
  clock : if through then storedClock ≤ timestamp ∧ timestamp ≤ blockTime
    else timestamp = storedClock
  uniqueQuestions : (questionIds s).Nodup
  uniqueTranches : (s.tranches.map PooledRun.Tranche.id).Nodup
  activeRoute : ∀ q ∈ s.active.questions, resolved q.id = none
  frozenRoute : ∀ t ∈ s.tranches, ∀ q ∈ t.pool.questions,
    t.id ≠ 0 ∧ resolved q.id = some (t.id, bookId)

def Endpoint.mature (e : Endpoint s) (q : Question) : Bool :=
  decide (e.deadline q.id ≠ 0 ∧ e.deadline q.id < e.timestamp ∧
    e.minimumFinalAfter < e.timestamp)

def row (t : PooledRun.Tranche) : FrozenRead :=
  ⟨t.pool.tranche.cash, t.pool.tranche.units, true⟩

-- The observed cash is keyed by question ID across the entire endpoint.
-- These equalities are the successful materialized source-read premises.
structure Observations (e : Endpoint s) (cash : Nat → Nat) : Prop where
  active : ∀ q ∈ s.active.questions,
    readCash s.active q e.through false true (e.deadline q.id) e.minimumFinalAfter
      e.timestamp none = some (cash q.id)
  frozen : ∀ t ∈ s.tranches, ∀ q ∈ t.pool.questions,
    readCash s.active q e.through false true (e.deadline q.id) e.minimumFinalAfter
      e.timestamp (some (row t)) = some (cash q.id)

def observedSum (s : PooledRun.State) (cash : Nat → Nat) : Nat :=
  ((questionIds s).map cash).sum

def total (s : PooledRun.State) (mature : Question → Bool) : Nat :=
  (s.active.questions.map fun q => activeCash s.active q (mature q)).sum +
    (s.tranches.map fun t => t.pool.quotes).sum

private theorem units_of_mem (member : q ∈ qs) : q.units ≤ units qs := by
  induction qs with
  | nil => simp at member
  | cons r rs ih =>
    change q.units ≤ r.units + units rs
    rcases List.mem_cons.mp member with rfl | tail
    · omega
    · have := ih tail
      omega

theorem frozen_source (t : PooledRun.Tranche) (valid : t.pool.WellFormed)
    (member : q ∈ t.pool.questions) (b : Book) (through : Bool) :
    readCash b q through false true deadline floor timestamp (some (row t)) =
      some (t.pool.quote q) := by
  have wf := valid.2.1 q member
  have fits : redeemed q.units q.supply q.held ≤ t.pool.tranche.units := by
    rw [redeemed_eq _ _ _ wf.2]
    exact Nat.le_trans (floor_le _ _ _ wf.1)
      (Nat.le_trans (units_of_mem member) valid.2.2.1)
  have formula := Frozen.withdraw_source t.pool.tranche.cash t.pool.tranche.units _ fits
  rw [PooledFrozen.quote_source _ _ wf]
  -- Use the same frozen formula with the aggregate row's units.
  cases stored : t.pool.tranche with
  | mk cash weight =>
    rw [stored] at formula
    rw [formula]
    by_cases empty : q.supply = 0
    · simp [readCash, row, stored, empty, wf.2 empty, redeemed, Maturity.frozenQuote]
    · simp [readCash, row, stored, empty, Nat.not_lt.mpr wf.1, cashForUnits,
        Maturity.frozenQuote, netCash]

theorem observed_total (e : Endpoint s) (valid : s.Valid) (reads : Observations e cash) :
    observedSum s cash = total s e.mature := by
  have active : (s.active.questions.map fun q => cash q.id).sum =
      (s.active.questions.map fun q => activeCash s.active q (e.mature q)).sum := by
    apply congrArg List.sum
    apply List.map_congr_left
    intro q hq
    exact Option.some.inj ((reads.active q hq).symm.trans
      (read_active _ _ _ (valid.1.2.1 q hq)))
  have pooled : (s.tranches.map fun t => (t.pool.questions.map fun q => cash q.id).sum) =
      s.tranches.map (fun t => t.pool.quotes) := by
    apply List.map_congr_left
    intro t ht
    apply congrArg List.sum
    apply List.map_congr_left
    intro q hq
    exact Option.some.inj ((reads.frozen t ht q hq).symm.trans
      (frozen_source t (valid.2 t ht) hq s.active e.through))
  have flatten (ts : List PooledRun.Tranche) :
      ((ts.flatMap (fun t => t.pool.questions.map Question.id)).map cash).sum =
        (ts.map fun t => (t.pool.questions.map fun q => cash q.id).sum).sum := by
    induction ts with
    | nil => rfl
    | cons t ts ih =>
      simp [List.sum_append_nat, List.map_map, Function.comp_def, ih]
  simp [observedSum, questionIds, total, List.sum_append_nat, List.map_map,
    Function.comp_def, active, flatten, pooled]

theorem common_backing (s : PooledRun.State) (valid : s.Valid)
    (mature : Question → Bool) : total s mature ≤ s.budget := by
  let activeOnly : Combined.State := ⟨s.active, []⟩
  have activeValid : activeOnly.Valid := by
    simpa [activeOnly, Combined.State.Valid, Combined.State.questionIds] using
      And.intro valid.1 valid.1.1
  have active := PublicQuote.common_backing activeOnly activeValid mature
  simp [activeOnly, PublicQuote.total, Combined.State.excluded, Combined.State.cash] at active
  have pools (ts : List PooledRun.Tranche) (wf : ∀ t ∈ ts, t.pool.WellFormed) :
      (ts.map fun t => t.pool.quotes).sum ≤ (ts.map fun t => t.pool.budget).sum := by
    induction ts with
    | nil => simp
    | cons t ts ih =>
      exact Nat.add_le_add (PooledFrozen.quotes_le_budget t.pool (wf t (by simp)))
        (ih fun r hr => wf r (by simp [hr]))
  exact Nat.add_le_add active (pools s.tranches valid.2)

private theorem opening_budget (s : PooledRun.State) (emptyCash : s.active.cash = 0)
    (emptyFrozen : ∀ t ∈ s.tranches, ∀ q ∈ t.pool.questions, q.held = 0) : s.budget = 0 := by
  have budgets : (s.tranches.map fun t => t.pool.budget) = s.tranches.map (fun _ => 0) := by
    apply List.map_congr_left
    intro t ht
    have zero := List.map_congr_left (l := t.pool.questions) (g := fun _ => 0)
      (fun q hq => show q.claim = 0 by simp [Question.claim, emptyFrozen t ht q hq])
    simp [PooledFrozen.Pool.budget, claims, zero, List.map_const', Inv07.Current.withdraw]
  simp [PooledRun.State.budget, emptyCash, budgets, List.map_const']

theorem deposits_bound (run : PooledRun.Run opening deposits paid s)
    (emptyCash : opening.active.cash = 0)
    (emptyFrozen : ∀ t ∈ opening.tranches, ∀ q ∈ t.pool.questions, q.held = 0)
    (e : Endpoint s) (reads : Observations e cash) :
    paid + observedSum s cash ≤ deposits := by
  obtain ⟨valid, bound⟩ := run.accounting
  rw [opening_budget opening emptyCash emptyFrozen, Nat.zero_add] at bound
  rw [observed_total e valid reads]
  exact Nat.le_trans (Nat.add_le_add_left (common_backing s valid e.mature) paid) bound

-- A whole question in a shared row still takes only its share of the row.
example :
    let active : Question := ⟨1, 10, 10, 5⟩
    let b : Book := ⟨10, 0, 1, 10, 1, 1, [active]⟩
    let first : Question := ⟨2, 4, 1, 1⟩
    let second : Question := ⟨3, 6, 1, 1⟩
    let pool : PooledRun.Tranche := ⟨7, ⟨⟨20, 10⟩, [first, second]⟩⟩
    readCash b active true false true 7 0 8 none = some 5 ∧
    readCash b first true false true 7 0 8 (some (row pool)) = some 8 ∧
    readCash b second true false true 7 0 8 (some (row pool)) = some 12 := by decide

#print axioms frozen_source
#print axioms observed_total
#print axioms common_backing
#print axioms deposits_bound

end Inv67.PooledQuote
