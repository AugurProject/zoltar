import RankedBook
import OrdinalPrices
import Inv54Catalogue

set_option autoImplicit false

namespace Inv18.Book.StorageRows

open Inv51 Inv51.Storage FixedPrefix
open Inv54.BidPrefix (Represents rootId leftId rightId rawLots)
open Inv18.OrdinalPrices (selectedMinimum selectedMinimum_spec represented_table)

def lots (base : MappingBase) (memory : Memory) (key : Nat) : Nat :=
  bidWeight base memory (BitVec.ofNat 96 key)

def price (base : MappingBase) (memory : Memory) (key : Nat) : Nat :=
  Inv54.BidPrefix.price base memory (BitVec.ofNat 96 key)

def cache (base : MappingBase) (memory : Memory) (key : Nat) : Nat :=
  rawLots base memory (BitVec.ofNat 96 key)

/-- Collect the physical IDs by following the decoded child pointers.
    The zero cursor terminates traversal without reading its links. -/
def inorderIds (base : MappingBase) (memory : Memory) : Nat → Id → List Nat
  | 0, _ => []
  | fuel + 1, id =>
    if id = 0 then []
    else inorderIds base memory fuel (leftId base memory id) ++ [id.toNat] ++
      inorderIds base memory fuel (rightId base memory id)

/-- A single table, indexed by natural views of the packed node IDs. -/
def inorder (base : MappingBase) (memory : Memory) (fuel key : Nat) : List Nat :=
  inorderIds base memory fuel (BitVec.ofNat 96 key)

theorem inorderIds_eq {base : MappingBase} {memory : Memory} {id : Id} {t : Tree}
    (represented : Represents base memory id t) {fuel : Nat} (enough : t.height ≤ fuel) :
    inorderIds base memory fuel id = t.entries.map Prod.fst := by
  induction t generalizing id fuel with
  | empty =>
    have zero := represented.1
    cases fuel <;> simp [inorderIds, zero, Tree.entries]
  | node i p n l r hl hr =>
    obtain ⟨live, key, _, _, _, left, right⟩ := represented
    simp only [Tree.height] at enough
    cases fuel with
    | zero => omega
    | succ fuel =>
      have leftFuel : l.height ≤ fuel := by omega
      have rightFuel : r.height ≤ fuel := by omega
      simp only [inorderIds, ite_eq_right live, key, Tree.entries, List.map_append, List.map_cons,
        List.map_nil, hl left leftFuel, hr right rightFuel]

theorem inorderIds_fuel_independent {base : MappingBase} {memory : Memory} {id : Id} {t : Tree}
    (represented : Represents base memory id t) {first second : Nat}
    (firstEnough : t.height ≤ first) (secondEnough : t.height ≤ second) :
    inorderIds base memory first id = inorderIds base memory second id :=
  (inorderIds_eq represented firstEnough).trans (inorderIds_eq represented secondEnough).symm

/-- All recursive rows share the same fuel and storage tables. -/
theorem rows_of_represents {base : MappingBase} {memory : Memory} {id : Id} {t : Tree}
    (represented : Represents base memory id t) {fuel : Nat} (enough : t.height ≤ fuel)
    (positive : ∀ bid ∈ t.entries, 0 < bid.2.1 ∧ 0 < bid.2.2) :
    Rows (inorder base memory fuel) (lots base memory) (price base memory) (cache base memory) t := by
  induction t generalizing id with
  | empty =>
    obtain ⟨zero, cached⟩ := represented
    subst id
    exact ⟨inorderIds_eq (show Represents base memory 0 .empty from ⟨rfl, cached⟩) enough, cached⟩
  | node i p n l r hl hr =>
    obtain ⟨live, key, minimum, amount, cached, left, right⟩ := represented
    have rootMember : (i, p, n) ∈ (Tree.node i p n l r).entries := by simp [Tree.entries]
    have ⟨pricePos, lotsPos⟩ := positive _ rootMember
    have asId : BitVec.ofNat 96 i = id := by rw [← key]; simp
    have nonzero : i ≠ 0 := by
      intro zero
      exact live (by simpa [zero] using asId.symm)
    have listing := inorderIds_eq
      (show Represents base memory id (.node i p n l r) from
        ⟨live, key, minimum, amount, cached, left, right⟩) enough
    simp only [Tree.height] at enough
    refine ⟨nonzero, lotsPos, pricePos, ?_, ?_, ?_, ?_, hl left (by omega) ?_,
      hr right (by omega) ?_⟩
    · simpa only [lots, asId] using amount
    · simpa only [price, asId] using minimum
    · simpa only [inorder, asId, Tree.entries, List.map_append, List.map_cons, List.map_nil]
        using listing
    · simpa only [cache, asId] using cached
    · intro bid member
      exact positive bid (by simp [Tree.entries, member])
    · intro bid member
      exact positive bid (by simp [Tree.entries, member])

