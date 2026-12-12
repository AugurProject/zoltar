import Lean
import Catalogue
import PositionOrderSource

namespace Inv09.PositionOrder

open Source

structure Storage where
  words : NodeWords
  nodeOf : Nat → Nat
  rootOf : Nat → Nat

def Storage.positionId (s : Storage) (node : Nat) : Nat :=
  (s.words node positionIdOffset / 2 ^ positionIdBitOffset) % 2 ^ positionIdBits

def first : Tree → Leaf
  | .leaf x => x
  | .branch l _ => first l

theorem first_price (t : Tree) : (first t).price = t.minPrice := by
  induction t <;> simp_all [first, Tree.minPrice]

/-- The portion of storage read by the position-order proof. -/
def Links (s : Storage) (n l r : Nat) : Prop :=
  s.words n leftOffset = l ∧ s.words n rightOffset = r

/-- A certificate is indexed by the same cursors and decoded trees as Represents.
A detached leaf can carry its certificate on the frontier between root observations. -/
inductive Cache (s : Storage) : Nat → Tree → Prop where
  | leaf {x : Leaf} :
      Links s x.id 0 0 → s.positionId x.id ≠ 0 →
      s.nodeOf (s.positionId x.id) = x.id → Cache s x.id (.leaf x)
  | branch {n a b l r} :
      Links s n a b → s.positionId n = s.positionId a →
      Cache s a l → Cache s b r → Cache s n (.branch l r)

theorem Cache.first_id {s n t} (h : Cache s n t) :
    s.positionId n = s.positionId (first t).id ∧
    s.positionId (first t).id ≠ 0 ∧ s.nodeOf (s.positionId (first t).id) = (first t).id := by
  induction h with
  | leaf links nonzero bound => exact ⟨rfl, nonzero, bound⟩
  | branch links copy _ _ ih _ => exact ⟨copy.trans ih.1, ih.2⟩

