import Journal
import FreezeSource

namespace Inv12.FreezeInventory

open Journal

structure Bid where
  id : Nat
  bidder : Nat
  requested : Nat
  deriving DecidableEq

def requested (book : List Bid) : Nat := (book.map Bid.requested).sum

-- previewBid uses the difference of two accepted prefixes, even for the
-- partially filled marginal bid. The finalized order includes losing bids.
def fills (cap rate start : Nat) : List Bid → List Lot
  | [] => []
  | bid :: tail =>
    let stop := start + bid.requested
    ⟨bid.id, bid.bidder, min cap stop - min cap start, rate⟩ :: fills cap rate stop tail

def lots (wins : List Lot) : Nat := (wins.map Lot.filled).sum

def winners (cap rate : Nat) (book : List Bid) : List Lot :=
  (fills cap rate 0 book).filter (fun lot => decide (0 < lot.filled))

theorem prefix_fills (cap rate start : Nat) (book : List Bid) :
    lots (fills cap rate start book) = min cap (start + requested book) - min cap start := by
  induction book generalizing start with
  | nil => simp [fills, lots, requested]
  | cons bid tail ih =>
    simp only [fills, lots, List.map_cons, List.sum_cons]
    change min cap (start + bid.requested) - min cap start +
      lots (fills cap rate (start + bid.requested) tail) = _
    rw [ih]
    simp only [requested, List.map_cons, List.sum_cons, Nat.add_assoc]
    omega

private theorem filter_lots (wins : List Lot) :
    lots (wins.filter (fun lot => decide (0 < lot.filled))) = lots wins := by
  induction wins with
  | nil => rfl
  | cons lot tail ih =>
    by_cases h : 0 < lot.filled
    · simp [h, lots] at ih ⊢
      rw [ih]
    · have zero : lot.filled = 0 := by omega
      simp [lots, zero] at ih ⊢
      exact ih

theorem installed_lots {cap rate : Nat} {book : List Bid} (funded : cap ≤ requested book) :
    lots (winners cap rate book) = cap := by
  rw [winners, filter_lots, prefix_fills]
  simp [Nat.min_eq_left funded]

private theorem fills_ids (cap rate start : Nat) (book : List Bid) :
    (fills cap rate start book).map Lot.bid = book.map Bid.id := by
  induction book generalizing start with
  | nil => rfl
  | cons _ _ ih => simp [fills, ih]

private theorem fill_rate {cap rate start : Nat} {book : List Bid} {lot : Lot}
    (member : lot ∈ fills cap rate start book) : lot.commitmentPerLot = rate := by
  induction book generalizing start with
  | nil => simp [fills] at member
  | cons bid tail ih =>
    rcases List.mem_cons.mp member with same | later
    · rw [same]
    · exact ih later

theorem winners_spec {cap rate : Nat} {book : List Bid} (ids : (book.map Bid.id).Nodup) :
    ((winners cap rate book).map Lot.bid).Nodup ∧
    ∀ lot ∈ winners cap rate book, 0 < lot.filled ∧ lot.commitmentPerLot = rate := by
  refine ⟨?_, ?_⟩
  · have sub := (List.filter_sublist (p := fun lot : Lot => decide (0 < lot.filled))
        (l := fills cap rate 0 book)).map Lot.bid
    exact sub.nodup (by rwa [fills_ids])
  · intro lot member
    obtain ⟨mem, pos⟩ := List.mem_filter.mp member
    exact ⟨of_decide_eq_true pos, fill_rate mem⟩

-- A successful _lotAt(clearing.filledLots) identifies the interval of
-- the marginal bid in the same finalized order as _bidPrefix.
def Marginal (cap : Nat) (book : List Bid) : Prop :=
  ∃ before bid after, book = before ++ bid :: after ∧
    requested before < cap ∧ cap ≤ requested before + bid.requested

theorem Marginal.bounds {cap : Nat} {book : List Bid} (read : Marginal cap book) :
    0 < cap ∧ cap ≤ requested book := by
  obtain ⟨before, bid, after, rfl, low, high⟩ := read
  simp [requested] at low high ⊢
  omega

