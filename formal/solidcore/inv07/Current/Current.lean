import Inv66
import Inv07Residual

namespace Inv07.Current

open Inv66

structure ActiveBook where
  cash : Nat
  fees : Nat
  remainder : Nat
  units : Nat

def ActiveBook.net (book : ActiveBook) : Nat := netCash book.cash book.remainder

-- The two booleans are the release caller's carryDust argument and the
-- funding predicate evaluated before the release debits the book.
def release (book : ActiveBook) (burned : Nat) (carryDust funded : Bool) : Nat × ActiveBook :=
  if burned = book.units then
    (book.cash, { book with cash := 0, remainder := 0, units := 0 })
  else
    let value := scaledValue burned book.net book.units
    let paid := value / scale
    if carryDust && funded then
      let (moved, next) := carry book.remainder (value % scale)
      (paid, ⟨book.cash - moved - paid, book.fees + moved, next, book.units - burned⟩)
    else
      (paid, { book with cash := book.cash - paid, units := book.units - burned })

structure FrozenBook where
  cash : Nat
  units : Nat

def FrozenBook.net (book : FrozenBook) : Nat := netCash book.cash 0

def withdraw (book : FrozenBook) (burned : Nat) : Nat × FrozenBook :=
  let paid :=
    if burned = 0 then 0
    else if burned = book.units then book.cash
    else burned * book.net / (book.units * scale)
  (paid, ⟨book.cash - paid, book.units - burned⟩)

def reservation (book : ActiveBook) (units : Nat) (carryDust funded : Bool) :
    ActiveBook × FrozenBook :=
  let (paid, next) := release book units carryDust funded
  (next, ⟨paid, units⟩)

-- Both ratios have positive denominators for a partial burn.
def remainingBacking (net units burned nextNet : Nat) : Prop :=
  net * (units - burned) ≤ nextNet * units ∧
  nextNet * units - net * (units - burned) < units * scale

private theorem scale_pos : 0 < scale := by decide

private theorem value_floor (burned net units : Nat) (hu : 0 < units) :
    scaledValue burned net units = burned * net / units := by
  by_cases zero : burned = 0 <;> simp [scaledValue, zero, Nat.ne_of_gt hu]

private theorem payout_floor (burned net units : Nat) (hu : 0 < units) :
    scaledValue burned net units / scale = burned * net / (units * scale) := by
  rw [raw_payout_floor]
  by_cases zero : burned = 0 <;> simp [zero, Nat.ne_of_gt hu]

private theorem funded_backing (net units burned : Nat) (hb : burned < units) :
    remainingBacking net units burned (net - scaledValue burned net units) ∧
    (net - scaledValue burned net units) * units - net * (units - burned) =
      burned * net % units := by
  have hu : 0 < units := by omega
  rw [value_floor burned net units hu]
  obtain ⟨fits, grows, small⟩ := Inv07.residual units burned net 1 hu (by decide) (Nat.le_of_lt hb)
  simp only [Nat.mul_one] at fits grows small
  change _ ∧ (net - burned * net / units) * units - net * (units - burned) = _
  rw [Nat.sub_mul, Nat.mul_sub, Nat.mul_comm net burned]
  have budget := Nat.mul_le_mul_right units fits
  have split := Nat.mod_add_div (burned * net) units
  rw [Nat.mul_comm units] at split
  have burnFits := Nat.mul_le_mul_right net (Nat.le_of_lt hb)
  rw [Nat.mul_comm units net] at burnFits
  have residue :
      net * units - burned * net / units * units - (net * units - burned * net) =
        burned * net % units := by omega
  exact ⟨⟨grows, Nat.lt_of_lt_of_le small (Nat.le_mul_of_pos_right _ scale_pos)⟩, residue⟩