/-- The interpreter frames these reads at surviving addresses. In particular,
changing parent, price, health, or fee words does not enter this frame. -/
def Keeps (s s' : Storage) (n : Nat) : Prop :=
  Links s' n (s.words n leftOffset) (s.words n rightOffset) ∧
  s'.positionId n = s.positionId n ∧
  s'.nodeOf (s.positionId n) = s.nodeOf (s.positionId n)

def Framed (s s' : Storage) (n : Nat) (t : Tree) : Prop :=
  Keeps s s' n ∧ match t with
    | .leaf _ => True
    | .branch l r =>
        Framed s s' (s.words n leftOffset) l ∧ Framed s s' (s.words n rightOffset) r

theorem Framed.keeps {s s' n t} (h : Framed s s' n t) : Keeps s s' n := by
  cases t <;> exact h.1

theorem Cache.frame {s s' n t} (h : Cache s n t) (f : Framed s s' n t) :
    Cache s' n t := by
  induction h with
  | leaf links nonzero bound =>
    obtain ⟨⟨left, right⟩, pid, binding⟩ := f.1
    exact .leaf ⟨left.trans links.1, right.trans links.2⟩
      (pid ▸ nonzero) (pid ▸ binding.trans bound)
  | branch links copy hl _ il ir =>
    obtain ⟨left, right⟩ := links
    obtain ⟨⟨newLeft, newRight⟩, pid, _⟩ := f.1
    have children := f.2
    rw [left, right] at children
    exact .branch ⟨newLeft.trans left, newRight.trans right⟩
      (pid.trans (copy.trans children.1.keeps.2.1.symm)) (il children.1) (ir children.2)

private theorem Cache.leaf_reads {s n x} (h : Cache s n (.leaf x)) :
    Links s n 0 0 ∧ s.positionId n ≠ 0 ∧ s.nodeOf (s.positionId n) = n := by
  cases h with
  | leaf links nonzero bound => exact ⟨links, nonzero, bound⟩

/-- Leaf cache certificates depend only on the node address and framed reads. -/
theorem Cache.updateLeaf {s s'} {x y : Leaf} (h : Cache s x.id (.leaf x))
    (sameNode : y.id = x.id) (frame : Keeps s s' x.id) : Cache s' y.id (.leaf y) := by
  have ⟨links, nonzero, bound⟩ := (h.frame ⟨frame, trivial⟩).leaf_reads
  exact .leaf (sameNode ▸ links) (sameNode ▸ nonzero) (sameNode ▸ bound)

/-- Projected links after the splice, and the single actual assignment in
_refresh. The copied word is from the current left child. -/
def Refresh (s : Storage) (n l r : Nat) : Prop :=
  Links s n l r ∧ s.positionId n = s.positionId l

/-- Actual _attach slot selection. A nonroot parent is open on the
frontier, since changing its child can invalidate its cached ID until repair. -/
def Attached (s s' : Storage) (batch parent oldChild newChild : Nat) : Prop :=
  s'.words newChild parentOffset = parent ∧
  if parent = 0 then s'.rootOf batch = newChild
  else if s.words parent leftOffset = oldChild then
    Links s' parent newChild (s.words parent rightOffset)
  else Links s' parent (s.words parent leftOffset) newChild

abbrev Root := Nat × Tree

def Valid (s : Storage) (roots : List Root) : Prop :=
  ∀ root ∈ roots, Cache s root.1 root.2

/-- Local edits on a frontier of intact subtrees, possibly below an open
ancestor whose cache is stale. No read uses that ancestor until repaired. -/
inductive Edit (s s' : Storage) : List Root → List Root → Prop where
  | create {x : Leaf} {id} :
      Links s' x.id 0 0 → id ≠ 0 → s'.positionId x.id = id → s'.nodeOf id = x.id →
      Edit s s' [] [(x.id, .leaf x)]
  | expose {n a b l r} :
      Links s n a b → Framed s s' a l → Framed s s' b r →
      Edit s s' [(n, .branch l r)] [(a, l), (b, r)]
  | attach {batch parent oldChild n t} :
      Attached s s' batch parent oldChild n → Framed s s' n t →
      Edit s s' [(n, t)] [(n, t)]
  | updateDetachedLeaf {x y : Leaf} :
      y.id = x.id → s.words x.id parentOffset = 0 → s'.words y.id parentOffset = 0 →
      Keeps s s' x.id → Edit s s' [(x.id, .leaf x)] [(y.id, .leaf y)]
  | refresh {n a b l r} :
      Framed s s' a l → Framed s s' b r → Refresh s' n a b →
      Edit s s' [(a, l), (b, r)] [(n, .branch l r)]
  | rotateLeft {n p a b c l m r} :
      Links s n a p → Links s p b c →
      Framed s s' a l → Framed s s' b m → Framed s s' c r →
      Refresh s' n a b → Refresh s' p n c →
      Edit s s' [(a, l), (b, m), (c, r)] [(p, .branch (.branch l m) r)]
  | rotateRight {n p a b c l m r} :
      Links s n p c → Links s p a b →
      Framed s s' a l → Framed s s' b m → Framed s s' c r →
      Refresh s' n b c → Refresh s' p a n →
      Edit s s' [(a, l), (b, m), (c, r)] [(p, .branch l (.branch m r))]
  | retain {before after} :
      (∀ root ∈ after, root ∈ before ∧ Framed s s' root.1 root.2) →
      Edit s s' before after

theorem Cache.children {s n a b l r} (h : Cache s n (.branch l r))
    (links : Links s n a b) : Cache s a l ∧ Cache s b r := by
  cases h with
  | branch stored _ hl hr =>
    simpa [← links.1, ← links.2, stored.1, stored.2] using And.intro hl hr

theorem Edit.preserve {s s' before after} (edit : Edit s s' before after)
    (valid : Valid s before) : Valid s' after := by
  intro root member
  cases edit with
  | create links nz pid bound =>
    simp at member
    subst root
    exact .leaf links (pid ▸ nz) (pid ▸ bound)
  | @expose n a b l r links fl fr =>
    obtain ⟨lc, rc⟩ := (valid (n, .branch l r) (by simp)).children links
    simp at member
    rcases member with rfl | rfl
    · exact lc.frame fl
    · exact rc.frame fr
  | attach _ frame =>
    have cached := valid root member
    simp at member
    subst root
    exact cached.frame frame
  | @updateDetachedLeaf x y sameNode _ _ frame =>
    simp at member
    subst root
    exact (valid (x.id, .leaf x) (by simp)).updateLeaf sameNode frame
  | @refresh n a b l r fl fr write =>
    simp at member
    subst root
    exact .branch write.1 write.2
      ((valid (a, l) (by simp)).frame fl) ((valid (b, r) (by simp)).frame fr)
  | @rotateLeft n p a b c l m r _ _ fl fm fr down up =>
    simp at member
    subst root
    exact .branch up.1 up.2
      (.branch down.1 down.2 ((valid (a, l) (by simp)).frame fl)
        ((valid (b, m) (by simp)).frame fm))
      ((valid (c, r) (by simp)).frame fr)
  | @rotateRight n p a b c l m r _ _ fl fm fr down up =>
    simp at member
    subst root
    exact .branch up.1 up.2 ((valid (a, l) (by simp)).frame fl)
      (.branch down.1 down.2 ((valid (b, m) (by simp)).frame fm)
        ((valid (c, r) (by simp)).frame fr))
  | retain kept =>
    exact (valid _ (kept root member).1).frame (kept root member).2

/-- A finite projected history from the empty index. Frontier permutation
allows an edit in any cohort or beneath any of the opened ancestors. -/
inductive History : Storage → List Root → Prop where
  | empty (s) : History s []
  | step {s s' roots before after untouched roots'} :
      History s roots → roots.Perm (before ++ untouched) →
      Edit s s' before after →
      (∀ root ∈ untouched, Framed s s' root.1 root.2) →
      roots'.Perm (after ++ untouched) → History s' roots'

theorem History.valid {s roots} (h : History s roots) : Valid s roots := by
  induction h with
  | empty => simp [Valid]
  | step _ input edit frame output ih =>
    intro root member
    rcases List.mem_append.mp (output.mem_iff.mp member) with changed | untouched
    · exact edit.preserve (fun r mem => ih r (input.mem_iff.mpr (List.mem_append_left _ mem)))
        root changed
    · exact (ih root (input.mem_iff.mpr (List.mem_append_right _ untouched))).frame
        (frame root untouched)

theorem History.first_public_id {s roots n t} (h : History s roots)
    (member : (n, t) ∈ roots) :
    s.positionId n = s.positionId (first t).id ∧
    s.positionId (first t).id ≠ 0 ∧ s.nodeOf (s.positionId (first t).id) = (first t).id :=
  (h.valid _ member).first_id

private def retirementLeaf (retained : Nat) : Leaf :=
  { id := 1, price := 2, commitment := 10, retainedCommitment := retained }

private def emptyStorage : Storage where
  words _ _ := 0
  nodeOf _ := 0
  rootOf _ := 0

private def retirementStorage (activeRoot nextRoot retained : Nat) : Storage where
  words node offset :=
    if node = 1 then
      if offset = positionIdOffset then 1
      else if offset = priceOffset then 2
      else if offset = commitmentOffset then 10
      else if offset = retainedCommitmentOffset then retained
      else 0
    else 0
  nodeOf id := if id = 1 then 1 else 0
  rootOf batch := if batch = 0 then activeRoot else if batch = 1 then nextRoot else 0

/-- A singleton retirement moves the same leaf from the active batch to the
next batch, with a retained-commitment write while both roots are empty. -/
theorem detach_update_reinsert :
    let active := retirementStorage 1 0 0
    let detached := retirementStorage 0 0 0
    let updated := retirementStorage 0 0 4
    let reinserted := retirementStorage 0 1 4
    emptyStorage.positionId 1 = 0 ∧ emptyStorage.nodeOf 1 = 0 ∧
    active.positionId 1 = 1 ∧ active.nodeOf 1 = 1 ∧
    active.rootOf 0 = 1 ∧
    detached.rootOf 0 = 0 ∧ detached.rootOf 1 = 0 ∧
    updated.rootOf 0 = 0 ∧ updated.rootOf 1 = 0 ∧
    reinserted.rootOf 0 = 0 ∧ reinserted.rootOf 1 = 1 ∧
    detached.words 1 retainedCommitmentOffset = (retirementLeaf 0).retainedCommitment ∧
    updated.words 1 retainedCommitmentOffset = (retirementLeaf 4).retainedCommitment ∧
    reinserted.words 1 retainedCommitmentOffset = (retirementLeaf 4).retainedCommitment ∧
    detached.words 1 retainedCommitmentOffset ≠ updated.words 1 retainedCommitmentOffset ∧
    History reinserted [(1, .leaf (retirementLeaf 4))] ∧
    reinserted.positionId 1 = active.positionId 1 ∧
    reinserted.positionId 1 = 1 ∧ reinserted.nodeOf (reinserted.positionId 1) = 1 := by
  dsimp only
  let created := retirementStorage 0 0 0
  have createdId : (retirementStorage 0 0 0).positionId 1 = 1 := by decide
  have create : Edit emptyStorage created [] [(1, .leaf (retirementLeaf 0))] :=
    .create (x := retirementLeaf 0) ⟨rfl, rfl⟩ (by decide) createdId rfl
  have createdHistory : History created [(1, .leaf (retirementLeaf 0))] :=
    .step (untouched := []) (.empty emptyStorage) (by simp) create (by simp) (by simp)
  have attachActive : Edit created (retirementStorage 1 0 0)
      [(1, .leaf (retirementLeaf 0))] [(1, .leaf (retirementLeaf 0))] :=
    .attach (batch := 0) (parent := 0) (oldChild := 0) ⟨rfl, rfl⟩
      ⟨⟨⟨rfl, rfl⟩, rfl, rfl⟩, trivial⟩
  have activeHistory : History (retirementStorage 1 0 0) [(1, .leaf (retirementLeaf 0))] :=
    .step (untouched := []) createdHistory (by simp) attachActive (by simp) (by simp)
  have detach : Edit (retirementStorage 1 0 0) (retirementStorage 0 0 0)
      [(1, .leaf (retirementLeaf 0))] [(1, .leaf (retirementLeaf 0))] := by
    apply Edit.retain
    intro root member
    refine ⟨member, ?_⟩
    simp at member
    subst root
    exact ⟨⟨⟨rfl, rfl⟩, rfl, rfl⟩, trivial⟩
  have detachedHistory : History (retirementStorage 0 0 0) [(1, .leaf (retirementLeaf 0))] :=
    .step (untouched := []) activeHistory (by simp) detach (by simp) (by simp)
  have frame : Keeps (retirementStorage 0 0 0) (retirementStorage 0 0 4) 1 :=
    ⟨⟨rfl, rfl⟩, rfl, rfl⟩
  have update : Edit (retirementStorage 0 0 0) (retirementStorage 0 0 4)
      [(1, .leaf (retirementLeaf 0))] [(1, .leaf (retirementLeaf 4))] :=
    .updateDetachedLeaf (x := retirementLeaf 0) (y := retirementLeaf 4) rfl rfl rfl frame
  have updatedHistory : History (retirementStorage 0 0 4) [(1, .leaf (retirementLeaf 4))] :=
    .step (untouched := []) detachedHistory (by simp) update (by simp) (by simp)
  have attachNext : Edit (retirementStorage 0 0 4) (retirementStorage 0 1 4)
      [(1, .leaf (retirementLeaf 4))] [(1, .leaf (retirementLeaf 4))] :=
    .attach (batch := 1) (parent := 0) (oldChild := 0) ⟨rfl, rfl⟩
      ⟨⟨⟨rfl, rfl⟩, rfl, rfl⟩, trivial⟩
  have reinsertedHistory : History (retirementStorage 0 1 4) [(1, .leaf (retirementLeaf 4))] :=
    .step (untouched := []) updatedHistory (by simp) attachNext (by simp) (by simp)
  have identity := reinsertedHistory.first_public_id (n := 1) (t := .leaf (retirementLeaf 4)) (by simp)
  exact ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, by decide, reinsertedHistory,
    frame.2.1, frame.2.1.trans createdId, identity.2.2⟩

/-- The actual right-child operand of the descent, including the terminal
case when the right child is itself a leaf. -/
theorem insertion_right_read {s roots n left right} {x : Leaf}
    (h : History s roots) (member : (n, .branch left right) ∈ roots)
    (represented : Represents s.words n (.branch left right))
    (price : s.words x.id priceOffset = x.price) :
    before (s.words x.id priceOffset) (s.words (s.words n rightOffset) priceOffset)
        (s.positionId x.id) (s.positionId (s.words n rightOffset)) ↔
      x.price < (first right).price ∨
        (x.price = (first right).price ∧ s.positionId x.id < s.positionId (first right).id) := by
  have cached := h.valid _ member
  cases represented with
  | branch _ l r _ _ _ _ rr =>
    have key := ((cached.children ⟨l, r⟩).2).first_id.1
    rw [r, rr.min_read, ← first_price, price, key]
    rfl

theorem insertion_equal_price {s roots n left right} {x : Leaf}
    (h : History s roots) (member : (n, .branch left right) ∈ roots)
    (represented : Represents s.words n (.branch left right))
    (price : s.words x.id priceOffset = x.price) (equal : x.price = (first right).price) :
    before (s.words x.id priceOffset) (s.words (s.words n rightOffset) priceOffset)
        (s.positionId x.id) (s.positionId (s.words n rightOffset)) ↔
      s.positionId x.id < s.positionId (first right).id := by
  rw [insertion_right_read h member represented price, equal]
  simp

-- Refer to the two private definitions used by the published insertion equation.
local macro "mutationFirst" : term =>
  pure (Lean.mkIdent (Lean.mkPrivateNameCore `Frame `Inv09.Mutation.first))

local macro "mutationBefore" : term =>
  pure (Lean.mkIdent (Lean.mkPrivateNameCore `Frame `Inv09.Mutation.beforeKey))

private theorem mutation_first (t : Tree) :
    mutationFirst t = first t := by
  induction t with
  | leaf => rfl
  | branch left right ih _ => exact ih

private theorem mutation_before (pid : Nat → Nat) (a b : Leaf) :
    mutationBefore pid a b ↔ a.price < b.price ∨
      (a.price = b.price ∧ pid a.id < pid b.id) := Iff.rfl

/-- The order decision in the published tree insertion is the decoded
Solidity comparator at this cursor. -/
theorem insert_branch {s roots n left right x}
    (h : History s roots) (member : (n, .branch left right) ∈ roots)
    (represented : Represents s.words n (.branch left right))
    (price : s.words x.id priceOffset = x.price) :
    Mutation.insert s.positionId x (.branch left right) =
      if before (s.words x.id priceOffset) (s.words (s.words n rightOffset) priceOffset)
          (s.positionId x.id) (s.positionId (s.words n rightOffset)) then
        .branch (Mutation.insert s.positionId x left) right
      else .branch left (Mutation.insert s.positionId x right) := by
  simp only [Mutation.insert, mutation_before, mutation_first,
    insertion_right_read h member represented price]

end Inv09.PositionOrder
