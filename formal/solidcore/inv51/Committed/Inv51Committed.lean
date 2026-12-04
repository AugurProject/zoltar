import Inv51RefreshTrace
import Inv51InsertionHistory
import Inv51Preimages

namespace Inv51.Committed
open Storage Insertion Refresh

/-- The imbalance branches execute the published ordered write bridge.
    The inner rotation publishes its pivot into the parent before the outer rotation. -/
def balanceWrites (base : MappingBase) (m : Memory) (id added : Id) :
    Option (Id × Memory) := do
  let l := child .left base m id
  let r := child .right base m id
  if height base m l > height base m r + 1 then
    let m' ← if beforeBid base m added l then pure m else do
      let (pivot, rotated) ← rotateWrites .right base m l
      pure (writeLink .left base rotated id pivot)
    rotateWrites .left base m' id
  else if height base m r > height base m l + 1 then
    let m' ← if beforeBid base m added r then do
      let (pivot, rotated) ← rotateWrites .left base m r
      pure (writeLink .right base rotated id pivot)
    else pure m
    rotateWrites .right base m' id
  else pure (id, m)

theorem balanceWrites_eq (sep : Separated base) (m : Memory) (id added : Id) :
    balanceWrites base m id added = balance base m id added := by
  simp only [balanceWrites, balance, rotateWrites_eq _ base sep, Storage.rotateLeft, Storage.rotateRight]

/-- Successful recursion threads a single memory, including the returned
    child snapshot used for the parent link update and refresh. -/
inductive InsertWrites (base : MappingBase) : Memory → Id → Id → Id → Memory → Prop where
  /-- Reaching the sentinel returns the new bid ID. -/
  | leaf (m added) : InsertWrites base m 0 added added m
  /-- Descend, store the returned link, apply the field-level refresh, then rebalance. -/
  | step {m id added next childMem cached out final} (nz : id ≠ 0)
      (descend : InsertWrites base m
        (child (if beforeBid base m added id then .left else .right) base m id)
        added next childMem)
      (refreshed : refreshWrites base
        (writeLink (if beforeBid base m added id then .left else .right) base childMem id next)
        id = some cached)
      (balanced : balanceWrites base cached id added = some (out, final)) :
      InsertWrites base m id added out final

theorem insertWrites_iff {id : Id} (sep : Separated base) :
    InsertWrites base m id added out final ↔ Insertion.Insert base m id added out final := by
  constructor
  · intro run
    induction run with
    | leaf => exact .leaf _ _
    | step nz _ refreshed balanced ih =>
      rw [refreshWrites_eq _ sep] at refreshed
      rw [balanceWrites_eq sep] at balanced
      exact .step nz ih refreshed balanced
  · intro run
    induction run with
    | leaf => exact .leaf _ _
    | step nz _ refreshed balanced ih =>
      rw [← refreshWrites_eq _ sep] at refreshed
      rw [← balanceWrites_eq sep] at balanced
      exact .step nz ih refreshed balanced

/-- Successful `submitBid` with field-level writes, under the guards of `Insertion.Submit`. -/
inductive Admission (base : MappingBase) (m : Memory) (bidder : BitVec 160)
    (price lots : Word) : Memory → Prop where
  /-- Within the ID cap and with positive lots below 2^128, the field-level insertion succeeds
      and its root is published. -/
  | success {out result} (cap : counter m < bidLimit)
      (positive : 0 < lots.toNat) (fit : lots.toNat < 2^128)
      (run : InsertWrites base (start base m (newId m) bidder price lots)
        (rootId (start base m (newId m) bidder price lots)) (newId m) out result) :
      Admission base m bidder price lots (publish result out)

theorem Admission.toSubmit (sep : Separated base) (run : Admission base m bidder p lots final) :
    Insertion.Submit base m bidder p lots final := by
  cases run with
  | success cap positive fit inserted =>
    exact .success cap positive fit ((insertWrites_iff sep).mp inserted)

/-- Both memories have the same tree projection. -/
def ProjectionEq (base : MappingBase) (m n : Memory) : Prop :=
  Frame.project (logical base m) = Frame.project (logical base n)

/-- Snapshots are for one fixed auction. Admission boundaries retain the
    projection across collateral accounting and bidder indexing. -/
inductive CommittedHistory (base : MappingBase) : Memory → Prop where
  /-- Any memory with the projection of zero storage. -/
  | genesis {m} (initial : ProjectionEq base m zeroMemory) : CommittedHistory base m
  /-- An admission whose start and end states match the previous and next states in projection. -/
  | admitted {m n beforeWrite published bidder price lots}
      (previous : CommittedHistory base m)
      (beforeIncrement : ProjectionEq base beforeWrite m)
      (run : Admission base beforeWrite bidder price lots published)
      (suffix : ProjectionEq base n published) : CommittedHistory base n
  /-- A neutral effect applied to a historical state. -/
  | frame {m n body} (previous : CommittedHistory base m) (neutral : Frame.Neutral body)
      (trace : Frame.project (logical base n) =
        Frame.project (Frame.execute body (logical base m))) : CommittedHistory base n

