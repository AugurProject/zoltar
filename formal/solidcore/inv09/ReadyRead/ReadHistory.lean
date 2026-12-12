import PositionStorage
import PositionOrder

namespace Inv09.ReadyRead

open PositionStorage ServiceFrame
open PositionOrder (Root)

def words (s : Store) : NodeWords := fun key offset => s (.node key offset)

def orderStorage (s : Store) (rootOf : Nat → Nat) : PositionOrder.Storage :=
  ⟨words s, nodeOf s, rootOf⟩

/-- Fields consumed by the eligibility cursor. Other writes, including
parent/fee/health updates, may occur during a frame. -/
def LocalFrame (a b : NodeWords) (n : Nat) : Prop :=
  b n Source.leftOffset = a n Source.leftOffset ∧
  b n Source.rightOffset = a n Source.rightOffset ∧
  b n Source.priceOffset = a n Source.priceOffset ∧
  b n Source.maximumPriceOffset = a n Source.maximumPriceOffset ∧
  ∀ mode, storedWeight b mode n = storedWeight a mode n

def Framed (a b : NodeWords) (n : Nat) (t : Tree) : Prop :=
  LocalFrame a b n ∧ match t with
    | .leaf _ => True
    | .branch l r =>
        Framed a b (a n Source.leftOffset) l ∧ Framed a b (a n Source.rightOffset) r

theorem frame_rep {a b n t} (rep : Represents a n t) (f : Framed a b n t) :
    Represents b n t := by
  induction rep with
  | leaf nz key l r lo hi wt =>
    obtain ⟨fl, fr, flo, fhi, fw⟩ := f.1
    exact .leaf nz key (fl.trans l) (fr.trans r) (flo.trans lo) (fhi.trans hi)
      (fun m => (fw m).trans (wt m))
  | branch nz l r lo hi wt _ _ il ir =>
    obtain ⟨fl, fr, flo, fhi, fw⟩ := f.1
    have children := f.2
    rw [l, r] at children
    exact .branch nz (fl.trans l) (fr.trans r) (flo.trans lo) (fhi.trans hi)
      (fun m => (fw m).trans (wt m)) (il children.1) (ir children.2)

theorem maximum_read {w n t} (rep : Represents w n t) :
    w n Source.maximumPriceOffset = t.maxPrice := by
  cases rep <;> assumption

/-- Read/write equations at the completed refresh, including checked sums.
In a rotation apply this once for the displaced branch and once for the pivot. -/
structure Refresh (w : NodeWords) (n l r : Nat) : Prop where
  nonzero : n ≠ 0
  left : w n Source.leftOffset = l
  right : w n Source.rightOffset = r
  low : w n Source.priceOffset = w l Source.priceOffset
  high : w n Source.maximumPriceOffset = w r Source.maximumPriceOffset
  sum : ∀ mode, Word.add (storedWeight w mode l) (storedWeight w mode r) =
    some (storedWeight w mode n)

theorem Refresh.rep {w n l r a b} (write : Refresh w n l r)
    (left : Represents w l a) (right : Represents w r b) :
    Represents w n (.branch a b) := by
  refine .branch write.nonzero write.left write.right
    (write.low.trans left.min_read) (write.high.trans (maximum_read right)) ?_ left right
  intro mode
  simpa only [left.weight_read mode, right.weight_read mode, Tree.weight] using
    Word.add_value (write.sum mode)

structure LeafWrite (w : NodeWords) (x : Leaf) : Prop where
  nonzero : x.id ≠ 0
  left : w x.id Source.leftOffset = 0
  right : w x.id Source.rightOffset = 0
  key : w x.id Source.priceOffset = x.price
  maximum : w x.id Source.maximumPriceOffset = w x.id Source.priceOffset
  full : storedWeight w false x.id = x.commitment
  retained : storedWeight w true x.id = x.retainedCommitment

theorem LeafWrite.rep {w x} (h : LeafWrite w x) : Represents w x.id (.leaf x) :=
  .leaf h.nonzero rfl h.left h.right h.key (h.maximum.trans h.key)
    (fun m => Bool.casesOn m h.full h.retained)

def Certified (w : NodeWords) (roots : List Root) : Prop :=
  ∀ root ∈ roots, Represents w root.1 root.2

