import RepresentedClearing

set_option autoImplicit false

namespace Inv18.PublicView

open Inv51 Inv51.Storage FixedPrefix Inv18.Book.StorageRows Inv18.OrdinalPrices
open Inv54.BidPrefix (Represents rootId rawLots leftId rightId price add256)

structure Clearing where
  attoRepPerLot : Nat := 0
  filledLots : Nat := 0
  raisedAttoEth : Nat := 0
  soldAttoRep : Nat := 0
  raiseLimitReached : Bool := false

/-- Immutable words bound after the clone forwarder: `closesAt()` is word 3 and
    `inventoryAttoRep()` is word 4 of the auction's six-word binding. -/
structure Bound where
  closesAt : Word
  inventoryAttoRep : Word

/-- Scalar reads of the auction on the same snapshot as the book. Storage supplies
    the flags, terms and clearing. The clone binding supplies the deadline and inventory. -/
structure Scalars where
  opened : Bool
  finalized : Bool
  clearing : Clearing
  closesAt : Word
  targetLots : Word
  repGrid : Word
  inventoryAttoRep : Word
  lotAttoEth : Word

private def slot (memory : Memory) (index : Nat) : Word :=
  memory (BitVec.ofNat 256 index)

/-- A bool packed at a bit offset of a storage word. -/
private def boolSlot (memory : Memory) (index : Nat) (offset : Nat := 0) : Bool :=
  decide (readField ⟨index, offset, 8⟩ (slot memory index) ≠ 0)

/-- Auction reads at the checked Solidity storage offsets and clone binding words. -/
def readScalars (bound : Bound) (memory : Memory) : Scalars where
  opened := boolSlot memory 1 160
  finalized := boolSlot memory 1 168
  closesAt := bound.closesAt
  lotAttoEth := slot memory 2
  targetLots := slot memory 3
  inventoryAttoRep := bound.inventoryAttoRep
  repGrid := slot memory 4
  clearing := ⟨(slot memory 12).toNat, (slot memory 13).toNat, (slot memory 14).toNat,
    (slot memory 15).toNat, boolSlot memory 16⟩

private def mul256 (a b : Nat) : Option Nat :=
  if a * b < 2^256 then some (a * b) else none

/-- _fundedLots reads the same physical links, lot caches, and bid fields as _lotAt.
    Fuel counts loop tests, including the exit test at cursor zero. -/
def fundedRun (base : MappingBase) (memory : Memory) (cap inventory floor : Nat) :
    Nat → Id → Nat → Option Nat
  | 0, _, _ => none
  | fuel + 1, id, lots =>
    if id = 0 then some lots
    else
      let left := leftId base memory id
      (add256 lots (rawLots base memory left)).bind fun before =>
        let divisor := max (price base memory id) floor
        if divisor = 0 then none
        else
          let capacity := min cap (inventory / divisor)
          if capacity < before then fundedRun base memory cap inventory floor fuel left lots
          else
            (add256 before (bidWeight base memory id)).bind fun through =>
              if capacity ≤ through then some capacity
              else fundedRun base memory cap inventory floor fuel (rightId base memory id) through

private theorem cached_weight {base : MappingBase} {memory : Memory} {id : Id} {t : Tree}
    (represented : Represents base memory id t) :
    rawLots base memory id = t.weight := by
  cases t with
  | empty => exact represented.2
  | node _ _ _ _ _ => exact represented.2.2.2.2.1

theorem fundedRun_eq {base : MappingBase} {memory : Memory} {id : Id} {t : Tree}
    (represented : Represents base memory id t)
    (positive : ∀ bid ∈ t.entries, 0 < bid.2.1)
    (cap inventory floor fuel lots : Nat)
    (enough : t.height < fuel) (fits : lots + t.weight < 2^256) :
    fundedRun base memory cap inventory floor fuel id lots =
      some (Inv54.funded cap inventory floor (encode t) lots) := by
  induction t generalizing id fuel lots with
  | empty =>
    cases fuel with
    | zero => omega
    | succ fuel => simp [fundedRun, represented.1, encode, Inv54.funded]
  | node i p n l r hl hr =>
    obtain ⟨live, _, minimum, amount, _, left, right⟩ := represented
    have rootPositive : 0 < p := positive (i, p, n) (by simp [Tree.entries])
    have divisor : max p floor ≠ 0 := by omega
    have positiveLeft : ∀ bid ∈ l.entries, 0 < bid.2.1 := by
      intro bid member
      exact positive bid (by simp [Tree.entries, member])
    have positiveRight : ∀ bid ∈ r.entries, 0 < bid.2.1 := by
      intro bid member
      exact positive bid (by simp [Tree.entries, member])
    cases fuel with
    | zero => omega
    | succ fuel =>
      simp only [Tree.height] at enough
      simp only [Tree.weight] at fits
      have leftFits : lots + l.weight < 2^256 := by omega
      have throughFits : lots + l.weight + n < 2^256 := by omega
      simp only [fundedRun, ite_eq_right live, cached_weight left, minimum, divisor, ite_false,
        add256, leftFits, throughFits, ite_true, Option.bind_some, amount,
        encode, Stored.refresh, Inv54.funded, Inv54.capacity, (encoded_metadata l).2.2]
      split
      · exact hl left positiveLeft fuel lots (by omega) leftFits
      · split
        · rfl
        · exact hr right positiveRight fuel _ (by omega) (by omega)

