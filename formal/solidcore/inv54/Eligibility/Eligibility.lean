import Inv54Catalogue

set_option autoImplicit false

namespace Inv54.Eligibility
open Inv51

structure Terms where
  lotValue : Nat
  originalCap : Nat
  inventory : Nat
  lotPositive : 0 < lotValue

structure Bid where
  owner : Nat
  minimum : Nat
  lots : Nat

def Bid.entry (bid : Bid) (key : Nat) : Entry := (key, bid.minimum, bid.lots)

structure OpenBook where
  book : Auction
  bids : Nat → Option Bid
  settled : Nat → Bool

def empty : OpenBook := ⟨genesis, fun _ => none, fun _ => false⟩

def OpenBook.admit (s : OpenBook) (bid : Bid) : OpenBook :=
  let key := s.book.bidCount + 1
  ⟨⟨key, s.book.root.insert (bid.entry key)⟩,
    fun k => if k = key then some bid else s.bids k,
    fun k => if k = key then false else s.settled k⟩

def OpenBook.refund (s : OpenBook) (key : Nat) : OpenBook :=
  { s with settled := fun k => if k = key then true else s.settled k }

def OpenBook.entries (s : OpenBook) : List Entry := s.book.root.erase.entries

/-- Order-relevant effects between committed open cuts. The admission premises
are successful source checks. External checks can further restrict these steps. -/
inductive Step (terms : Terms) : OpenBook → OpenBook → Prop
  | submit (s : OpenBook) (bid : Bid) :
      0 < bid.minimum → 0 < bid.lots →
      bid.lots ≤ lotLimit / terms.lotValue → s.book.bidCount < bidLimit →
      (s.admit bid).book.root.lots ≤ lotLimit → Step terms s (s.admit bid)
  | refund (s : OpenBook) (key : Nat) : Step terms s (s.refund key)
  | unchanged (s : OpenBook) : Step terms s s

def commit (s attempted : OpenBook) (success : Bool) : OpenBook :=
  if success then attempted else s

theorem rollback (s attempted : OpenBook) : commit s attempted false = s := rfl

inductive History (terms : Terms) (first : OpenBook) : OpenBook → Prop
  | refl : History terms first first
  | next {s t : OpenBook} : History terms first s → Step terms s t → History terms first t

theorem History.append {terms : Terms} {a b c : OpenBook} (first : History terms a b)
    (tail : History terms b c) : History terms a c := by
  induction tail with
  | refl => exact first
  | next _ step ih => exact .next ih step

structure Facts (terms : Terms) (s : OpenBook) : Prop where
  tree : Invariant s.book
  rows : ∀ key minimum lots,
    (key, minimum, lots) ∈ s.entries ↔
      ∃ bid, s.bids key = some bid ∧ bid.minimum = minimum ∧ bid.lots = lots
  admitted : ∀ key bid, s.bids key = some bid →
    0 < bid.minimum ∧ 0 < bid.lots ∧ bid.lots * terms.lotValue ≤ lotLimit

private theorem empty_facts (terms : Terms) : Facts terms empty := by
  refine ⟨reachable_invariant .genesis, ?_, ?_⟩
  · simp [empty, genesis, OpenBook.entries, Stored.erase, Tree.entries]
  · simp [empty]

private theorem sum_perm {a b : List Nat} (perm : a.Perm b) : a.sum = b.sum := by
  induction perm with
  | nil => rfl
  | cons _ _ ih => simp [ih]
  | swap => simp [Nat.add_left_comm]
  | trans _ _ left right => exact left.trans right

private theorem rank_add (target added : Entry) {before after : List Entry}
    (perm : after.Perm (added :: before)) :
    rank target after = rank target before +
      (if precedes added target then added.2.2 else 0) := by
  unfold rank demand
  rw [sum_perm ((perm.filter _).map _)]
  by_cases earlier : precedes added target <;> simp [earlier, Nat.add_comm]