private theorem uncarried_backing (cash remainder units burned : Nat)
    (hr : remainder ≤ cash * scale) (hb : burned < units) :
    let net := netCash cash remainder
    let paid := burned * net / (units * scale)
    paid ≤ cash ∧ netCash (cash - paid) remainder = net - paid * scale ∧
      remainingBacking net units burned (netCash (cash - paid) remainder) := by
  have hu : 0 < units := by omega
  obtain ⟨budget, post⟩ := uncarried_release cash remainder burned units hr hb
  let value := scaledValue burned (netCash cash remainder) units
  have split := Nat.mod_add_div value scale
  rw [Nat.mul_comm scale] at split
  have floor := payout_floor burned (netCash cash remainder) units hu
  change value / scale = _ at floor
  change value / scale ≤ cash at budget
  change netCash (cash - value / scale) remainder + value =
    netCash cash remainder + value % scale at post
  rw [floor] at budget post split
  have netPost :
      netCash (cash - burned * netCash cash remainder / (units * scale)) remainder =
        netCash cash remainder - (burned * netCash cash remainder / (units * scale)) * scale := by
    omega
  obtain ⟨_, grows, small⟩ :=
    Inv07.residual units burned (netCash cash remainder) scale hu scale_pos (Nat.le_of_lt hb)
  exact ⟨budget, netPost, by rw [netPost]; exact ⟨grows, small⟩⟩

theorem funded_partial (book : ActiveBook) (burned : Nat)
    (hr : book.remainder ≤ book.cash * scale) (hb : burned < book.units) :
    let (paid, next) := release book burned true true
    paid = burned * book.net / (book.units * scale) ∧
    next.units = book.units - burned ∧
    next.remainder < scale ∧
    next.cash + next.fees + paid = book.cash + book.fees ∧
    next.net + scaledValue burned book.net book.units = book.net ∧
    remainingBacking book.net book.units burned next.net ∧
    next.net * book.units - book.net * (book.units - burned) = burned * book.net % book.units := by
  obtain ⟨_, carryBound, _, conserved, post⟩ :=
    funded_release book.cash book.fees book.remainder burned book.units hr hb
  have netPost := Nat.eq_sub_of_add_eq post
  obtain ⟨grows, residue⟩ := funded_backing book.net book.units burned hb
  simp only [release, ite_eq_right (Nat.ne_of_lt hb), Bool.and_self, ite_true, carry]
  refine ⟨payout_floor _ _ _ (by omega), True.intro, carryBound, conserved, post, ?_⟩
  simp only [ActiveBook.net] at netPost ⊢
  rw [netPost]
  exact ⟨grows, residue⟩

theorem uncarried_partial (book : ActiveBook) (burned : Nat) (carryDust funded : Bool)
    (uncarried : (carryDust && funded) = false)
    (hr : book.remainder ≤ book.cash * scale) (hb : burned < book.units) :
    let (paid, next) := release book burned carryDust funded
    paid = burned * book.net / (book.units * scale) ∧
    next.cash = book.cash - paid ∧ next.fees = book.fees ∧
    next.remainder = book.remainder ∧ next.units = book.units - burned ∧
    next.net = book.net - paid * scale ∧ remainingBacking book.net book.units burned next.net := by
  have floor := payout_floor burned book.net book.units (by omega)
  obtain ⟨_, netPost, grows⟩ := uncarried_backing book.cash book.remainder book.units burned hr hb
  simp only [release, ite_eq_right (Nat.ne_of_lt hb), uncarried, Bool.false_eq_true, ite_false, floor]
  exact ⟨True.intro, True.intro, True.intro, True.intro, True.intro, netPost, grows⟩

theorem active_partial (book : ActiveBook) (burned : Nat) (carryDust funded : Bool)
    (hr : book.remainder ≤ book.cash * scale) (hb : burned < book.units) :
    let (paid, next) := release book burned carryDust funded
    paid = burned * book.net / (book.units * scale) ∧ next.units = book.units - burned ∧
    remainingBacking book.net book.units burned next.net := by
  cases h : carryDust && funded
  · obtain ⟨paid, _, _, _, units, _, backing⟩ :=
      uncarried_partial book burned carryDust funded h hr hb
    exact ⟨paid, units, backing⟩
  · obtain ⟨rfl, rfl⟩ := Bool.and_eq_true_iff.mp h
    obtain ⟨paid, units, _, _, _, backing, _⟩ := funded_partial book burned hr hb
    exact ⟨paid, units, backing⟩