/-- As in PositionOrder, open stale ancestors while editing their children.
Detach and attach move certified components. Their slot selection lives in
the order/topology projection. -/
inductive Edit (a b : NodeWords) : List Root → List Root → Prop where
  | create {x : Leaf} : LeafWrite b x → Edit a b [] [(x.id, .leaf x)]
  | payload {x y : Leaf} : y.id = x.id →
      a x.id Layout.parent = 0 → b y.id Layout.parent = 0 →
      LeafWrite b y → Edit a b [(x.id, .leaf x)] [(y.id, .leaf y)]
  | expose {n l r x y} :
      a n Source.leftOffset = l → a n Source.rightOffset = r →
      Framed a b l x → Framed a b r y →
      Edit a b [(n, .branch x y)] [(l, x), (r, y)]
  | refresh {n l r x y} :
      Framed a b l x → Framed a b r y → Refresh b n l r →
      Edit a b [(l, x), (r, y)] [(n, .branch x y)]
  | retain {before after} :
      (∀ root ∈ after, root ∈ before ∧ Framed a b root.1 root.2) →
      Edit a b before after

private theorem children {w n l r x y} (rep : Represents w n (.branch x y))
    (hl : w n Source.leftOffset = l) (hr : w n Source.rightOffset = r) :
    Represents w l x ∧ Represents w r y := by
  cases rep with
  | branch _ l' r' _ _ _ a b => exact ⟨(l'.symm.trans hl) ▸ a, (r'.symm.trans hr) ▸ b⟩

theorem Edit.preserve {a b xs ys} (edit : Edit a b xs ys) (valid : Certified a xs) :
    Certified b ys := by
  intro root mem
  cases edit with
  | create h | payload _ _ _ h =>
    simp at mem
    subst root
    exact h.rep
  | @expose n l r x y hl hr fl fr =>
    obtain ⟨left, right⟩ := children (valid (n, .branch x y) (by simp)) hl hr
    simp at mem
    rcases mem with rfl | rfl
    · exact frame_rep left fl
    · exact frame_rep right fr
  | @refresh n l r x y fl fr write =>
    simp at mem
    subst root
    exact write.rep (frame_rep (valid (l, x) (by simp)) fl) (frame_rep (valid (r, y) (by simp)) fr)
  | retain keep => exact frame_rep (valid _ (keep root mem).1) (keep root mem).2

inductive History : NodeWords → List Root → Prop where
  | empty (w) : History w []
  | step {a b roots before after untouched roots'} :
      History a roots → roots.Perm (before ++ untouched) →
      Edit a b before after →
      (∀ root ∈ untouched, Framed a b root.1 root.2) →
      roots'.Perm (after ++ untouched) → History b roots'

theorem History.certified {w roots} (h : History w roots) : Certified w roots := by
  induction h with
  | empty => simp [Certified]
  | step _ input edit untouched output ih =>
    intro root member
    rcases List.mem_append.mp (output.mem_iff.mp member) with changed | kept
    · exact edit.preserve (fun r mem => ih r (input.mem_iff.mpr (List.mem_append_left _ mem)))
        root changed
    · exact frame_rep (ih root (input.mem_iff.mpr (List.mem_append_right _ kept)))
        (untouched root kept)

theorem cache_member {s n t x} (cache : PositionOrder.Cache s n t) (mem : x ∈ t.leaves) :
    s.positionId x.id ≠ 0 ∧ s.nodeOf (s.positionId x.id) = x.id := by
  induction cache with
  | leaf _ nz bound => simpa [Tree.leaves] using
      (show x = _ from List.mem_singleton.mp mem) ▸ And.intro nz bound
  | branch _ _ _ _ il ir =>
    rcases List.mem_append.mp mem with l | r
    · exact il l
    · exact ir r

/-- A descent read uses both histories at the same store and frontier.
The incoming leaf is detached and still certified at its node key. -/
theorem insertion_read {s : Store} {rootOf : Nat → Nat} {roots n l r x}
    (economic : History (words s) roots)
    (identity : PositionOrder.History (orderStorage s rootOf) roots)
    (branch : (n, .branch l r) ∈ roots)
    (incoming : (x.id, .leaf x) ∈ roots) :
    let view := orderStorage s rootOf
    PositionOrder.before (view.words x.id Source.priceOffset)
      (view.words (view.words n Source.rightOffset) Source.priceOffset)
      (view.positionId x.id) (view.positionId (view.words n Source.rightOffset)) ↔
      x.price < (PositionOrder.first r).price ∨
        (x.price = (PositionOrder.first r).price ∧
          view.positionId x.id < view.positionId (PositionOrder.first r).id) :=
  PositionOrder.insertion_right_read identity branch (economic.certified _ branch)
    (economic.certified _ incoming).min_read

end Inv09.ReadyRead