theorem CommittedHistory.toHistory (sep : Separated base) (history : CommittedHistory base m) :
    Insertion.History base m := by
  induction history with
  | genesis initial => exact .genesis initial
  | admitted _ pre run post ih => exact .submit ih pre (run.toSubmit sep) post
  | frame _ neutral trace ih => exact .frame ih neutral trace

/-- Cache equations stated in terms of actual packed reads at each reachable ID. -/
inductive PackedCaches (base : MappingBase) (m : Memory) : Id → Prop where
  /-- The sentinel reads zero height and lots. -/
  | empty (h : height base m 0 = 0) (w : weight base m 0 = 0) : PackedCaches base m 0
  /-- Exact height and lot caches and AVL balance at `id`, recursively for both children. -/
  | node {id} (nz : id ≠ 0)
      (exactHeight : height base m id =
        1 + max (height base m (child .left base m id)) (height base m (child .right base m id)))
      (exactLots : weight base m id =
        weight base m (child .left base m id) + bidWeight base m id +
          weight base m (child .right base m id))
      (leftBound : height base m (child .left base m id) ≤ height base m (child .right base m id) + 1)
      (rightBound : height base m (child .right base m id) ≤ height base m (child .left base m id) + 1)
      (left : PackedCaches base m (child .left base m id))
      (right : PackedCaches base m (child .right base m id)) : PackedCaches base m id

theorem packedCaches_of_rep {id : Id} (rep : Rep base m id t) (valid : t.valid) :
    PackedCaches base m id := by
  induction rep with
  | empty h w => exact .empty h w
  | node nz head left right _ _ _ il ir =>
    obtain ⟨entryEq, h, w, l, r⟩ := head
    obtain ⟨ch, cw, lb, rb, lv, rv⟩ := valid
    have own := congrArg (fun e : Entry => e.2.2) entryEq
    change bidWeight _ _ _ = _ at own
    rw [← l] at il
    rw [← r] at ir
    refine .node nz ?_ ?_ ?_ ?_ (il lv) (ir rv)
    · rw [h, l, r, left.metadata.1, right.metadata.1, ch, Nat.add_comm]
    · rw [w, l, r, left.metadata.2, right.metadata.2, own, cw]
    · simpa only [l, r, left.metadata.1, right.metadata.1] using lb
    · simpa only [l, r, left.metadata.1, right.metadata.1] using rb

theorem packed_leaf_height {id : Id} (cache : PackedCaches base m id) (nz : id ≠ 0)
    (left : child .left base m id = 0) (right : child .right base m id = 0) :
    height base m id = 1 := by
  cases cache with
  | empty => exact (nz rfl).elim
  | node _ h _ _ _ lc _ =>
    rw [left] at lc
    cases lc with
    | empty zeroHeight _ =>
      rw [h, left, right, zeroHeight]
      decide
    | node nonzero => exact (nonzero rfl).elim

/-- Follow the links in the same snapshot used for the cache reads. -/
inductive PackedInorder (base : MappingBase) (m : Memory) : Id → List Entry → Prop where
  /-- The sentinel lists no entries. -/
  | empty : PackedInorder base m 0 []
  /-- The left entries, the entry of `id`, then the right entries. -/
  | node {id left right} (nz : id ≠ 0)
      (l : PackedInorder base m (child .left base m id) left)
      (r : PackedInorder base m (child .right base m id) right) :
      PackedInorder base m id (left ++ entry base m id :: right)

theorem packedInorder_of_rep {id : Id} (rep : Rep base m id t) :
    PackedInorder base m id t.erase.entries := by
  induction rep with
  | empty => exact .empty
  | node nz head _ _ _ _ _ il ir =>
    obtain ⟨entryEq, _, _, l, r⟩ := head
    rw [← l] at il
    rw [← r] at ir
    simpa only [Stored.erase, branch, Tree.entries, entryEq, List.append_assoc,
      List.singleton_append] using PackedInorder.node nz il ir

theorem catalogue_of_committed (sep : Separation base) (history : CommittedHistory base m) :
    ∃ s, AuctionRep base m s ∧ Invariant s ∧ PackedCaches base m (rootId m) ∧
      PackedInorder base m (rootId m) s.root.erase.entries ∧
      s.root.erase.ordered ∧ height base m (rootId m) ≤ 137 := by
  obtain ⟨s, reachable, rep⟩ := Insertion.history_refines sep (history.toHistory sep.toSeparated)
  obtain ⟨valid, ordered, bound⟩ := catalogue reachable
  exact ⟨s, rep, reachable_invariant reachable, packedCaches_of_rep rep.tree valid,
    packedInorder_of_rep rep.tree, ordered, rep.tree.metadata.1.symm ▸ bound⟩

theorem catalogue_of_digest_history (addresses : AddressAssumptions digest)
    (history : CommittedHistory (mappingBase digest) m) :
    ∃ s, AuctionRep (mappingBase digest) m s ∧ Invariant s ∧
      PackedCaches (mappingBase digest) m (rootId m) ∧
      PackedInorder (mappingBase digest) m (rootId m) s.root.erase.entries ∧
      s.root.erase.ordered ∧ height (mappingBase digest) m (rootId m) ≤ 137 :=
  catalogue_of_committed (separation_of_addresses addresses) history

end Inv51.Committed