theorem partial_reservation (book : ActiveBook) (units : Nat) (carryDust funded : Bool)
    (hr : book.remainder ≤ book.cash * scale) (hb : units < book.units) :
    let (next, frozen) := reservation book units carryDust funded
    frozen = ⟨units * book.net / (book.units * scale), units⟩ ∧
    next.units = book.units - units ∧ remainingBacking book.net book.units units next.net := by
  obtain ⟨paid, kept, backing⟩ := active_partial book units carryDust funded hr hb
  simp only [reservation]
  rw [← paid]
  exact ⟨rfl, kept, backing⟩

theorem frozen_partial (book : FrozenBook) (burned : Nat) (hb : burned < book.units) :
    let (paid, next) := withdraw book burned
    paid = burned * book.net / (book.units * scale) ∧
    next.cash = book.cash - paid ∧ next.units = book.units - burned ∧
    remainingBacking book.net book.units burned next.net := by
  have paid : (if burned = 0 then 0 else burned * book.net / (book.units * scale)) =
      burned * book.net / (book.units * scale) := by
    by_cases zero : burned = 0 <;> simp [zero]
  simp only [withdraw, ite_eq_right (Nat.ne_of_lt hb), paid]
  exact ⟨True.intro, True.intro, True.intro,
    (uncarried_backing book.cash 0 book.units burned (Nat.zero_le _) hb).2.2⟩

theorem active_last (book : ActiveBook) (carryDust funded : Bool) :
    release book book.units carryDust funded = (book.cash, ⟨0, book.fees, 0, 0⟩) := by
  simp [release]

theorem frozen_last (book : FrozenBook) (hu : 0 < book.units) :
    withdraw book book.units = (book.cash, ⟨0, 0⟩) := by
  simp [withdraw, Nat.ne_of_gt hu]

theorem last_reservation (book : ActiveBook) (carryDust funded : Bool) (hu : 0 < book.units) :
    let (next, frozen) := reservation book book.units carryDust funded
    next = ⟨0, book.fees, 0, 0⟩ ∧ withdraw frozen frozen.units = (book.cash, ⟨0, 0⟩) := by
  simp [reservation, active_last, withdraw, Nat.ne_of_gt hu]

theorem zero_release (book : ActiveBook) (carryDust funded : Bool) (hu : 0 < book.units)
    (hr : book.remainder ≤ book.cash * scale) :
    let (paid, next) := release book 0 carryDust funded
    paid = 0 ∧ next.units = book.units ∧ next.net = book.net := by
  cases h : carryDust && funded
  · obtain ⟨paid, _, _, _, units, post, _⟩ := uncarried_partial book 0 carryDust funded h hr hu
    rw [Nat.zero_mul, Nat.zero_div] at paid
    rw [Nat.sub_zero] at units
    rw [paid, Nat.zero_mul, Nat.sub_zero] at post
    exact ⟨paid, units, post⟩
  · obtain ⟨rfl, rfl⟩ := Bool.and_eq_true_iff.mp h
    obtain ⟨paid, units, _, _, post, _, _⟩ := funded_partial book 0 hr hu
    rw [Nat.zero_mul, Nat.zero_div] at paid
    rw [Nat.sub_zero] at units
    rw [show scaledValue 0 book.net book.units = 0 by simp [scaledValue], Nat.add_zero] at post
    exact ⟨paid, units, post⟩

theorem frozen_zero (book : FrozenBook) : withdraw book 0 = (0, book) := by
  cases book
  simp [withdraw]

#print axioms funded_partial
#print axioms uncarried_partial
#print axioms active_partial
#print axioms partial_reservation
#print axioms frozen_partial
#print axioms active_last
#print axioms frozen_last
#print axioms last_reservation
#print axioms zero_release
#print axioms frozen_zero

end Inv07.Current
