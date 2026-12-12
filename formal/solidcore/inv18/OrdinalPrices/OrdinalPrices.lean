import LotAt
import GreatestPrefix

set_option autoImplicit false

namespace Inv18.OrdinalPrices
open Inv51 Inv51.Storage Inv54
open Inv54.BidPrefix (Represents rootId rawLots price)
open Inv18.LotAt (select select_iff)
open FixedPrefix (lotSum)

/-- The bid table supplies the same lot count and minimum as each inorder entry. -/
def TableConsistent (entries : List Entry) (bidLots limit : Nat → Nat) : Prop :=
  ∀ bid ∈ entries, bidLots bid.1 = bid.2.2 ∧ limit bid.1 = bid.2.1

/-- The selected bid's minimum. The default is outside the positive in-range domain. -/
def selectedMinimum (entries : List Entry) (ordinal : Nat) : Nat :=
  ((select ordinal entries).map (fun bid => bid.2.1)).getD 0

private theorem lotSum_ids (entries : List Entry) (bidLots : Nat → Nat)
    (consistent : ∀ bid ∈ entries, bidLots bid.1 = bid.2.2) :
    lotSum bidLots (entries.map Prod.fst) = demand entries := by
  induction entries with
  | nil => rfl
  | cons bid tail ih =>
    have tailSum := ih (fun b h => consistent b (List.mem_cons_of_mem _ h))
    simpa [lotSum, demand, consistent bid List.mem_cons_self] using
      congrArg (bid.2.2 + ·) tailSum

private theorem rank_at_split (earlier later : List Entry) (bid : Entry)
    (sorted : (earlier ++ bid :: later).Pairwise precedes) :
    rank bid (earlier ++ bid :: later) = demand earlier := by
  have across := (List.pairwise_append.mp sorted).2.2
  have heads := (List.pairwise_cons.mp (List.pairwise_append.mp sorted).2.1).1
  have allEarlier : earlier.filter (fun b => decide (precedes b bid)) = earlier :=
    List.filter_eq_self.mpr fun b h => decide_eq_true (across b h bid List.mem_cons_self)
  have noLater : later.filter (fun b => decide (precedes b bid)) = [] := by
    apply List.eq_nil_iff_forall_not_mem.mpr
    intro b member
    obtain ⟨inLater, earlierBid⟩ := List.mem_filter.mp member
    have forward := heads b inLater
    have backward := of_decide_eq_true earlierBid
    unfold precedes before at forward backward
    omega
  have self : ¬ precedes bid bid := by simp [precedes, before]
  simp [rank, allEarlier, noLater, self]

private theorem select_exists (entries : List Entry) (ordinal : Nat)
    (positive : 0 < ordinal) (inRange : ordinal ≤ demand entries) :
    ∃ bid, select ordinal entries = some bid := by
  induction entries generalizing ordinal with
  | nil => simp [demand] at inRange; omega
  | cons bid tail ih =>
    rw [select]
    split
    · exact ⟨bid, rfl⟩
    · change ordinal ≤ bid.2.2 + demand tail at inRange
      exact ih _ (by omega) (by omega)

private theorem selected_order (entries : List Entry) (sorted : entries.Pairwise precedes)
    {i j : Nat} {a b : Entry} (positive : 0 < i) (order : i ≤ j)
    (atI : select i entries = some a) (atJ : select j entries = some b) :
    a.2.1 ≤ b.2.1 := by
  induction entries generalizing i j with
  | nil => simp [select] at atI
  | cons head tail ih =>
    obtain ⟨beforeTail, sortedTail⟩ := List.pairwise_cons.mp sorted
    by_cases inHead : j ≤ head.2.2
    · have alsoHead := Nat.le_trans order inHead
      simp [select, inHead, alsoHead] at atI atJ
      simp [← atI, ← atJ]
    · simp only [select, ite_eq_right inHead] at atJ
      by_cases firstHead : i ≤ head.2.2
      · simp [select, firstHead] at atI
        have member := ((select_iff tail sortedTail _ (by omega) b).mp atJ).1
        have forward := beforeTail b member
        rw [← atI]
        unfold precedes before at forward
        omega
      · simp only [select, ite_eq_right firstHead] at atI
        exact ih sortedTail (by omega) (by omega) atI atJ

/-- A canonical table and sorted entries supply both price hypotheses of
    FixedPrefix.funded_greatest for the inorder list of bid IDs. -/