private theorem Step.facts {terms : Terms} {s t : OpenBook} (step : Step terms s t)
    (facts : Facts terms s) :
    Facts terms t ∧ ∀ key bid, s.bids key = some bid →
      t.bids key = some bid ∧ rank (bid.entry key) s.entries ≤ rank (bid.entry key) t.entries := by
  cases step with
  | unchanged => exact ⟨facts, fun _ _ read => ⟨read, Nat.le_refl _⟩⟩
  | refund => exact ⟨⟨facts.tree, facts.rows, facts.admitted⟩, fun _ _ read => ⟨read, Nat.le_refl _⟩⟩
  | submit bid pricePos lotsPos escrow countBound rootBound =>
    let key := s.book.bidCount + 1
    have success : s.book.submit bid.minimum bid.lots = some (s.admit bid).book := by
      unfold Auction.submit
      exact ite_eq_left ⟨countBound, lotsPos, rootBound⟩
    obtain ⟨_, tree, root, _, _, _, _, ids, _⟩ := facts.tree
    have oldRows : s.entries = tree.entries := by
      simp only [OpenBook.entries, root, (encoded_metadata tree).1]
    have perm : (s.admit bid).entries.Perm (bid.entry key :: s.entries) := by
      change (s.book.root.insert (bid.entry key)).erase.entries.Perm _
      rw [root, encoded_insert, (encoded_metadata _).1, oldRows]
      exact insert_entries _ _
    have unused : ∀ p n, (key, p, n) ∉ s.entries := by
      intro p n mem
      rw [oldRows] at mem
      have bound := (ids _ mem).2
      exact Nat.not_succ_le_self _ bound
    have noRow : ∀ old, s.bids key ≠ some old := by
      intro old read
      exact unused _ _ ((facts.rows key old.minimum old.lots).mpr ⟨old, read, rfl, rfl⟩)
    refine ⟨⟨submit_preserves _ _ _ _ facts.tree success, ?_, ?_⟩, ?_⟩
    · intro k p n
      rw [perm.mem_iff, List.mem_cons]
      change _ ↔ ∃ b, (if k = key then some bid else s.bids k) = some b ∧ _ ∧ _
      by_cases same : k = key
      · subst k
        simp [Bid.entry, unused, eq_comm]
      · simp [Bid.entry, same, facts.rows]
    · intro k b read
      change (if k = key then some bid else s.bids k) = some b at read
      split at read
      · cases read
        exact ⟨pricePos, lotsPos, (Nat.le_div_iff_mul_le terms.lotPositive).mp escrow⟩
      · exact facts.admitted _ _ read
    · intro k b read
      have distinct : k ≠ key := fun equal => noRow b (equal ▸ read)
      refine ⟨by simpa [OpenBook.admit, key, distinct] using read, ?_⟩
      rw [rank_add _ _ perm]
      exact Nat.le_add_right _ _

theorem History.extension {terms : Terms} {s t : OpenBook} (run : History terms s t) :
    Extension s.book t.book := by
  induction run with
  | refl => exact .refl
  | next _ step ih =>
    cases step with
    | unchanged => exact ih
    | refund => exact ih
    | submit _ price lots _ count root => exact .submit ih price (ite_eq_left ⟨count, lots, root⟩)

theorem History.facts {terms : Terms} {s t : OpenBook} (run : History terms s t)
    (start : Facts terms s) :
    Facts terms t ∧ ∀ key bid, s.bids key = some bid →
      t.bids key = some bid ∧ rank (bid.entry key) s.entries ≤ rank (bid.entry key) t.entries := by
  induction run with
  | refl => exact ⟨start, fun _ _ read => ⟨read, Nat.le_refl _⟩⟩
  | next _ step ih =>
    obtain ⟨atCut, earlier⟩ := ih
    obtain ⟨atEnd, later⟩ := step.facts atCut
    exact ⟨atEnd, fun k b read =>
      let ⟨middle, h⟩ := earlier k b read
      let ⟨last, g⟩ := later k b middle
      ⟨last, Nat.le_trans h g⟩⟩

theorem History.reached {terms : Terms} {s : OpenBook} (run : History terms empty s) :
    Facts terms s := (run.facts (empty_facts terms)).1

/-- The selected mapping cell comes from a submit edge on this very history. -/
theorem returned_key {terms : Terms} {s : OpenBook} (run : History terms empty s)
    {key : Nat} {bid : Bid} (read : s.bids key = some bid) :
    ∃ prior, History terms empty prior ∧ key = prior.book.bidCount + 1 ∧
      Step terms prior (prior.admit bid) := by
  induction run with
  | refl => simp [empty] at read
  | next past step ih =>
    cases step with
    | unchanged => exact ih read
    | refund => exact ih read
    | submit added price lots escrow count root =>
      rename_i prior
      change (if key = prior.book.bidCount + 1 then some added else prior.bids key) = some bid at read
      split at read
      · rename_i same
        cases read
        exact ⟨prior, past, same, .submit prior bid price lots escrow count root⟩
      · exact ih read

