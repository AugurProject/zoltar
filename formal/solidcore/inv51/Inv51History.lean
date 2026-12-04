import Inv51Stored

namespace Inv51

/-- Largest uint96 value, the cap on `bidCount` and therefore on bid IDs. -/
def bidLimit : Nat := 2^96 - 1
/-- Largest uint128 value, the bound on total subtree lots. -/
def lotLimit : Nat := 2^128 - 1

/-- Projection of the auction state onto the bid counter and the decoded tree. -/
structure Auction where
  /-- Number of submitted bids, which is also the latest bid ID. -/
  bidCount : Nat
  /-- Decoded tree reached from the stored root ID. -/
  root : Stored

/-- Successful `submitBid` on the projection: the new bid takes ID `bidCount + 1` and is
    inserted. Fails at the uint96 ID cap, for zero lots, or when total lots would exceed
    uint128. -/
def Auction.submit (s : Auction) (price lots : Nat) : Option Auction :=
  let added := (s.bidCount + 1, price, lots)
  let root := s.root.insert added
  if s.bidCount < bidLimit ∧ 0 < lots ∧ root.lots ≤ lotLimit then
    some ⟨added.1, root⟩
  else none

/-- The tree projection of successful submissions, tree-neutral operations,
    and reverted transactions. -/
inductive Reachable : Auction → Prop
  /-- The deployed state: no bids and the empty tree. -/
  | genesis : Reachable ⟨0, .empty⟩
  /-- A successful submission from a reachable state. -/
  | submit {s next : Auction} {price lots : Nat}
      (previous : Reachable s) (success : s.submit price lots = some next) : Reachable next
  /-- A reverted or tree-neutral operation. -/
  | unchanged {s : Auction} (previous : Reachable s) : Reachable s

/-- INV-51: storage encodes a balanced, strictly ordered tree with exact caches, one node per
    bid, distinct positive IDs up to the counter, and total lots within uint128. -/
structure Invariant (s : Auction) : Prop where
  /-- The counter stays within the uint96 ID cap. -/
  countBound : s.bidCount ≤ bidLimit
  /-- A logical tree, encoded exactly by the stored root, that satisfies the shape, order, ID
      and weight conditions. -/
  witness : ∃ t : Tree, s.root = encode t ∧ t.balanced ∧ t.ordered ∧
    t.size = s.bidCount ∧ (t.entries.map Prod.fst).Nodup ∧
    (∀ e ∈ t.entries, 0 < e.1 ∧ e.1 ≤ s.bidCount) ∧ t.weight ≤ lotLimit

theorem submit_preserves (s next : Auction) (price lots : Nat)
    (inv : Invariant s) (success : s.submit price lots = some next) : Invariant next := by
  obtain ⟨_, t, root, balance, sorted, count, unique, ids, _⟩ := inv
  let x : Entry := (s.bidCount + 1, price, lots)
  have fresh : ∀ b ∈ t.entries, b.1 ≠ x.1 := by
    intro b hb
    have := (ids b hb).2
    change b.1 ≠ s.bidCount + 1
    omega
  unfold Auction.submit at success
  change (if s.bidCount < bidLimit ∧ 0 < lots ∧ (s.root.insert x).lots ≤ lotLimit then
    some ⟨x.1, s.root.insert x⟩ else none) = some next at success
  split at success
  · rename_i guard
    have same := Option.some.inj success
    subst next
    rw [root, encoded_insert] at guard ⊢
    have perm := insert_entries x t
    refine ⟨by exact guard.1, insert x t, rfl, (insert_growth x t balance).1,
      insert_ordered x t sorted fresh, by rw [insert_size, count], ?_, ?_, ?_⟩
    · apply (perm.map Prod.fst).nodup_iff.mpr
      apply List.nodup_cons.mpr
      refine ⟨?_,unique⟩
      intro hx
      obtain ⟨e,he,hid⟩ := List.mem_map.mp hx
      exact fresh e he hid
    · intro e he
      rcases List.mem_cons.mp (perm.mem_iff.mp he) with h | h
      · subst e
        change 0 < s.bidCount + 1 ∧ s.bidCount + 1 ≤ s.bidCount + 1
        omega
      · have bounds := ids e h
        change 0 < e.1 ∧ e.1 ≤ s.bidCount + 1
        omega
    · exact (encoded_metadata (insert x t)).2.2 ▸ guard.2.2
  · cases success

theorem reachable_invariant {s : Auction} (h : Reachable s) : Invariant s := by
  induction h with
  | genesis =>
    refine ⟨by decide, .empty, rfl, trivial, by simp [Tree.ordered, Tree.entries], rfl,
      by simp [Tree.entries], ?_, by decide⟩
    simp [Tree.entries]
  | submit _ success IH => exact submit_preserves _ _ _ _ IH success
  | unchanged _ IH => exact IH

theorem catalogue {s : Auction} (h : Reachable s) :
    s.root.valid ∧ s.root.erase.ordered ∧ s.root.height ≤ 137 := by
  obtain ⟨cap, t, root, balance, sorted, count, _⟩ := reachable_invariant h
  rw [root, (encoded_metadata t).1, (encoded_metadata t).2.1]
  exact ⟨encoded_valid t balance, sorted, maximum_height t balance (count ▸ cap)⟩

end Inv51