/-- The order-relevant admission history supplies reachability and entry
    positivity. The price guard comes from INV54 and the lot guard from INV51. -/
theorem admission_facts {s : Auction} (history : Inv54.Extension Inv54.genesis s) :
    Reachable s ∧ (∀ bid ∈ s.root.erase.entries, 0 < bid.2.1 ∧ 0 < bid.2.2) := by
  induction history with
  | refl => exact ⟨.genesis, by simp [Inv54.genesis, Stored.erase, Tree.entries]⟩
  | @submit previous next p n _ pricePos success ih =>
    obtain ⟨previousReachable, previousPositive⟩ := ih
    refine ⟨.submit previousReachable success, ?_⟩
    obtain ⟨_, t, root, _⟩ := reachable_invariant previousReachable
    let added : Entry := (previous.bidCount + 1, p, n)
    change (if previous.bidCount < bidLimit ∧ 0 < n ∧
        (previous.root.insert added).lots ≤ lotLimit then
        some ⟨added.1, previous.root.insert added⟩ else none) = some next at success
    split at success
    · rename_i guard
      cases success
      simp only [root, encoded_insert, (encoded_metadata _).1] at previousPositive ⊢
      intro bid member
      rcases List.mem_cons.mp ((insert_entries added t).mem_iff.mp member) with rfl | old
      · exact ⟨pricePos, guard.2.1⟩
      · exact previousPositive bid old
    · cases success

/-- The reachable, represented root and all its descendants fit one budget. -/
theorem represented_rows {base : MappingBase} {memory : Memory} {s : Auction}
    (reachable : Reachable s)
    (represented : Represents base memory (rootId memory) s.root.erase)
    (positive : ∀ bid ∈ s.root.erase.entries, 0 < bid.2.1 ∧ 0 < bid.2.2) {fuel : Nat}
    (enough : s.root.height ≤ fuel) :
    Rows (inorder base memory fuel) (lots base memory) (price base memory) (cache base memory)
      s.root.erase := by
  obtain ⟨_, t, root, _⟩ := reachable_invariant reachable
  rw [root, (encoded_metadata t).1] at represented positive ⊢
  rw [root, (encoded_metadata t).2.1] at enough
  exact rows_of_represents represented enough positive

/-- Bridge from the represented book to the abstract greatest-prefix theorem
    at the ordinal minima of that same book. The funded result is the INV54
    natural-number model on the reachable stored root. -/
theorem represented_funded_greatest {base : MappingBase} {memory : Memory} {s : Auction}
    (history : Inv54.Extension Inv54.genesis s)
    (represented : Represents base memory (rootId memory) s.root.erase)
    (cap inventory floor : Nat) :
    let priceAt := selectedMinimum s.root.erase.entries
    let result := Inv54.funded cap inventory floor s.root 0
    PrefixFeasible s.root.erase.weight cap inventory floor priceAt result ∧
      ∀ n, PrefixFeasible s.root.erase.weight cap inventory floor priceAt n → n ≤ result := by
  obtain ⟨reachable, positive⟩ := admission_facts history
  have rows := represented_rows reachable represented positive (Nat.le_refl s.root.height)
  have ⟨listing, _, demand, valid⟩ := row_facts s.root.erase rows
  obtain ⟨prices, sorted⟩ := selectedMinimum_spec _ _ _ (Inv51.catalogue reachable).2.1
    (represented_table represented)
  have greatest := funded_greatest _ _ _ _ _ _ cap inventory floor valid
    (listing.symm ▸ prices) (listing.symm ▸ sorted)
  have funded := funded_eq s.root.erase rows cap inventory floor 0
  obtain ⟨_, t, root, _⟩ := reachable_invariant reachable
  have encoded : encode s.root.erase = s.root := by rw [root, (encoded_metadata t).1]
  rw [funded, encoded, listing, demand] at greatest
  exact greatest

end Inv18.Book.StorageRows

#print axioms Inv18.Book.StorageRows.inorderIds_fuel_independent
#print axioms Inv18.Book.StorageRows.rows_of_represents
#print axioms Inv18.Book.StorageRows.admission_facts
#print axioms Inv18.Book.StorageRows.represented_rows
#print axioms Inv18.Book.StorageRows.represented_funded_greatest
