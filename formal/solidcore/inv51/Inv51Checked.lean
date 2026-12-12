import Inv51History

namespace Inv51

/-- Solidity computes the guard addition and refresh height as uint8 and
    widens the first lot addend to uint256 before summing. -/
theorem refresh_widths (leftHeight rightHeight leftLots ownLots rightLots : Nat)
    (leftRoom : leftHeight ≤ 254) (rightRoom : rightHeight ≤ 254)
    (leftFits : leftLots ≤ lotLimit) (ownFits : ownLots ≤ lotLimit)
    (rightFits : rightLots ≤ lotLimit) :
    leftHeight + 1 < 2^8 ∧ rightHeight + 1 < 2^8 ∧
    max leftHeight rightHeight + 1 < 2^8 ∧
    leftLots + ownLots < 2^256 ∧ leftLots + ownLots + rightLots < 2^256 := by
  unfold lotLimit at *
  omega

/-- The first refresh of either rotation sums a subset of the original
    subtree's lots. The second sums the entire subtree. -/
theorem rotation_weights (a b : Entry) (l m r : Tree) (total : l.weight + a.2.2 + m.weight + b.2.2 + r.weight ≤ lotLimit) :
    (branch a l m).weight ≤ lotLimit ∧ (branch b m r).weight ≤ lotLimit ∧
    (branch a l (branch b m r)).weight ≤ lotLimit ∧
    (branch b (branch a l m) r).weight ≤ lotLimit := by
  simp only [Tree.weight]
  omega

theorem submission_weight_guard (s : Auction) (t : Tree) (root : s.root = encode t)
    (price lots : Nat) :
    (s.root.insert (s.bidCount + 1, price, lots)).lots = t.weight + lots := by
  rw [root, encoded_insert, (encoded_metadata _).2.2, insert_weight]

end Inv51