-- The two stored words are updated by different contracts. Use the same
-- positive previewBid fill and captured rate at both subtraction sites.
inductive Run (rate cap : Nat) (book : List Bid) : List Lot → Nat → Nat → Prop
  | install :
      Marginal cap book →
      (book.map Bid.id).Nodup →
      Run rate cap book (winners cap rate book) cap (cap * rate)
  | remove {before after : List Lot} {lot : Lot} {oldLots oldK newLots newK : Nat} :
      Run rate cap book (before ++ lot :: after) oldLots oldK →
      Source.removeLots oldLots lot.filled = some newLots →
      Source.removeCommitment oldK (lot.filled * rate) = some newK →
      Run rate cap book (before ++ after) newLots newK

-- Repeated and zero-fill claims take an early return; project them as frames.
theorem Run.balance {rate cap : Nat} {book : List Bid} {wins : List Lot} {remaining stored : Nat}
    (run : Run rate cap book wins remaining stored) :
    remaining = lots wins ∧ stored = remaining * rate ∧
      (wins.map Lot.bid).Nodup ∧
      ∀ lot ∈ wins, 0 < lot.filled ∧ lot.commitmentPerLot = rate := by
  induction run with
  | install marginal ids =>
    exact ⟨(installed_lots marginal.bounds.2).symm, rfl, winners_spec ids⟩
  | @remove before after lot oldLots oldK newLots newK run subLots subK ih =>
    have subset : (before ++ after).Sublist (before ++ lot :: after) :=
      (List.Sublist.cons _ (List.Sublist.refl after)).append_left before
    obtain ⟨old, k, unique, spec⟩ := ih
    obtain ⟨_, new⟩ := Inv09.Word.sub_value subLots
    obtain ⟨_, reduced⟩ := Inv09.Word.sub_value subK
    have split : lots (before ++ lot :: after) = lots (before ++ after) + lot.filled := by
      simp [lots]; omega
    have left : newLots = lots (before ++ after) := by omega
    refine ⟨left, ?_, (subset.map Lot.bid).nodup unique, fun l h => spec l (subset.subset h)⟩
    rw [reduced, k, old, split, left, Nat.add_mul, Nat.add_sub_cancel]

theorem removed_bid {rate cap : Nat} {book : List Bid} {before after : List Lot}
    {lot : Lot} {remaining stored bid : Nat}
    (run : Run rate cap book (before ++ lot :: after) remaining stored) :
    bid ∈ (before ++ after).map Lot.bid ↔
      bid ∈ (before ++ lot :: after).map Lot.bid ∧ bid ≠ lot.bid := by
  have unique := run.balance.2.2.1
  have split : (before ++ lot :: after).map Lot.bid =
      before.map Lot.bid ++ lot.bid :: after.map Lot.bid := by simp
  rw [split] at unique ⊢
  have left : lot.bid ∉ before.map Lot.bid := fun mem =>
    (List.nodup_append.mp unique).2.2 lot.bid mem lot.bid List.mem_cons_self rfl
  have right : lot.bid ∉ after.map Lot.bid :=
    (List.nodup_cons.mp (List.nodup_append.mp unique).2.1).1
  by_cases same : bid = lot.bid
  · subst bid
    simp [left, right]
  · simp [same]

theorem weighted_lots {rate : Nat} {wins : List Lot}
    (rates : ∀ lot ∈ wins, lot.commitmentPerLot = rate) :
    FullAllocation.weight (wins.map Lot.piece) = lots wins * rate := by
  induction wins with
  | nil => simp [FullAllocation.weight, lots]
  | cons lot tail ih =>
    have rateEq := rates lot List.mem_cons_self
    have rest := ih (fun l h => rates l (List.mem_cons_of_mem _ h))
    simp only [FullAllocation.weight, lots, List.map_cons, List.sum_cons, Lot.piece] at rest ⊢
    rw [rateEq, Nat.add_mul, rest]

theorem Run.inventory {rate cap : Nat} {book : List Bid} {wins : List Lot} {remaining stored : Nat}
    (run : Run rate cap book wins remaining stored) (positive : 0 < rate) :
    (Root.cohort stored wins).Represented := by
  obtain ⟨remainingEq, storedEq, _, spec⟩ := run.balance
  exact ⟨by rw [storedEq, remainingEq, weighted_lots (fun lot h => (spec lot h).2)],
    fun lot h => ⟨(spec lot h).1, (spec lot h).2 ▸ positive⟩⟩

#print axioms prefix_fills
#print axioms installed_lots
#print axioms winners_spec
#print axioms Marginal.bounds
#print axioms Run.balance
#print axioms removed_bid
#print axioms weighted_lots
#print axioms Run.inventory

end Inv12.FreezeInventory
