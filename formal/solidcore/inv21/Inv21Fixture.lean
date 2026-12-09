import Inv21History

namespace Inv21
open Inv51

-- Later bid 2 has a better price; IDs 1 and 3 tie. The cap partially fills
-- bid 3 and leaves bid 4 outside the winning prefix.
private def book : Tree :=
  .node 1 5 2 (.node 2 3 2 .empty .empty)
    (.node 3 5 3 .empty (.node 4 8 2 .empty .empty))

private def emptyFlags : Nat → Bool := fun _ => false
private def emptyCache : Nat → Nat := fun _ => 0
private def afterSecond : Option Entry := some (2,3,2)
private def afterFirst : Option Entry := some (1,5,2)
private def afterThird : Option Entry := some (3,5,3)

example : (next 5 emptyFlags emptyCache book none).map (fun s => s.entry.1) = some 2 := by decide
example : (next 5 emptyFlags emptyCache book afterSecond).map (fun s => s.entry.1) = some 1 := by decide
example : (next 5 emptyFlags emptyCache book afterFirst).map (fun s => s.entry.1) = some 3 := by decide
example : next 5 emptyFlags emptyCache book afterThird = none := by decide
example : next 0 emptyFlags emptyCache book none = none := by decide
example : next 5 emptyFlags emptyCache .empty none = none := by decide

private def marginal : Slot := ⟨(3,5,3), 4⟩
private def partialCache (id : Nat) : Nat := if id = 1 ∨ id = 3 then 1 else 0

example : Exact 5 (detach emptyFlags 3) partialCache book 0 := by
  apply writes_preserve 5 emptyFlags emptyCache partialCache marginal book 0
  · decide
  · decide
  · intro s hs hi
    apply unique_slot (xs := slots book 0) (by decide) hs (by decide) hi
  · exact initial_exact 5 book 0
  · simp [Writes, marginal, book, slots, Slot.stop, Slot.fill, fill, partialCache, emptyCache, Tree.weight]

-- A settled partial refund keeps bid 3 eligible. Claiming it removes its
-- single accepted lot, and a detached cursor can still advance in the book.
example :
    (next 5 ((Flags.mk emptyFlags emptyFlags).refund 3).feesRemoved emptyCache book afterFirst).map
      (fun s => s.entry.1) = some 3 := by decide
example : next 5 (detach emptyFlags 3) partialCache book afterFirst = none := by decide

private def betterCache (id : Nat) : Nat := if id = 1 ∨ id = 2 then 2 else 0

example :
    (next 5 (detach emptyFlags 2) betterCache book afterSecond).map
      (fun s => s.entry.1) = some 1 := by decide

-- After returning bid 2, detach both that cursor and the unvisited bid 1.
-- The exact cache counts four removed lots at the root and two at bid 2.
private def interleaved : CallSchedule book 5 where
  detached i := if i = 0 then emptyFlags else detach (detach emptyFlags 2) 1
  cache i := if i = 0 then emptyCache else fun id => if id = 1 then 4 else betterCache id
  exactCache i := by
    by_cases first : i = 0
    · simpa [first] using! initial_exact 5 book 0
    · simp [first, Exact, removed, detach, emptyFlags, betterCache, book, slots,
        Slot.stop, Slot.fill, fill, Tree.weight]
  monotone i := by
    intro id h
    have later : i + 1 ≠ 0 := by omega
    by_cases first : i = 0
    · simp [first, emptyFlags] at h
    · simpa [first, later] using h

-- Bid 3 is still returned through the detached cursor for bid 2.
-- The third call terminates, within the bound of three initial winners plus one.
theorem interleaved_sweep_fixture :
    Sweep book 5 interleaved 0 none (slots book 0) [⟨(2,3,2), 0⟩, marginal] ∧
    [⟨(2,3,2), 0⟩, marginal].length + 1 ≤
      ((slots book 0).filter (live 5 (interleaved.detached 0))).length + 1 := by
  constructor
  · apply Sweep.visit (pre := [])
    · decide
    · apply Sweep.visit (pre := [⟨(1,5,2), 2⟩])
      · decide
      · exact Sweep.stop (by decide)
  · decide

private def best : Slot := ⟨(2,3,2), 0⟩
private def earlierTie : Slot := ⟨(1,5,2), 2⟩
private def atClose : Snapshot := Snapshot.initial emptyFlags
private def refunded : Snapshot := atClose.refund 3
private def removedCursor : Snapshot := refunded.claim book 5 best
private def beforePartial : Snapshot := removedCursor.claim book 5 earlierTie
private def afterPartial : Snapshot := beforePartial.claim book 5 marginal

private def interleavedHistory : History book 5 where
  snapshot
    | 0 => atClose
    | 1 => beforePartial
    | _ => afterPartial
  settledAtClose := emptyFlags
  beforeFirst := .nil _
  between i := by
    match i with
    | 0 =>
      exact .snoc (.snoc (.snoc (.snoc (.nil _) (.refund _ 3 ⟨marginal, by decide, rfl⟩ rfl))
        (.claim _ best (by decide) (by decide) (by decide))) (.unchanged _))
        (.claim _ earlierTie (by decide) (by decide) (by decide))
    | 1 => exact .snoc (.nil _) (.claim _ marginal (by decide) (by decide) (by decide))
    | _ + 2 => exact .nil _

theorem interleaved_public_fixture :
    PublicCalls book 5 interleavedHistory 0 none [best, marginal] ∧
    (interleavedHistory.snapshot 1).flags.settled 3 = true ∧
    (interleavedHistory.snapshot 1).flags.feesRemoved 3 = false ∧
    (interleavedHistory.snapshot 1).removals = [1, 2] ∧
    (interleavedHistory.snapshot 2).removals = [3, 1, 2] ∧
    (interleavedHistory.snapshot 2).cache 1 = 5 ∧
    (interleavedHistory.snapshot 2).cache 3 = 1 ∧
    (interleavedHistory.snapshot 2).cache 4 = 0 := by
  exact ⟨.visit (by decide) (.visit (by decide) (.stop (by decide))), by decide⟩

theorem interleaved_cache_fixture : Consistent book 5 (interleavedHistory.snapshot 2) := by
  apply history_consistent
  · unfold Tree.ordered
    decide
  · decide

-- Losing bid 4 fills nothing at cap 5. Its claim, here before the first read as for a bid
-- claimed while excluded before finalization, sets its flag and changes no cursor read.
private def loser : Slot := ⟨(4,8,2), 7⟩

private def emptyClaimHistory : History book 5 where
  snapshot _ := atClose.claimEmpty loser
  settledAtClose := emptyFlags
  beforeFirst := .snoc (.nil _) (.claimEmpty _ loser (by decide) (by decide) (by decide))
  between _ := .nil _

theorem empty_claim_fixture :
    Consistent book 5 (emptyClaimHistory.snapshot 0) ∧
    (emptyClaimHistory.snapshot 0).flags.feesRemoved 4 = true ∧
    next 5 (emptyClaimHistory.snapshot 0).flags.feesRemoved (emptyClaimHistory.snapshot 0).cache book none =
      next 5 atClose.flags.feesRemoved atClose.cache book none := by
  refine ⟨?_, by decide, by decide⟩
  apply history_consistent
  · unfold Tree.ordered
    decide
  · decide

end Inv21
