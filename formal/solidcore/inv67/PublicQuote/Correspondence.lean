import Combined.Accounting

namespace Inv67.PublicQuote

open Inv66 Portfolio
open Maturity (frozenQuote)

-- SettlementMath.cashForUnits, including its positive full-release branch.
def cashForUnits (cash weight carry burned : Nat) : Nat :=
  if burned = 0 then 0 else if burned = weight then cash else
    scaledValue burned (netCash cash carry) weight / scale

def activeCash (b : Book) (q : Question) (mature : Bool) : Nat :=
  let burned := redeemed q.units q.supply q.held
  if mature then
    cashForUnits (cashForUnits b.cash b.weight b.carry q.units) q.units 0 burned
  else cashForUnits b.cash b.weight b.carry burned

-- Local fee projection for the unfrozen Through branch. The enabled flag
-- incorporates the funded fee mode and strict advance of the fee clock.
-- The two debits are the source fee-integral difference and the selected
-- question's rate times its capped elapsed fee interval.
def projectFees (b : Book) (q : Question) (enabled : Bool)
    (fees questionFees : Nat) : Book × Question :=
  if enabled then
    let (cashFees, nextCarry) := carry b.carry (scaledValue fees b.net b.weight)
    ({b with cash := b.cash - cashFees, weight := b.weight - fees, carry := nextCarry},
      {q with units := q.units - questionFees})
  else (b, q)

theorem projectFees_zero (b : Book) (q : Question) (enabled : Bool)
    (small : b.carry < scale) :
    projectFees b q enabled 0 0 = (b, q) := by
  cases b
  cases q
  cases enabled <;>
    simp_all [projectFees, carry, scaled_eq, Nat.div_eq_of_lt, Nat.mod_eq_of_lt]

structure FrozenRead where
  cash : Nat
  units : Nat
  sameSource : Bool

-- Cash component of the successful quote branches. A clock-check failure
-- or overburn is represented by none. Checked arithmetic is assumed to succeed.
-- For an unfrozen Through read, b and q are the post-fee local values.
-- For a stored or frozen read they are the values before the local fee projection.
def readCash (b : Book) (q : Question) (through sealed validClock : Bool)
    (deadline minimumFinalAfter timestamp : Nat) (frozen : Option FrozenRead) : Option Nat :=
  if through && frozen.isNone && sealed then some 0
  else if through && frozen.isNone && !validClock then none
  else if q.supply = 0 then some 0
  else if q.supply < q.held then none
  else
    match frozen with
    | none =>
      some (activeCash b q (!sealed &&
        decide (deadline ≠ 0 ∧ deadline < timestamp ∧ minimumFinalAfter < timestamp)))
    | some row =>
      some (if row.sameSource then
        cashForUnits row.cash row.units 0 (redeemed q.units q.supply q.held)
      else 0)

private theorem cashForUnits_frozen (cash weight burned : Nat) :
    cashForUnits cash weight 0 burned = frozenQuote cash weight burned := by
  simp [cashForUnits, frozenQuote, netCash]

theorem active_source (b : Book) (q : Question) (valid : q.WellFormed) :
    activeCash b q false = (b.account q).quote := by
  simp [activeCash, redeemed_eq _ _ _ valid.2, cashForUnits, Account.quote,
    Account.value, Account.claim, Account.net, Book.account, scaled_eq]
  rfl

theorem read_active (b : Book) (q : Question) (through : Bool)
    (valid : q.WellFormed) :
    readCash b q through false true deadline floor timestamp none =
      some (activeCash b q (decide
        (deadline ≠ 0 ∧ deadline < timestamp ∧ floor < timestamp))) := by
  by_cases empty : q.supply = 0
  · have zero := valid.2 empty
    cases through <;> simp [readCash, empty, zero, activeCash, redeemed, cashForUnits]
  · cases through <;> simp [readCash, empty, Nat.not_lt.mpr valid.1]

-- Virtual reservation prices the selected question on the original book,
-- then prices the requested shares on the resulting dedicated cash and units.
theorem mature_source (b : Book) (q : Question) (view : Maturity.State)
    (clock : Maturity.Clock) (account : view.account = b.account q)
    (valid : q.WellFormed) (positive : q.units ≠ 0) :
    let reserved := Maturity.reserve (Maturity.advance view clock)
    reserved.frozenCash = some (cashForUnits b.cash b.weight b.carry q.units) ∧
    activeCash b q true = reserved.quote := by
  have input : (Maturity.advance view clock).account = b.account q := account
  have cash : (Maturity.reserve (Maturity.advance view clock)).frozenCash =
      some (cashForUnits b.cash b.weight b.carry q.units) := by
    simp [Maturity.reserve, input, Book.account, Account.net, cashForUnits, positive]
  refine ⟨cash, ?_⟩
  simp only [activeCash, ite_true, cashForUnits_frozen]
  simp [Maturity.State.quote, Maturity.checkpoint, Maturity.advance,
    Maturity.reserve, account, Book.account, Account.claim, Account.net, cashForUnits,
    positive, redeemed_eq _ _ _ valid.2]