/-- Source-level preview, with none for a failed guard, checked arithmetic or helper. -/
def run (base : MappingBase) (memory : Memory) (view : Scalars)
    (cap floor : Word) (fuel : Nat) : Option Clearing := do
  if view.finalized then return view.clearing
  if !view.opened ∨ view.targetLots.toNat < cap.toNat ∨
      view.repGrid.toNat = 0 ∨ floor.toNat % view.repGrid.toNat ≠ 0 then none
  else if cap.toNat = 0 then return {}
  else
    let fill ← fundedRun base memory cap.toNat view.inventoryAttoRep.toNat floor.toNat
      fuel (rootId memory) 0
    if fill = 0 then return {}
    else
      let bid ← Inv18.LotAt.run base memory fuel (rootId memory) fill
      let rate := max (price base memory (BitVec.ofNat 96 bid.toNat)) floor.toNat
      let raised ← mul256 fill view.lotAttoEth.toNat
      let sold ← mul256 fill rate
      return ⟨rate, fill, raised, sold, decide (fill = cap.toNat)⟩

def previewFinalization (base : MappingBase) (bound : Bound) (memory : Memory)
    (cap floor : Word) (fuel : Nat) : Option Clearing :=
  run base memory (readScalars bound memory) cap floor fuel

/-- The expected public result, including the default struct on either zero path. -/
def expected (cap floor lotSize fill marginal : Nat) : Clearing :=
  if fill = 0 then {}
  else
    let rate := max marginal floor
    ⟨rate, fill, fill * lotSize, fill * rate, decide (fill = cap)⟩

@[simp] theorem expected_fill (cap floor lotSize fill marginal : Nat) :
    (expected cap floor lotSize fill marginal).filledLots = fill := by
  by_cases zero : fill = 0 <;> simp [expected, zero]

theorem finalized_readback (base : MappingBase) (bound : Bound) (memory : Memory)
    (cap floor : Word) (fuel : Nat) (finalized : (readScalars bound memory).finalized = true) :
    previewFinalization base bound memory cap floor fuel = some (readScalars bound memory).clearing := by
  simp [previewFinalization, run, finalized]

/-- The fresh preview succeeds and returns the canonical full struct.
    The lot-size bound is the numeric consequence needed from auction setup. -/