theorem selectedMinimum_spec (entries : List Entry) (bidLots limit : Nat → Nat)
    (sorted : entries.Pairwise precedes) (consistent : TableConsistent entries bidLots limit) :
    FixedPrefix.OrdinalPrices (entries.map Prod.fst) bidLots limit (selectedMinimum entries) ∧
    (∀ {i j : Nat}, 0 < i → i ≤ j → j ≤ lotSum bidLots (entries.map Prod.fst) →
      selectedMinimum entries i ≤ selectedMinimum entries j) := by
  constructor
  · intro earlier later id ordinal bookEq lower upper
    obtain ⟨prior, rest, entriesEq, priorEq, restEq⟩ := List.map_eq_append_iff.mp bookEq
    obtain ⟨bid, suffix, rfl, idEq, _⟩ := List.map_eq_cons_iff.mp restEq
    have prefixMember : ∀ b ∈ prior, b ∈ entries := by
      intro b member
      exact entriesEq ▸ List.mem_append_left _ member
    have bidMember : bid ∈ entries := entriesEq ▸ List.mem_append_right _ List.mem_cons_self
    obtain ⟨lotsEq, priceEq⟩ := consistent bid bidMember
    have earlierLots : lotSum bidLots earlier = demand prior := by
      rw [← priorEq]
      exact lotSum_ids prior bidLots (fun b h => (consistent b (prefixMember b h)).1)
    have rankEq : rank bid entries = demand prior := by
      rw [entriesEq]
      exact rank_at_split prior suffix bid (entriesEq ▸ sorted)
    have selected := (select_iff entries sorted ordinal (by omega) bid).mpr
      ⟨bidMember, by omega, by rw [← idEq, lotsEq] at upper; omega⟩
    simp [selectedMinimum, selected, ← idEq, priceEq]
  · intro i j positive order inRange
    rw [lotSum_ids entries bidLots (fun b h => (consistent b h).1)] at inRange
    obtain ⟨a, atI⟩ := select_exists entries i positive (Nat.le_trans order inRange)
    obtain ⟨b, atJ⟩ := select_exists entries j (by omega) inRange
    simpa [selectedMinimum, atI, atJ] using selected_order entries sorted positive order atI atJ

/-- The represented packed bid table supplies both canonical fields on every entry. -/
theorem represented_table {base : MappingBase} {memory : Memory} {id : Id} {t : Tree}
    (represented : Represents base memory id t) :
    TableConsistent t.entries
      (fun key => bidWeight base memory (BitVec.ofNat 96 key))
      (fun key => price base memory (BitVec.ofNat 96 key)) := by
  intro bid member
  induction t generalizing id with
  | empty => simp [Tree.entries] at member
  | node i p n l r hl hr =>
    obtain ⟨_, key, minimum, lots, _, left, right⟩ := represented
    simp only [Tree.entries, List.append_assoc, List.singleton_append, List.mem_append,
      List.mem_cons] at member
    rcases member with inLeft | rfl | inRight
    · exact hl left inLeft
    · simpa [← key] using And.intro lots minimum
    · exact hr right inRight

/-- Reading the canonical minimum at the ID returned by modeled _lotAt
    recovers the selected ordinal price on the same packed snapshot. -/
theorem represented_lotAt_price {base : MappingBase} {memory : Memory} {s : Auction}
    (reachable : Reachable s)
    (represented : Represents base memory (rootId memory) s.root.erase)
    (ordinal : Word) (positive : 0 < ordinal.toNat)
    (inRange : ordinal.toNat ≤ rawLots base memory (rootId memory))
    (fuel : Nat) (enough : s.root.height ≤ fuel) :
    ∃ result, Inv18.LotAt.run base memory fuel (rootId memory) ordinal.toNat = some result ∧
      price base memory (BitVec.ofNat 96 result.toNat) =
        selectedMinimum s.root.erase.entries ordinal.toNat := by
  obtain ⟨_, result, execution, bid, key, interval⟩ :=
    Inv18.LotAt.represented_lotAt reachable represented ordinal positive inRange fuel enough
  have covers := (interval bid).mpr rfl
  have sorted := (catalogue reachable).2.1
  have selected := (select_iff _ sorted _ positive bid).mpr covers
  refine ⟨result, execution, ?_⟩
  simpa [key, selectedMinimum, selected] using (represented_table represented bid covers.1).2

end Inv18.OrdinalPrices

#print axioms Inv18.OrdinalPrices.selectedMinimum_spec
#print axioms Inv18.OrdinalPrices.represented_table
#print axioms Inv18.OrdinalPrices.represented_lotAt_price