theorem dedicated_source (t : Combined.Tranche) (valid : t.Valid)
    (b : Book) (through sealed validClock : Bool) :
    let a := t.snapshot.account
    let q : Question := ⟨t.questionId, a.question, a.supply, a.held⟩
    readCash b q through sealed validClock deadline floor timestamp
      (some ⟨t.cash, a.question, true⟩) = some t.snapshot.quote := by
  have wf := valid.2
  rw [Maturity.State.WellFormed, valid.1] at wf
  rw [Frozen.quote_source _ _ valid.1 valid.2,
    Frozen.withdraw_source _ _ _ (by
      rw [redeemed_eq _ _ _ wf.2.1]
      exact floor_le _ _ _ wf.1)]
  dsimp
  by_cases empty : t.snapshot.account.supply = 0
  · have zero := wf.2.1 empty
    simp [readCash, empty, zero, redeemed, frozenQuote]
  · simp [readCash, empty, Nat.not_lt.mpr wf.1, cashForUnits_frozen]

private theorem raw_cap (cash weight carry x : Nat) :
    cashForUnits cash weight carry x ≤ x * cash / weight := by
  by_cases zero : x = 0
  · simp [zero, cashForUnits]
  by_cases full : x = weight
  · have hw : 0 < weight := by omega
    simp [cashForUnits, full, Nat.ne_of_gt hw, Nat.mul_comm weight cash,
      Nat.mul_div_cancel _ hw]
  simp only [cashForUnits, ite_eq_right zero, ite_eq_right full, scaled_eq, Nat.div_div_eq_div_mul]
  have hs : 0 < scale := by decide
  calc
    _ ≤ x * (cash * scale) / (weight * scale) :=
      Nat.div_le_div_right (Nat.mul_le_mul_left _ (Nat.sub_le _ _))
    _ = _ := by rw [← Nat.mul_assoc, Nat.mul_div_mul_right _ _ hs]

private theorem nested_floor (cash weight units burned : Nat) :
    burned * (units * cash / weight) / units ≤ burned * cash / weight := by
  by_cases u : units = 0
  · simp [u]
  have hu : 0 < units := Nat.pos_of_ne_zero u
  by_cases w : weight = 0
  · simp [w]
  have hw : 0 < weight := Nat.pos_of_ne_zero w
  have mul := Nat.mul_le_mul_left burned (Nat.div_mul_le_self (units * cash) weight)
  have rearrange : burned * (units * cash) = burned * cash * units := by ac_rfl
  rw [← Nat.mul_assoc, rearrange] at mul
  have divide := Nat.div_le_div_right (c := weight * units) mul
  calc
    _ = burned * (units * cash / weight) * weight / (weight * units) := by
      rw [Nat.mul_comm weight units, Nat.mul_div_mul_right _ _ hw]
    _ ≤ burned * cash * units / (weight * units) := divide
    _ = _ := Nat.mul_div_mul_right _ _ hu

theorem active_cap (b : Book) (q : Question) (valid : q.WellFormed) (mature : Bool) :
    activeCash b q mature ≤ q.claim * b.cash / b.weight := by
  rw [activeCash, redeemed_eq _ _ _ valid.2]
  change (if mature then _ else _) ≤ (q.held * q.units / q.supply) * b.cash / b.weight
  cases mature
  · exact raw_cap _ _ _ _
  · refine Nat.le_trans (raw_cap _ _ _ _) (Nat.le_trans ?_ (nested_floor b.cash b.weight q.units _))
    exact Nat.div_le_div_right (Nat.mul_le_mul_left _ (raw_cap _ _ _ _))

private theorem sum_active (b : Book) (qs : List Question) (mature : Question → Bool)
    (valid : ∀ q ∈ qs, q.WellFormed) :
    (qs.map fun q => activeCash b q (mature q)).sum ≤ units qs * b.cash / b.weight := by
  induction qs with
  | nil => simp [units]
  | cons q qs ih =>
    have wf := valid q (by simp)
    have head := Nat.le_trans (active_cap b q wf (mature q))
      (Nat.div_le_div_right (Nat.mul_le_mul_right b.cash (floor_le _ _ _ wf.1)))
    have tail := ih (fun r hr => valid r (by simp [hr]))
    change activeCash b q (mature q) + _ ≤ (q.units + units qs) * b.cash / b.weight
    rw [Nat.add_mul]
    apply Nat.le_trans (Nat.add_le_add head tail)
    by_cases zero : b.weight = 0
    · simp [zero]
    apply (Nat.le_div_iff_mul_le (Nat.pos_of_ne_zero zero)).mpr
    rw [Nat.add_mul]
    exact Nat.add_le_add (Nat.div_mul_le_self _ _) (Nat.div_mul_le_self _ _)