/-- A nonzero owner must be at the exact full key returned by an admission.
The same bounds make the uint96 insertion key lossless. -/
theorem identity {terms : Terms} {s : OpenBook} (run : History terms empty s)
    {key : Nat} {bid : Bid} (read : s.bids key = some bid) :
    0 < key ∧ key ≤ s.book.bidCount ∧ key ≤ bidLimit ∧
      0 < bid.minimum ∧ 0 < bid.lots ∧ bid.lots * terms.lotValue ≤ lotLimit := by
  have facts := (run.facts (empty_facts terms)).1
  have member : bid.entry key ∈ s.entries := (facts.rows _ _ _).mpr ⟨bid, read, rfl, rfl⟩
  obtain ⟨count, tree, root, _, _, _, _, ids, _⟩ := facts.tree
  rw [OpenBook.entries, root, (encoded_metadata tree).1] at member
  obtain ⟨pos, bound⟩ := ids _ member
  exact ⟨pos, bound, Nat.le_trans bound count, facts.admitted _ _ read⟩

/-- The order on any two existing bids is unchanged, and an equal-price
newcomer ranks after every old bid. -/
theorem equal_price_priority {terms : Terms} {s : OpenBook}
    (run : History terms empty s) {key : Nat} {old new : Bid}
    (read : s.bids key = some old) (price : old.minimum = new.minimum) :
    precedes (old.entry key) (new.entry (s.book.bidCount + 1)) := by
  exact Or.inr ⟨price, Nat.lt_succ_of_le (identity run read).2.1⟩

/-- Logical evaluation of the open branch of the public uint256-key quote. -/
def quote (terms : Terms) (s : OpenBook) (key : Nat) : Option Nat := do
  match s.bids key with
  | none => return 0
  | some bid =>
      if bid.owner = 0 ∨ s.settled key then return 0
      else
        let ahead ← bidPrefix (bid.entry key) s.book.root
        return openRefund (bid.entry key) ahead terms.lotValue terms.originalCap terms.inventory

/-- The fresh preview's count, followed by previewBid's allocation clamp. -/
def allocation (terms : Terms) (s : OpenBook) (target : Entry) (cap floor : Nat) : Nat :=
  closeFill s.book.root target (rank target s.entries) cap terms.inventory floor

theorem allocation_threshold {terms : Terms} {s : OpenBook} (facts : Facts terms s)
    {key : Nat} {bid : Bid} (read : s.bids key = some bid) (cap floor : Nat) :
    bidPrefix (bid.entry key) s.book.root = some (rank (bid.entry key) s.entries) ∧
    (allocation terms s (bid.entry key) cap floor = 0 ↔
      capacity (bid.entry key) cap terms.inventory floor ≤ rank (bid.entry key) s.entries) := by
  let target := bid.entry key
  have member : target ∈ s.entries := (facts.rows _ _ _).mpr ⟨bid, read, rfl, rfl⟩
  have positive : ∀ b ∈ s.entries, 0 < b.2.1 ∧ 0 < b.2.2 := by
    rintro ⟨i,p,n⟩ mem
    obtain ⟨row, rowRead, rfl, rfl⟩ := (facts.rows i p n).mp mem
    exact ⟨(facts.admitted i row rowRead).1, (facts.admitted i row rowRead).2.1⟩
  obtain ⟨_, tree, root, _, sorted, _, unique, _, _⟩ := facts.tree
  simp only [OpenBook.entries, root, (encoded_metadata tree).1] at member positive ⊢
  obtain ⟨prefixRead, fundedThreshold⟩ :=
    traversals tree target member sorted unique positive cap terms.inventory floor 0
  refine ⟨prefixRead, ?_⟩
  by_cases zero : cap = 0
  · simp [allocation, root, OpenBook.entries, (encoded_metadata tree).1, closeFill,
      closeCount, capacity, zero]
  · simp only [allocation, root, OpenBook.entries, (encoded_metadata tree).1, closeFill,
      closeCount, ite_eq_right zero]
    change min (rank target tree.entries + target.2.2) (funded cap terms.inventory floor (encode tree) 0) -
      min (rank target tree.entries) (funded cap terms.inventory floor (encode tree) 0) = 0 ↔ _
    have positiveLots := (positive target member).2
    rw [← Nat.zero_add (rank target tree.entries), ← fundedThreshold]
    omega