theorem represented_preview {base : MappingBase} {bound : Bound} {memory : Memory} {s : Auction}
    (history : Inv54.Extension Inv54.genesis s)
    (represented : Represents base memory (rootId memory) s.root.erase)
    (cap floor : Word) (fuel : Nat)
    (fresh : (readScalars bound memory).finalized = false) (started : (readScalars bound memory).opened = true)
    (withinTarget : cap.toNat ≤ (readScalars bound memory).targetLots.toNat)
    (grid : (readScalars bound memory).repGrid.toNat ≠ 0) (aligned : floor.toNat % (readScalars bound memory).repGrid.toNat = 0)
    (cashFits : (readScalars bound memory).targetLots.toNat * (readScalars bound memory).lotAttoEth.toNat < 2^256)
    (enough : s.root.height < fuel) :
    let fill := Inv54.funded cap.toNat (readScalars bound memory).inventoryAttoRep.toNat floor.toNat s.root 0
    let marginal := selectedMinimum s.root.erase.entries
    let feasible := PrefixFeasible s.root.erase.weight cap.toNat (readScalars bound memory).inventoryAttoRep.toNat
      floor.toNat marginal
    previewFinalization base bound memory cap floor fuel =
      some (expected cap.toNat floor.toNat (readScalars bound memory).lotAttoEth.toNat fill (marginal fill)) ∧
      feasible fill ∧ (∀ j, feasible j → j ≤ fill) := by
  let view := readScalars bound memory
  change view.finalized = false at fresh
  change view.opened = true at started
  change cap.toNat ≤ view.targetLots.toNat at withinTarget
  change view.repGrid.toNat ≠ 0 at grid
  change floor.toNat % view.repGrid.toNat = 0 at aligned
  change view.targetLots.toNat * view.lotAttoEth.toNat < 2^256 at cashFits
  dsimp only
  obtain ⟨feasible, greatest, _⟩ := Inv18.Clearing.represented_catalogue history represented
    cap.toNat view.inventoryAttoRep.toNat floor.toNat floor.toNat (Nat.le_refl _)
  let fill := Inv54.funded cap.toNat view.inventoryAttoRep.toNat floor.toNat s.root 0
  change PrefixFeasible _ _ _ _ _ fill at feasible
  refine ⟨?_, feasible, greatest⟩
  obtain ⟨demand, limit, funded⟩ := feasible
  change run base memory view cap floor fuel = some (expected cap.toNat floor.toNat
    view.lotAttoEth.toNat fill (selectedMinimum s.root.erase.entries fill))
  have capGuard := Nat.not_lt_of_ge withinTarget
  by_cases capZero : cap.toNat = 0
  · have fillZero : fill = 0 := by omega
    rw [fillZero]
    simp [run, fresh, started, grid, aligned, capZero, expected]
  obtain ⟨reachable, positive⟩ := admission_facts history
  obtain ⟨_, t, root, _⟩ := reachable_invariant reachable
  have encoded : encode s.root.erase = s.root := by rw [root, (encoded_metadata t).1]
  have height : s.root.erase.height = s.root.height := by
    rw [root, (encoded_metadata t).1, (encoded_metadata t).2.1]
  have fits : s.root.erase.weight < 2^256 := by
    rw [← cached_weight represented]
    exact Nat.lt_trans (BitVec.isLt _) (by decide : 2^128 < 2^256)
  have search := fundedRun_eq represented (fun bid member => (positive bid member).1)
    cap.toNat view.inventoryAttoRep.toNat floor.toNat fuel 0 (height ▸ enough) (by simpa using fits)
  rw [encoded] at search
  change _ = some fill at search
  by_cases fillZero : fill = 0
  · simp [run, fresh, started, capGuard, grid, aligned, capZero, search, expected, fillZero]
  have word : (BitVec.ofNat 256 fill).toNat = fill :=
    by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (Nat.lt_of_le_of_lt demand fits)]
  obtain ⟨bid, lookup, rate⟩ := represented_lotAt_price reachable represented
    (BitVec.ofNat 256 fill) (by rw [word]; omega)
    (by rw [word, cached_weight represented]; exact demand) fuel (Nat.le_of_lt enough)
  rw [word] at lookup rate
  simp only [BitVec.ofNat_toNat] at rate
  have raisedFits := Nat.lt_of_le_of_lt (Nat.mul_le_mul_right view.lotAttoEth.toNat
    (Nat.le_trans limit withinTarget)) cashFits
  have soldFits := Nat.lt_of_le_of_lt funded view.inventoryAttoRep.isLt
  simp [run, fresh, started, capGuard, grid, aligned, capZero, search, fillZero, lookup,
    rate, mul256, raisedFits, soldFits, expected]

/-- On one represented fresh snapshot, two admissible floors give successful
    previews, and raising the floor alone cannot increase the returned fill. -/
theorem represented_floor_order {base : MappingBase} {bound : Bound} {memory : Memory} {s : Auction}
    (history : Inv54.Extension Inv54.genesis s)
    (represented : Represents base memory (rootId memory) s.root.erase)
    (cap floor higher : Word) (fuel : Nat)
    (fresh : (readScalars bound memory).finalized = false) (started : (readScalars bound memory).opened = true)
    (withinTarget : cap.toNat ≤ (readScalars bound memory).targetLots.toNat)
    (grid : (readScalars bound memory).repGrid.toNat ≠ 0) (aligned : floor.toNat % (readScalars bound memory).repGrid.toNat = 0)
    (higherAligned : higher.toNat % (readScalars bound memory).repGrid.toNat = 0)
    (cashFits : (readScalars bound memory).targetLots.toNat * (readScalars bound memory).lotAttoEth.toNat < 2^256)
    (enough : s.root.height < fuel) (raised : floor.toNat ≤ higher.toNat) :
    ∃ low high, previewFinalization base bound memory cap floor fuel = some low ∧
      previewFinalization base bound memory cap higher fuel = some high ∧ high.filledLots ≤ low.filledLots := by
  have low := (represented_preview history represented cap floor fuel fresh started
    withinTarget grid aligned cashFits enough).1
  have high := (represented_preview history represented cap higher fuel fresh started
    withinTarget grid higherAligned cashFits enough).1
  have order := (Inv18.Clearing.represented_catalogue history represented cap.toNat
    (readScalars bound memory).inventoryAttoRep.toNat floor.toNat higher.toNat raised).2.2
  exact ⟨_, _, low, high, by simpa only [expected_fill] using order⟩

end Inv18.PublicView

#print axioms Inv18.PublicView.fundedRun_eq
#print axioms Inv18.PublicView.finalized_readback
#print axioms Inv18.PublicView.represented_preview
#print axioms Inv18.PublicView.represented_floor_order