-- Each question is read once against the same starting book. No earlier
-- virtual reservation is applied to the inputs of a later quote.
def total (s : Combined.State) (mature : Question → Bool) : Nat :=
  (s.active.questions.map fun q => activeCash s.active q (mature q)).sum +
    (s.tranches.map fun t => t.snapshot.quote).sum

theorem common_backing (s : Combined.State) (valid : s.Valid) (mature : Question → Bool) :
    total s mature + s.excluded ≤ s.cash := by
  have active := Nat.le_trans (sum_active s.active _ mature valid.1.2.1)
    (floor_le _ _ _ valid.1.2.2.1)
  -- Apply Combined's frozen-and-escrow bound with zero active cash.
  let isolated : Combined.State :=
    ⟨⟨0, s.active.escrow, 0, 0, 1, 1, []⟩, s.tranches⟩
  have isolatedValid : isolated.Valid := by
    refine ⟨?_, ?_, valid.2.2⟩
    · simp [isolated, Book.WellFormed, Book.net, units, netCash, show 0 < scale by decide]
    · exact (List.nodup_append.mp valid.2.1).2.1
  have backing := isolated.quote_backed isolatedValid
  simp [isolated, Combined.State.quote, Book.aggregateQuote,
    Combined.State.excluded, Combined.State.cash] at backing
  unfold total Combined.State.excluded Combined.State.cash
  omega

theorem deposits_bound (run : Combined.Run opening deposits paid s)
    (emptyCash : opening.active.cash = 0)
    (emptyFrozen : ∀ t ∈ opening.tranches, t.snapshot.account.held = 0)
    (mature : Question → Bool) :
    paid + total s mature ≤ deposits := by
  obtain ⟨valid, cash, excluded⟩ := run.accounting
  have backing := common_backing s valid mature
  have same : opening.tranches.map Combined.Tranche.idleCash =
      opening.tranches.map Combined.Tranche.cash :=
    List.map_congr_left (fun t member => by simp [Combined.Tranche.idleCash, emptyFrozen t member])
  have initial : opening.cash = opening.excluded := by
    simp [Combined.State.cash, Combined.State.excluded, emptyCash, same]
  omega

-- Connecting actual successful single reads to the shared budget requires
-- the same book and timestamp for each list member, including post-fee values.
theorem observed_total (s : Combined.State) (valid : s.Valid) (through : Bool)
    (deadline : Question → Nat) (floor timestamp : Nat)
    (observeActive : Question → Nat) (observeFrozen : Combined.Tranche → Nat)
    (active : ∀ q ∈ s.active.questions,
      readCash s.active q through false true (deadline q) floor timestamp none =
        some (observeActive q))
    (frozen : ∀ t ∈ s.tranches,
      let a := t.snapshot.account
      let q : Question := ⟨t.questionId, a.question, a.supply, a.held⟩
      readCash s.active q through false true 0 floor timestamp
        (some ⟨t.cash, a.question, true⟩) = some (observeFrozen t)) :
    (s.active.questions.map observeActive).sum + (s.tranches.map observeFrozen).sum =
      total s (fun q => decide (deadline q ≠ 0 ∧ deadline q < timestamp ∧ floor < timestamp)) := by
  unfold total
  congr 1 <;> apply congrArg List.sum <;> apply List.map_congr_left
  · intro q hq
    exact Option.some.inj ((active q hq).symm.trans (read_active _ _ _ (valid.1.2.1 q hq)))
  · intro t ht
    exact Option.some.inj ((frozen t ht).symm.trans
      (dedicated_source t (valid.2.2.2 t ht) s.active through false true (deadline := 0)))

-- Omitting the second positive quote changes only the sum being observed.
example :
    let firstQ : Question := ⟨1, scale, 1, 1⟩
    let secondQ : Question := ⟨2, 2 * scale, 1, 1⟩
    let book : Book := ⟨3, 0, 0, 3 * scale, 1, 1, [firstQ, secondQ]⟩
    let endpoint : Combined.State := ⟨book, []⟩
    activeCash book firstQ false = 1 ∧ activeCash book secondQ false = 2 ∧
      total endpoint (fun _ => false) = 3 := by decide

-- A whole-question reservation can capture the raw last-unit branch
-- before a partial share quote, even when carry discounts an ordinary read.
example :
    let b : Book := ⟨10, 0, 1, 10, 1, 1, []⟩
    let q : Question := ⟨3, 10, 10, 5⟩
    readCash b q true false true 7 0 7 none = some 4 ∧
    readCash b q true false true 7 0 8 none = some 5 := by decide

#print axioms projectFees_zero
#print axioms observed_total
#print axioms read_active
#print axioms active_source
#print axioms mature_source
#print axioms dedicated_source
#print axioms common_backing
#print axioms deposits_bound

end Inv67.PublicQuote
