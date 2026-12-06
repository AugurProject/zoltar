import Inv54Book

set_option autoImplicit false

namespace Inv54
open Inv51

/-- Order-relevant history of one auction. Settlements and other book-neutral
    operations project to stuttering. Successful admissions may have additional
    guards, but must have a positive minimum and take the INV-51 submit step. -/
inductive Extension (initial : Auction) : Auction → Prop
  | refl : Extension initial initial
  | submit {s next : Auction} {price lots : Nat} :
      Extension initial s → 0 < price → s.submit price lots = some next →
      Extension initial next

def genesis : Auction := ⟨0, .empty⟩

private theorem submit_entries {s next : Auction} {price lots : Nat}
    (inv : Invariant s) (success : s.submit price lots = some next) :
    next.root.erase.entries.Perm ((s.bidCount + 1, price, lots) :: s.root.erase.entries) ∧
    0 < lots := by
  obtain ⟨_, t, root, _⟩ := inv
  let added : Entry := (s.bidCount + 1, price, lots)
  change (if s.bidCount < bidLimit ∧ 0 < lots ∧ (s.root.insert added).lots ≤ lotLimit then
    some ⟨added.1, s.root.insert added⟩ else none) = some next at success
  split at success
  · rename_i guard
    cases success
    rw [root, encoded_insert, (encoded_metadata _).1, (encoded_metadata t).1]
    exact ⟨insert_entries added t, guard.2.1⟩
  · cases success

private theorem perm_sum {a b : List Nat} (h : a.Perm b) : a.sum = b.sum := by
  induction h with
  | nil => rfl
  | cons _ _ ih => simp [List.sum_cons, ih]
  | swap => simp [List.sum_cons, Nat.add_left_comm]
  | trans _ _ left right => exact left.trans right

private theorem rank_perm (target : Entry) {a b : List Entry} (h : a.Perm b) :
    rank target a = rank target b :=
  perm_sum ((h.filter _).map _)

private theorem prefix_mono (target added : Entry) (entries : List Entry) :
    rank target entries ≤ rank target (added :: entries) := by
  by_cases earlier : precedes added target <;> simp [rank, demand, earlier]

private theorem openRefund_positive_iff (ahead size lotValue limit : Nat)
    (sizePos : 0 < size) (lotPos : 0 < lotValue) :
    0 < (if ahead < limit then 0 else size * lotValue) ↔ limit ≤ ahead := by
  split <;> simp_all [Nat.not_lt, Nat.not_le]

def openRefund (bid : Entry) (ahead lotValue originalCap inventory : Nat) : Nat :=
  if ahead < capacity bid originalCap inventory 0 then 0 else bid.2.2 * lotValue

def closeCount (root : Stored) (cap inventory floor : Nat) : Nat :=
  if cap = 0 then 0 else funded cap inventory floor root 0

def closeFill (root : Stored) (bid : Entry) (ahead cap inventory floor : Nat) : Nat :=
  let count := closeCount root cap inventory floor
  min (ahead + bid.2.2) count - min ahead count

private theorem Extension.represented {s u : Auction} (h : Extension s u)
    (inv : Invariant s) (positive : ∀ b ∈ s.root.erase.entries, 0 < b.2.1 ∧ 0 < b.2.2) :
    Invariant u ∧ (∀ b ∈ u.root.erase.entries, 0 < b.2.1 ∧ 0 < b.2.2) ∧
    ∀ b ∈ s.root.erase.entries, b ∈ u.root.erase.entries ∧
      rank b s.root.erase.entries ≤ rank b u.root.erase.entries := by
  induction h with
  | refl => exact ⟨inv, positive, fun _ mem => ⟨mem, Nat.le_refl _⟩⟩
  | @submit previous next price lots _ pricePos success ih =>
    obtain ⟨stepInv, stepPos, frame⟩ := ih
    obtain ⟨perm, lotsPos⟩ := submit_entries stepInv success
    refine ⟨Inv51.submit_preserves _ _ _ _ stepInv success, ?_, ?_⟩
    · intro b mem
      rcases List.mem_cons.mp (perm.mem_iff.mp mem) with rfl | old
      · exact ⟨pricePos, lotsPos⟩
      · exact stepPos b old
    · intro b mem
      obtain ⟨old, monotone⟩ := frame b mem
      refine ⟨perm.mem_iff.mpr (List.mem_cons_of_mem _ old), ?_⟩
      rw [rank_perm b perm]
      exact Nat.le_trans monotone (prefix_mono _ _ _)

