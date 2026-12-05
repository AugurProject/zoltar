import History

namespace Inv10.TreeClock
open Comparison CommittedClaim

private def leaf (key stamp : Nat) : Tree := .leaf ⟨key, key⟩ stamp

-- Deleting the cohort collapses the receiver's parent and left-rotates
-- at the common root. Inserting the remaining cohort revisits the shared
-- path. The receiver changes depth and keeps the stamp from its old parent.
private def overlapping : Tree :=
  .branch 7 (.branch 9 (leaf 1 1) (leaf 2 2))
    (.branch 12 (leaf 3 3) (.branch 0 (leaf 4 4) (leaf 5 5)))

example :
    let out := do
      let (cohort, pruned) ← remove 0 [false, false] overlapping
      let after ← putBack cohort cohort.1.price true pruned
      let (receiver, rest) ← remove 0 [false, false, true] after
      pure (receiver, rows 0 (writeEpoch 2 8 (insert (⟨6, 2⟩, receiver.2) rest)))
    out = some ((⟨2, 2⟩, 9), [(⟨1, 1⟩, 9), (⟨3, 3⟩, 12), (⟨4, 4⟩, 12),
      (⟨5, 5⟩, 12), (⟨6, 2⟩, 8)]) := by
  decide

-- A left-right double rotation uses a nonzero pivot stamp. All four
-- leaf stamps are checked, including the promoted middle subtree.
example :
    let tree := Tree.branch 6 (.branch 7 (leaf 1 1) (.branch 10 (leaf 2 2) (leaf 3 3))) (leaf 4 4)
    let repaired := balance tree
    (firstKey repaired).id = 1 ∧ height repaired = 2 ∧
    rows 0 repaired = [(⟨1, 1⟩, 7), (⟨2, 2⟩, 10), (⟨3, 3⟩, 10), (⟨4, 4⟩, 6)] := by
  decide

-- After exact expiry at sealing, only later operating acceptance creates
-- observations. A healthy report between two equal adverse prices is stamped.
example :
    let (r, c, t) := canonicalCohort 5 9 10 10 [⟨9, 20, 10⟩, ⟨5, 30, 40⟩, ⟨9, 40, 50⟩]
    r.epoch = 3 ∧ c.observed = 2 ∧ r.time 3 = 40 ∧
      adverse r c 5 = 3 ∧ auctionStart r c 3 = 40 ∧ t = 40 := by
  decide

-- A healthy merge between adverse quotes resets the mutation epoch. The
-- second adverse report returns to the pre-merge price after an expiry.
example :
    let prior := record emptyReport (3 * pricePrecision) 10
    let recovery := record prior (2 * pricePrecision) 20
    let owner : Slot := ⟨2, 0, ⟨⟨1, 1⟩, pricePrecision, initialClock emptyReport, []⟩, false⟩
    let ctx : Context :=
      ⟨⟨1, 1, ⟨3, 1⟩, fun _ => ⟨2, 0, 1⟩⟩,
        1, 1, ⟨⟨3, 1⟩, 3 * pricePrecision, initialClock recovery, []⟩,
        fun _ => owner, 2, recovery, recovery.price, bps, 21, 30⟩
    let moved := runClaim ctx 1 9
    let first := accepted recovery ⟨4 * pricePrecision, 25, 30⟩
    let again := accepted first ⟨prior.price, 45, 40⟩
    let obs := adverse again moved.receiver.clock moved.receiver.threshold
    owner.leaf.threshold < recovery.price ∧ recovery.price = moved.receiver.threshold ∧
      effective owner.leaf.clock < recovery.epoch ∧ moved.remaining = 0 ∧ moved.receiver.clock.mutation = 2 ∧ obs = first.epoch ∧
      auctionStart again moved.receiver.clock obs = 25 ∧
      started again moved.receiver.clock obs = 45 ∧
      elapsed again moved.receiver.clock obs 50 = 25 := by
  decide

end Inv10.TreeClock