def controllerOperands (terms : Terms) (eligible : Bool) (computedFloor : Nat) : Nat × Nat :=
  if eligible then (terms.originalCap, computedFloor) else (0, 0)

theorem catalogue {terms : Terms} {s t : OpenBook}
    (beforeQuote : History terms empty s) (later : History terms s t)
    {key : Nat} {bid : Bid} (read : s.bids key = some bid)
    (owner : bid.owner ≠ 0) (unsettled : s.settled key = false) :
    let target := bid.entry key
    let originalFill := allocation terms s target terms.originalCap 0
    ∃ amount, quote terms s key = some amount ∧
      (0 < amount ↔ min terms.originalCap (terms.inventory / bid.minimum) ≤ rank target s.entries) ∧
      (0 < amount ↔ originalFill = 0) ∧
      (originalFill = 0 → ∀ cap floor, cap ≤ terms.originalCap →
        allocation terms t target cap floor = 0) ∧
      (originalFill = 0 → ∀ eligible computedFloor,
        let operands := controllerOperands terms eligible computedFloor
        allocation terms t target operands.1 operands.2 = 0) := by
  let target := bid.entry key
  let ahead := rank target s.entries
  let limit := min terms.originalCap (terms.inventory / bid.minimum)
  have facts := (beforeQuote.facts (empty_facts terms)).1
  obtain ⟨endFacts, frame⟩ := later.facts facts
  obtain ⟨endRead, monotone⟩ := frame key bid read
  obtain ⟨prefixRead, original⟩ := allocation_threshold facts read terms.originalCap 0
  have originalCapacity : capacity target terms.originalCap terms.inventory 0 = limit := by
    simp [capacity, limit, target, Bid.entry]
  rw [originalCapacity] at original
  let amount := if ahead < limit then 0 else bid.lots * terms.lotValue
  have positive : 0 < amount ↔ limit ≤ ahead := by
    have lots := (facts.admitted key bid read).2.1
    unfold amount
    split <;> simp_all [Nat.not_lt, Nat.not_le, Nat.mul_pos lots terms.lotPositive]
  have persists (zero : allocation terms s target terms.originalCap 0 = 0)
      (cap floor : Nat) (smaller : cap ≤ terms.originalCap) :
      allocation terms t target cap floor = 0 := by
    apply (allocation_threshold endFacts endRead cap floor).2.mpr
    have price := (facts.admitted key bid read).1
    have divBound := Nat.div_le_div_left (a := terms.inventory)
      (Nat.le_max_left bid.minimum floor) price
    have shrinks : capacity target cap terms.inventory floor ≤ limit :=
      Nat.le_min.mpr ⟨Nat.le_trans (Nat.min_le_left _ _) smaller,
        Nat.le_trans (Nat.min_le_right _ _) divBound⟩
    exact Nat.le_trans shrinks (Nat.le_trans (original.mp zero) monotone)
  refine ⟨amount, ?_, positive, positive.trans original.symm, persists, ?_⟩
  · simp [quote, read, owner, unsettled, prefixRead, openRefund, originalCapacity,
      amount, ahead, target]
    rfl
  · intro zero eligible floor
    cases eligible
    · exact persists zero 0 0 (Nat.zero_le _)
    · exact persists zero terms.originalCap floor (Nat.le_refl _)

end Inv54.Eligibility

#print axioms Inv54.Eligibility.rollback
#print axioms Inv54.Eligibility.History.append
#print axioms Inv54.Eligibility.History.facts
#print axioms Inv54.Eligibility.History.extension
#print axioms Inv54.Eligibility.returned_key
#print axioms Inv54.Eligibility.identity
#print axioms Inv54.Eligibility.equal_price_priority
#print axioms Inv54.Eligibility.allocation_threshold
#print axioms Inv54.Eligibility.catalogue