private theorem closeFill_zero_iff (t : Tree) (bid : Entry) (cap inventory floor : Nat)
    (sizePos : 0 < bid.2.2)
    (excluded : funded cap inventory floor (encode t) 0 ≤ rank bid t.entries ↔
      capacity bid cap inventory floor ≤ rank bid t.entries) :
    closeFill (encode t) bid (rank bid t.entries) cap inventory floor = 0 ↔
      capacity bid cap inventory floor ≤ rank bid t.entries := by
  by_cases zero : cap = 0
  · simp [closeFill, closeCount, capacity, zero]
  · unfold closeFill closeCount
    rw [ite_eq_right zero]
    let count := funded cap inventory floor (encode t) 0
    let ahead := rank bid t.entries
    have zeroFill : min (ahead + bid.2.2) count - min ahead count = 0 ↔ count ≤ ahead := by
      omega
    exact zeroFill.trans excluded

/-- Both INV-54 clauses for existing bids in the represented open branch.
    Both closes use the same inventory. The later close admits every smaller
    cap and every natural floor, including zero, independently of settlement. -/
theorem catalogue {s u : Auction} (initialHistory : Extension genesis s) (later : Extension s u)
    (bid : Entry) (member : bid ∈ s.root.erase.entries)
    (lotValue originalCap inventory laterCap laterFloor : Nat)
    (lotPos : 0 < lotValue) (smaller : laterCap ≤ originalCap) :
    ∃ aheadNow aheadLater,
      bidPrefix bid s.root = some aheadNow ∧ bidPrefix bid u.root = some aheadLater ∧
      (0 < openRefund bid aheadNow lotValue originalCap inventory ↔
        closeFill s.root bid aheadNow originalCap inventory 0 = 0) ∧
      (closeFill s.root bid aheadNow originalCap inventory 0 = 0 →
        closeFill u.root bid aheadLater laterCap inventory laterFloor = 0) := by
  have genesisInv : Invariant genesis := reachable_invariant Reachable.genesis
  obtain ⟨initialInv, initialPos, _⟩ := initialHistory.represented genesisInv (by
    simp [genesis, Stored.erase, Tree.entries])
  obtain ⟨laterInv, laterPos, preserves⟩ := later.represented initialInv initialPos
  obtain ⟨laterMem, monotone⟩ := preserves bid member
  obtain ⟨_, t, root, _, sorted, _, unique, _⟩ := initialInv
  obtain ⟨_, v, rootLater, _, sortedLater, _, uniqueLater, _⟩ := laterInv
  rw [root, (encoded_metadata t).1] at member initialPos monotone
  rw [rootLater, (encoded_metadata v).1] at laterMem laterPos monotone
  obtain ⟨nowPrefix, nowExcluded⟩ :=
    traversals t bid member sorted unique initialPos originalCap inventory 0 0
  obtain ⟨laterPrefix, laterExcluded⟩ :=
    traversals v bid laterMem sortedLater uniqueLater laterPos laterCap inventory laterFloor 0
  have ⟨pricePos, sizePos⟩ := initialPos bid member
  have nowFill := closeFill_zero_iff t bid originalCap inventory 0 sizePos
    (by simpa only [Nat.zero_add] using nowExcluded)
  have laterFill := closeFill_zero_iff v bid laterCap inventory laterFloor sizePos
    (by simpa only [Nat.zero_add] using laterExcluded)
  rw [root, rootLater]
  refine ⟨_, _, nowPrefix, laterPrefix, ?_, ?_⟩
  · exact (openRefund_positive_iff _ _ _ _ sizePos lotPos).trans nowFill.symm
  · intro excluded
    apply laterFill.mpr
    have old := nowFill.mp excluded
    have divBound := Nat.div_le_div_left (a := inventory)
      (Nat.le_max_left bid.2.1 laterFloor) pricePos
    unfold capacity at *
    simp only [Nat.max_zero] at old
    omega

end Inv54
