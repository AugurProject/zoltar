import Inv16LineageHistory
import Inv16Coordinator

set_option warningAsError true

namespace Inv16FreshRoot.SourceLineage

open QuestionMap Lineage

/-- A raw proposal outside the checked successor range can only take the hit
    arm. Its placeholder is never the first proposal of the question. -/
def effectiveOutcome (raw : Nat) : Outcome :=
  if fits : raw < 2 ^ 256 - 1 then ⟨raw, fits⟩ else invalid

structure Branch where
  parent : Nat
  question : Nat
  rawOutcome : Nat
  root : Nat

structure Ledger where
  store : State
  branches : Nat → Option Branch

def Ledger.empty : Ledger := ⟨State.empty, fun _ => none⟩

def Ledger.root (s : Ledger) (id : Nat) : Nat :=
  ((s.branches id).map Branch.root).getD 0

def Ledger.install (s : Ledger) (child : Nat) (branch : Branch) (store : State) : Ledger :=
  ⟨store, fun id => if id = child then some branch else s.branches id⟩

/-- Parent links are read from the installed records. A root handle does not
    identify a branch (in particular, a hit shares its parent's handle). -/
inductive Ancestry (origin : Nat) (s : Ledger) : Nat → List Edge → Prop where
  | originBranch : Ancestry origin s origin []
  | child {id b edges} : s.branches id = some b →
      Ancestry origin s b.parent edges →
      Ancestry origin s id (edges ++ [(b.question, effectiveOutcome b.rawOutcome)])

theorem Ancestry.retain {origin : Nat} {s : Ledger} {id child : Nat} {edges : List Edge}
    {b : Branch} {store : State} (ancestry : Ancestry origin s id edges)
    (fresh : s.branches child = none) :
    Ancestry origin (s.install child b store) id edges := by
  induction ancestry with
  | originBranch => exact .originBranch
  | @child id branch edges slot _ ih =>
    have different : id ≠ child := by
      intro same
      subst id
      simp [fresh] at slot
    exact .child (by simpa [Ledger.install, different] using slot) ih

theorem Ancestry.unique {origin : Nat} {s : Ledger} {id : Nat} {edges other : List Edge}
    (blank : s.branches origin = none) (a : Ancestry origin s id edges)
    (b : Ancestry origin s id other) : edges = other := by
  induction a generalizing other with
  | originBranch =>
    cases b with
    | originBranch => rfl
    | child slot _ => simp [blank] at slot
  | child slot _ ih =>
    cases b with
    | originBranch => simp [blank] at slot
    | child slot' parent =>
      rw [slot] at slot'
      cases slot'
      rw [ih parent]

/-- Source getter loop with no artificial fuel. The row observations are
    made in the immutable allocated prefix of the current logical store. -/
inductive Walk (rows : Store) (key : Nat) : Nat → Nat → Prop where
  | empty : Walk rows key 0 0
  | leaf {id leafKey value} : id ≠ 0 → rows id = some (.leaf leafKey value) →
      Walk rows key id (if leafKey = key then value else 0)
  | branch {id firstKey bit left right word} : id ≠ 0 →
      rows id = some (.branch firstKey bit left right) →
      Walk rows key (if key.testBit (bit - 1) then right else left) word →
      Walk rows key id word

theorem Walk.read {rows : Store} {key root word : Nat} (walk : Walk rows key root word) :
    ∃ bound, ∀ fuel, bound ≤ fuel → lookup rows key fuel root = some word := by
  induction walk with
  | empty =>
    exact ⟨0, fun fuel _ => by cases fuel <;> simp [lookup]⟩
  | leaf live row =>
    refine ⟨1, ?_⟩
    intro fuel enough
    cases fuel with
    | zero => omega
    | succ n => simp [lookup, live, row]
  | branch live row _ ih =>
    obtain ⟨bound, read⟩ := ih
    refine ⟨bound + 1, ?_⟩
    intro fuel enough
    cases fuel with
    | zero => omega
    | succ n => simpa [lookup, live, row] using read n (by omega)

theorem Walk.total {rows : Store} {root : Nat} {tree : Tree}
    (rep : Represents rows root tree) (key : Nat) : ∃ word, Walk rows key root word := by
  induction rep with
  | empty => exact ⟨0, .empty⟩
  | leaf live row => exact ⟨_, .leaf live row⟩
  | @branch id firstKey bit left right l r live _ row _ _ leftWalk rightWalk =>
    cases takeRight : key.testBit (bit - 1) with
    | false =>
      obtain ⟨word, walk⟩ := leftWalk
      exact ⟨word, .branch live row (by simpa [takeRight] using walk)⟩
    | true =>
      obtain ⟨word, walk⟩ := rightWalk
      exact ⟨word, .branch live row (by simpa [takeRight] using walk)⟩

inductive Get (s : State) (root question : Nat) : Nat → Prop where
  | unindexed : s.indices.index question = 0 → Get s root question 0
  | indexed {word} : s.indices.index question ≠ 0 →
      Walk (allocatedPrefix s.tree) (s.indices.index question) root word → Get s root question word

theorem Get.read {s : State} {root q word : Nat} (get : Get s root q word) :
    Reads s root q word := by
  cases get with
  | unindexed index => exact ⟨0, fun _ _ => by simp [questionValue, index]⟩
  | indexed index walk =>
    obtain ⟨bound, read⟩ := walk.read
    exact ⟨bound, fun fuel enough => by simpa [questionValue, index] using read fuel enough⟩

/-- Successful tail, directly from the logical get and checked nonzero set.
    The miss witness contains index selection, descent, seed and reverse pops. -/
inductive Tail (s : State) (root q raw : Nat) : State → Nat → Prop where
  | hit {word} : Get s root q word → word ≠ 0 → Tail s root q raw s root
  | miss {t next} : raw < 2 ^ 256 - 1 → Get s root q 0 →
      SetNonzero s root q (raw + 1) t next → Tail s root q raw t next

theorem Tail.prepare {s t : State} {root q next : Nat} {raw : Nat}
    (tail : Tail s root q raw t next) : Prepare s root (q, effectiveOutcome raw) t next := by
  cases tail with
  | hit read fixed => exact .inherit read.read fixed
  | miss fits read set =>
    exact .set read.read (by simpa [storedWord, effectiveOutcome, fits] using set)

theorem Tail.history {s t : State} {root q next : Nat} {raw : Nat}
    (tail : Tail s root q raw t next) : History s t := by
  cases tail with
  | hit => exact .refl
  | miss _ _ set => exact .snoc .refl set

private theorem retainValidInput {s t : DecodedStore} {root : Nat}
    (rows : RowsExtend s t) (valid : ValidInput s root) : ValidInput t root := by
  have keep : FreshExtension (allocatedPrefix s) (allocatedPrefix t) := by
    intro id node read
    by_cases live : 0 < id ∧ id ≤ s.lastId
    · have retained := And.intro live.1 (Nat.le_trans live.2 rows.1)
      simpa [allocatedPrefix, retained, rows.2 id live.1 live.2] using
        (show some (s.nodes id).decode = some node from by simpa [allocatedPrefix, live] using read)
    · simp [allocatedPrefix, live] at read
  rcases valid with zero | ⟨rep, bit, patricia⟩
  · exact Or.inl zero
  · refine Or.inr ⟨rep, bit, ?_⟩
    induction patricia with
    | leaf live row width => exact .leaf live (keep _ _ row) width
    | branch live row _ _ lb rb sideL sideR agree width leftValid rightValid =>
      exact .branch live (keep _ _ row) leftValid rightValid lb rb sideL sideR agree width

private theorem Tail.validRoots {s t : State} {root q raw next : Nat}
    (tail : Tail s root q raw t next) (valid : s.Valid) (parent : ValidInput s.tree root) :
    ValidInput t.tree next ∧ (∀ old, ValidInput s.tree old → ValidInput t.tree old) := by
  cases tail with
  | hit => exact ⟨parent, fun _ old => old⟩
  | miss _ _ set =>
    obtain ⟨_, newValid, rows, _, _⟩ := set.questionUpdate valid
    exact ⟨newValid, fun _ => retainValidInput rows⟩

/-- Projected committed source effects. Availability comes from the source
    clock and successful setup checks. External child identity is audited
    separately from the coordinator parent link. -/
inductive Step (origin : Nat) : Ledger → Ledger → Prop where
  | install {s : Ledger} {child parent q : Nat} {raw : Nat} {t : State} {next : Nat} :
      child ≠ origin → s.branches child = none →
      (parent = origin ∨ s.branches parent ≠ none) →
      Tail s.store (s.root parent) q raw t next →
      Step origin s (s.install child ⟨parent, q, raw, next⟩ t)
  | reuse {s : Ledger} {child b} : s.branches child = some b → Step origin s s
  | frame {s : Ledger} : Step origin s s
  | rollback {s : Ledger} : Step origin s s

inductive Committed (origin : Nat) : Ledger → Prop where
  | empty : Committed origin Ledger.empty
  | snoc {s t} : Committed origin s → Step origin s t → Committed origin t

def ReadsPath (s : Ledger) (id : Nat) (edges : List Edge) : Prop :=
  ∃ tree, Represents (allocatedPrefix s.store.tree) (s.root id) tree ∧
    ∀ q, Reads s.store (s.root id) q (storedWord (firstProposal q edges))

structure Sound (origin : Nat) (s : Ledger) : Prop where
  valid : s.store.Valid
  rootValid : ∀ id, ValidInput s.store.tree (s.root id)
  originBlank : s.branches origin = none
  reads : ∀ id, (id = origin ∨ s.branches id ≠ none) →
    ∃ edges, Ancestry origin s id edges ∧ ReadsPath s id edges

private theorem firstAppend (q : Nat) (edges : List Edge) (edge : Edge) :
    firstProposal q (edges ++ [edge]) =
      (firstProposal q edges).or (firstProposal q [edge]) := by
  induction edges with
  | nil => rfl
  | cons head tail ih =>
    by_cases same : q = head.1 <;> simp [firstProposal, same, ih]

theorem Committed.sound {origin : Nat} {s : Ledger} (h : Committed origin s) : Sound origin s := by
  induction h with
  | empty =>
    refine ⟨initializedHistoryValid .refl, fun _ => Or.inl rfl, rfl, ?_⟩
    intro id live
    have same : id = origin := live.resolve_right (by simp [Ledger.empty])
    subst id
    exact ⟨[], .originBranch, .empty, .empty, emptyRootReads _⟩
  | snoc _ step ih =>
    cases step with
    | @install child parent q raw t next different fresh available tail =>
      have history := tail.history
      obtain ⟨newValid, retain⟩ := tail.validRoots ih.valid (ih.rootValid parent)
      refine ⟨(history.preserves ih.valid).1, ?_, ?_, ?_⟩
      · intro id
        by_cases same : id = child
        · simpa [Ledger.root, Ledger.install, same] using newValid
        · simpa [Ledger.root, Ledger.install, same] using retain _ (ih.rootValid id)
      · simpa [Ledger.install, Ne.symm different] using ih.originBlank
      intro id live
      by_cases same : id = child
      · subst id
        obtain ⟨edges, ancestry, tree, rep, read⟩ := ih.reads parent available
        have path := Path.advance tail.prepare Path.nil
        have result (query : Nat) := path.firstWrite ih.valid ⟨tree, rep⟩ (read query)
        obtain ⟨nextTree, nextRep⟩ := (result q).2.1
        refine ⟨edges ++ [(q, effectiveOutcome raw)], .child (b := ⟨parent, q, raw, next⟩) ?_ (ancestry.retain fresh), nextTree, ?_, ?_⟩
        · simp [Ledger.install]
        · simpa [Ledger.root, Ledger.install] using nextRep
        · intro query
          simpa [Ledger.root, Ledger.install, firstAppend] using (result query).2.2
      · obtain ⟨edges, ancestry, tree, rep, read⟩ :=
          ih.reads id (by simpa [Ledger.install, same] using live)
        refine ⟨edges, ancestry.retain fresh, tree, ?_, ?_⟩
        · simpa [Ledger.root, Ledger.install, same] using
            (history.preservesSnapshot ih.valid rep (Nat.le_refl tree.height)).1
        · intro query
          simpa [Ledger.root, Ledger.install, same] using
            readAcrossHistory history ih.valid rep (read query)
    | reuse _ => exact ih
    | frame => exact ih
    | rollback => exact ih

/-- Close the setter derivation using the committed prefix before the call. -/
theorem Committed.setNonzero {origin parent q value next key stop seedRoot : Nat}
    {s : Ledger} {t : State} {path : List Nat} {seedStore : DecodedStore}
    (prior : Committed origin s) (nonzero : value ≠ 0)
    (assigned : assignIndex s.store.indices q = some (key, t.indices))
    (descent : Descent s.store.tree key (s.root parent) path stop)
    (seed : insertAtStop s.store.tree stop key value = some (seedRoot, seedStore))
    (pops : runPops key path.reverse (seedRoot, seedStore) = some (next, t.tree)) :
    SetNonzero s.store (s.root parent) q value t next :=
  .success nonzero (prior.sound.rootValid parent) assigned descent seed pops

def publicDecode (word : Nat) : Bool × Nat :=
  if word = 0 then (false, 0) else (true, word - 1)

def publicOutcome (outcome : Option Outcome) : Bool × Nat :=
  match outcome with
  | none => (false, 0)
  | some o => (true, o.val)

theorem publicDecode_stored (outcome : Option Outcome) :
    publicDecode (storedWord outcome) = publicOutcome outcome := by
  cases outcome with
  | none => rfl
  | some o => simp [publicDecode, storedWord, publicOutcome]

/-- The coordinator's checked uint256 decoder agrees with the logical one
    on every word that this ledger can expose. -/
theorem coordinator_decode (outcome : Option Outcome) :
    let decoded := FixedInvalid.decode (Inv16Coordinator.encode outcome).toFin
    (decoded.1, decoded.2.val) = publicDecode (storedWord outcome) := by
  rw [publicDecode_stored]
  cases outcome with
  | none => rfl
  | some o =>
    change ((FixedInvalid.decode (Inv16Coordinator.encode (some o)).toFin).1,
      (FixedInvalid.decode (Inv16Coordinator.encode (some o)).toFin).2.val) = _
    rw [Inv16Coordinator.decodeEncoded]
    change (true, o.val % 2^256) = (true, o.val)
    have bound := o.property
    rw [Nat.mod_eq_of_lt (by omega)]

/-- Clauses 1 and 3, for each actual coordinator ancestry and all queries. -/
theorem first_ancestor {origin id : Nat} {s : Ledger} {edges : List Edge}
    (h : Committed origin s) (ancestry : Ancestry origin s id edges) (q : Nat) :
    Reads s.store (s.root id) q (storedWord (firstProposal q edges)) ∧
      publicDecode (storedWord (firstProposal q edges)) = publicOutcome (firstProposal q edges) := by
  have invariant := h.sound
  have available : id = origin ∨ s.branches id ≠ none := by
    cases ancestry with
    | originBranch => exact Or.inl rfl
    | child slot _ => exact Or.inr (by simp [slot])
  obtain ⟨canonical, path, _, _, read⟩ := invariant.reads id available
  rw [ancestry.unique invariant.originBlank path]
  exact ⟨read q, publicDecode_stored _⟩

theorem unprepared_absent {s : Ledger} {id : Nat} (blank : s.branches id = none) (q : Nat) :
    Reads s.store (s.root id) q 0 := by
  simpa [Ledger.root, blank] using emptyRootReads s.store q

theorem public_get {origin id q word : Nat} {s : Ledger} {edges : List Edge}
    (h : Committed origin s) (ancestry : Ancestry origin s id edges)
    (get : Get s.store (s.root id) q word) :
    publicDecode word = publicOutcome (firstProposal q edges) := by
  obtain ⟨read, decoded⟩ := first_ancestor h ancestry q
  rw [get.read.unique read]
  exact decoded

/-- Clause 2 also implies that no allocation occurs on a later same-question hit. -/
theorem later_fork {origin parent q next : Nat} {s : Ledger} {t : State} {edges : List Edge}
    {first : Outcome} {proposal : Nat} (h : Committed origin s)
    (ancestry : Ancestry origin s parent edges) (fixed : firstProposal q edges = some first)
    (tail : Tail s.store (s.root parent) q proposal t next) :
    t = s.store ∧ next = s.root parent ∧ Reads t next q (storedWord (some first)) := by
  have read := (first_ancestor h ancestry q).1
  rw [fixed] at read
  obtain ⟨rfl, rfl⟩ := tail.prepare.fixedUsesParent read (by simp [storedWord])
  exact ⟨rfl, rfl, read⟩

theorem invalid_and_absent :
    storedWord (some invalid) = 1 ∧ publicDecode 1 = (true, 0) ∧ publicDecode 0 = (false, 0) := by
  decide

/-- The unmanaged native registry can be joined using local installation
    provenance. The edge records the parent's fork question at the cut. -/
inductive NativePath (edgeAt : Nat → Option (Nat × Nat × Nat)) (origin : Nat) :
    Nat → List Edge → Prop where
  | start : NativePath edgeAt origin origin []
  | next {child parent q raw edges} : edgeAt child = some (parent, q, raw) →
      NativePath edgeAt origin parent edges →
      NativePath edgeAt origin child (edges ++ [(q, effectiveOutcome raw)])

theorem Ancestry.native {origin id : Nat} {s : Ledger} {edges : List Edge}
    {edgeAt : Nat → Option (Nat × Nat × Nat)}
    (a : Ancestry origin s id edges)
    (provenance : ∀ id b, s.branches id = some b →
      edgeAt id = some (b.parent, b.question, b.rawOutcome)) :
    NativePath edgeAt origin id edges := by
  induction a with
  | originBranch => exact .start
  | child slot _ ih => exact .next (provenance _ _ slot) ih

private def siblingIndices (q : Nat) : Indices := ⟨1, fun id => if id = q then 1 else 0⟩

private def invalidStore (q : Nat) : State :=
  ⟨siblingIndices q, ⟨1, fun row => if row = 1 then ⟨1, 1, 0, 0, 0⟩ else ⟨0, 0, 0, 0, 0⟩⟩⟩

private def siblingStore (q : Nat) : State :=
  ⟨siblingIndices q, ⟨2, fun row => if row = 2 then ⟨1, 2, 0, 0, 0⟩
    else (invalidStore q).tree.nodes row⟩⟩

private theorem insertInvalid (q : Nat) : SetNonzero State.empty 0 q 1 (invalidStore q) 1 := by
  exact .success (key := 1) (stop := 0) (seedRoot := 1) (path := []) (seedStore := (invalidStore q).tree)
    (by decide) (Or.inl rfl) rfl (.stop (by simp [stopsHere])) rfl rfl

/-- A new question can be inserted at the retained nonzero root after the
    sibling allocated its own row. The setter premise comes from the prefix. -/
private theorem insertAtRetainedRoot {origin left q : Nat} {s : Ledger}
    (prior : Committed origin s) (store : s.store = siblingStore q) (root : s.root left = 1) :
    ∃ other, other ≠ q ∧ ∃ t next, SetNonzero s.store (s.root left) other 1 t next := by
  let other : Nat := if q = 0 then 1 else 0
  have different : other ≠ q := by
    by_cases zero : q = 0
    · simp [other, zero]
    · simp [other, zero, Ne.symm zero]
  let indices : Indices := ⟨2, fun id => if id = other then 2 else (siblingIndices q).index id⟩
  let tree : DecodedStore := ⟨4, fun row => if row = 4 then ⟨1, 0, 1, 3, 2⟩
    else if row = 3 then ⟨2, 1, 0, 0, 0⟩ else (siblingStore q).tree.nodes row⟩
  refine ⟨other, different, ⟨indices, tree⟩, 4, prior.setNonzero (key := 2) (path := []) (stop := 1)
    (seedRoot := 4) (seedStore := tree) (by decide) ?_ ?_ ?_ rfl⟩
  · rw [store]
    simp [assignIndex, siblingStore, siblingIndices, indices, different, checkedIncrement]
  · rw [store, root]
    exact .stop (Or.inr (Or.inl rfl))
  · rw [store]
    simp [insertAtStop, leafUpdate, joinUpdate, allocate, checkedIncrement, siblingStore, invalidStore, tree]
    rfl

/-- Clause 4 in one committed ledger. Location names here stand for two
    admitted distinct child keys of the same parent. -/
theorem siblings (origin left right q : Nat) (leftFresh : left ≠ origin)
    (rightFresh : right ≠ origin) (distinct : right ≠ left) :
    ∃ s, Committed origin s ∧
      (∃ b, s.branches left = some b ∧ b.parent = origin) ∧
      (∃ b, s.branches right = some b ∧ b.parent = origin) ∧
      Reads s.store (s.root origin) q 0 ∧
      Reads s.store (s.root left) q 1 ∧ Reads s.store (s.root right) q 2 ∧
      (∃ other, other ≠ q ∧ ∃ t next, SetNonzero s.store (s.root left) other 1 t next) := by
  let l : Branch := ⟨origin, q, 0, 1⟩
  let r : Branch := ⟨origin, q, 1, 2⟩
  let before := Ledger.empty.install left l (invalidStore q)
  let after := before.install right r (siblingStore q)
  have first : Committed origin before :=
    .snoc .empty (.install leftFresh rfl (Or.inl rfl)
      (.miss (by decide) (.unindexed rfl) (insertInvalid q)))
  have beforeOrigin : before.root origin = 0 := by
    simp [before, Ledger.root, Ledger.install, Ledger.empty, Ne.symm leftFresh]
  have indexed : before.store.indices.index q = 1 := by
    simp [before, Ledger.install, invalidStore, siblingIndices]
  have insertYes : SetNonzero before.store (before.root origin) q 2 (siblingStore q) 2 := by
    refine first.setNonzero (key := 1) (stop := 0) (seedRoot := 2) (path := [])
      (seedStore := (siblingStore q).tree) (by decide) ?_ ?_ rfl rfl
    · simp [assignIndex, before, Ledger.install, invalidStore, siblingStore, siblingIndices]
    · rw [beforeOrigin]
      exact .stop (Or.inl rfl)
  have next : Tail before.store (before.root origin) q 1 (siblingStore q) 2 := by
    refine .miss (by decide) (.indexed (by simp [indexed]) ?_) insertYes
    rw [beforeOrigin]
    exact .empty
  have committed : Committed origin after :=
    .snoc first (.install rightFresh (by simp [before, Ledger.install, Ledger.empty, distinct])
      (Or.inl rfl) next)
  have leftSlot : after.branches left = some l := by
    simp [after, before, Ledger.install, Ne.symm distinct]
  have rightSlot : after.branches right = some r := by simp [after, Ledger.install]
  have leftPath := Ancestry.child leftSlot (Ancestry.originBranch (origin := origin))
  have rightPath := Ancestry.child rightSlot (Ancestry.originBranch (origin := origin))
  refine ⟨after, committed, ⟨l, leftSlot, rfl⟩, ⟨r, rightSlot, rfl⟩,
    unprepared_absent committed.sound.originBlank q, ?_, ?_,
    insertAtRetainedRoot committed rfl (by simp [Ledger.root, leftSlot, l])⟩
  · simpa [l, firstProposal] using (first_ancestor committed leftPath q).1
  · simpa [r, firstProposal] using (first_ancestor committed rightPath q).1

#print axioms Get.read
#print axioms Walk.total
#print axioms Ancestry.native
#print axioms siblings
#print axioms Committed.sound
#print axioms Committed.setNonzero
#print axioms first_ancestor
#print axioms public_get
#print axioms later_fork
#print axioms coordinator_decode
#print axioms invalid_and_absent

end Inv16FreshRoot.SourceLineage
