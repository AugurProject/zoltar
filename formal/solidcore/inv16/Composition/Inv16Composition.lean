import Inv16Coordinator
import Inv16Lineage

set_option warningAsError true

namespace Inv16FreshRoot.Composition

open QuestionMap Lineage
open AlreadyFixed (Action MapInterface Root Universe Word prepareTail)
open Inv16Coordinator (encode raw inheritedFixedOutcome)

private theorem wordFits (v : Option Outcome) : storedWord v < 2 ^ 256 := by
  cases v with
  | none => decide
  | some o => exact FirstWrite.encodedInRange o

private theorem encodedNat (v : Option Outcome) : (encode v).toNat = storedWord v :=
  Nat.mod_eq_of_lt (wordFits v)

/-- Observe the eventual successful decoded lookup, rejecting out-of-range words. -/
noncomputable def get (s : State) (root : Root) (q : Word) : Option Word := by
  classical
  exact if h : ∃ w, Reads s root.toNat q.toNat w ∧ w < 2 ^ 256
    then some (BitVec.ofNat 256 h.choose) else none

private theorem getEncoded {s : State} {root : Root} {q : Word} {v : Option Outcome}
    (read : Reads s root.toNat q.toNat (storedWord v)) : get s root q = some (encode v) := by
  classical
  have found : ∃ w, Reads s root.toNat q.toNat w ∧ w < 2 ^ 256 := ⟨_, read, wordFits v⟩
  unfold get
  rw [dite_eq_left found, found.choose_spec.1.unique read]
  rfl

/-- Pin the setter to this modeled invocation and its successful result. -/
private noncomputable def writeMap {s t : State} {r n : Root} {q w : Word}
    (_step : SetNonzero s r.toNat q.toNat w.toNat t n.toNat) : MapInterface State := by
  classical
  exact ⟨get, fun store root question word =>
    if (store, root, question, word) = (s, r, q, w) then some (t, n) else none⟩

private noncomputable def inheritMap : MapInterface State := ⟨get, fun _ _ _ _ => none⟩

def publicValue : Option Outcome → Bool × FixedInvalid.Uint256
  | none => (false, 0)
  | some o => (true, (raw o).toFin)

theorem publicRead (map : MapInterface State) (observe : map.get = get)
    {s : State} {roots : Universe → Root} {u : Universe} {q : Word} {v : Option Outcome}
    (read : Reads s (roots u).toNat q.toNat (storedWord v)) :
    inheritedFixedOutcome map s roots u q = some (publicValue v) := by
  rw [inheritedFixedOutcome, observe, getEncoded read]
  exact congrArg some (Inv16Coordinator.decodeEncoded v)

/-- The modeled tail selects this store and root, with the exact reached calls. -/
def Selected (s t : State) (roots : Universe → Root) (questions : Universe → Word)
    (parent child : Universe) (next : Nat) (proposal : Outcome) (old : Option Outcome) : Prop :=
  ∃ (map : MapInterface State) (result : AlreadyFixed.Result State), map.get = get ∧
    prepareTail map s roots questions parent child (raw proposal) = some result ∧
    result.store = t ∧ result.fixedRoots child = BitVec.ofNat 64 next ∧
    result.actions = ([.get (roots parent) (questions parent)] ++
      (if old = none then [.set (roots parent) (questions parent) (encode (some proposal))]
        else []) ++ [.assignFixedRoot child (BitVec.ofNat 64 next)]) ∧
    inheritedFixedOutcome map result.store result.fixedRoots child (questions parent) =
      some (publicValue (old.or (some proposal)))

/-- Run the reached tail against an actual modeled prepare step, and carry the
    selected root invariant to the next edge. -/
theorem selectedPrepare {s t : State} {roots : Universe → Root} {questions : Universe → Word}
    {parent child : Universe} {next : Nat} {proposal : Outcome} {old : Option Outcome}
    (valid : s.Valid) (rootValid : ValidInput s.tree (roots parent).toNat)
    (read : Reads s (roots parent).toNat (questions parent).toNat (storedWord old))
    (step : Prepare s (roots parent).toNat ((questions parent).toNat, proposal) t next)
    (nextFits : next < 2 ^ 64) :
    t.Valid ∧ ValidInput t.tree next ∧
      Selected s t roots questions parent child next proposal old := by
  classical
  have join (map : MapInterface State) (observe : map.get = get)
      (insert : old = none →
        ∃ nextStore nextRoot,
          map.set s (roots parent) (questions parent) (encode (some proposal)) =
            some (nextStore, nextRoot) ∧
          map.get nextStore nextRoot (questions parent) = some (encode (some proposal))) :=
    Inv16Coordinator.selectedEdge map s roots questions parent child proposal (fun _ => old)
      (observe ▸ getEncoded read) insert
  cases step with
  | set absent write =>
    have missing : old = none := (FirstWrite.emptyWord old).mp (read.unique absent)
    subst old
    have facts := write.questionUpdate valid
    obtain ⟨bound, update⟩ := facts.2.2.2.1
    have after : Reads t next (questions parent).toNat (storedWord (some proposal)) :=
      ⟨bound, fun fuel enough => by simpa using update fuel enough (questions parent).toNat⟩
    have encodedStep : SetNonzero s (roots parent).toNat (questions parent).toNat
        (encode (some proposal)).toNat t (BitVec.ofNat 64 next).toNat := by
      simpa only [encodedNat, BitVec.toNat_ofNat, Nat.mod_eq_of_lt nextFits] using write
    have afterBits : Reads t (BitVec.ofNat 64 next).toNat (questions parent).toNat
        (storedWord (some proposal)) := by
      simpa only [BitVec.toNat_ofNat, Nat.mod_eq_of_lt nextFits] using after
    let map := writeMap encodedStep
    have writeCall : map.set s (roots parent) (questions parent) (encode (some proposal)) =
        some (t, BitVec.ofNat 64 next) := by simp [map, writeMap]
    obtain ⟨result, tail, selected⟩ :=
      join map rfl (fun _ => ⟨t, BitVec.ofNat 64 next, writeCall, getEncoded afterBits⟩)
    obtain ⟨actual, run, actions, root, store, _⟩ :=
      Inv16Coordinator.firstFix map s t roots questions parent child proposal (BitVec.ofNat 64 next)
        (getEncoded read) writeCall (getEncoded afterBits)
    have same := Option.some.inj (run.symm.trans tail)
    subst result
    refine ⟨facts.1, facts.2.1, map, actual, rfl, run, store, root, ?_, ?_⟩
    · simpa using actions
    · simpa [(FirstWrite.prepareEdgeRules Word).writeMissing (fun _ => none) (questions parent) proposal rfl,
        Inv16Coordinator.decodeEncoded, publicValue] using selected
  | inherit hit nonzero =>
    cases old with
    | none => exact False.elim (nonzero (hit.unique read))
    | some old =>
      obtain ⟨result, tail, selected⟩ := join inheritMap rfl (by simp)
      obtain ⟨actual, run, actions, root, store, _⟩ :=
        Inv16Coordinator.inheritFix inheritMap s roots questions parent child (raw proposal) old
          (getEncoded read)
      have same := Option.some.inj (run.symm.trans tail)
      subst result
      refine ⟨valid, rootValid, inheritMap, actual, rfl, run, store, by simpa using root, ?_, ?_⟩
      · simpa using actions
      · simpa [(FirstWrite.prepareEdgeRules Word).keepFixed (fun _ => some old) (questions parent) proposal old rfl,
          Inv16Coordinator.decodeEncoded, publicValue] using selected

private theorem keepValid {s t : DecodedStore} {root : Nat}
    (rows : RowsExtend s t) (valid : ValidInput s root) : ValidInput t root := by
  have keep : FreshExtension (allocatedPrefix s) (allocatedPrefix t) := by
    intro id node read
    by_cases live : 0 < id ∧ id ≤ s.lastId
    · simpa [allocatedPrefix, live.1, live.2, Nat.le_trans live.2 rows.1,
        rows.2 id live.1 live.2] using read
    · simp [allocatedPrefix, live] at read
  rcases valid with zero | ⟨rep, bit, patricia⟩
  · exact .inl zero
  · refine .inr ⟨rep, bit, ?_⟩
    induction patricia with
    | leaf nz read width => exact .leaf nz (keep _ _ read) width
    | branch nz read _ _ lb rb lbit rbit shared width left right =>
      exact .branch nz (keep _ _ read) left right lb rb lbit rbit shared width

theorem historyValidInput {s t : State} {root : Nat} (history : History s t)
    (valid : s.Valid) (rootValid : ValidInput s.tree root) : ValidInput t.tree root := by
  induction history with
  | refl => exact rootValid
  | snoc prior write ih =>
    exact keepValid (write.questionUpdate (prior.preserves valid).1).2.2.1 ih

private theorem allocateCapacity {s t : DecodedStore} {row : StorageNode} {n : Nat}
    (success : allocate s row = some (n, t)) : t.lastId < 2 ^ 64 := by
  by_cases fits : s.lastId + 1 < 2 ^ 64 <;> simp [allocate, checkedIncrement, fits] at success
  obtain ⟨_, rfl⟩ := success
  exact fits

private theorem joinCapacity {s t : DecodedStore} {l r n : Nat}
    (before : s.lastId < 2 ^ 64) (success : joinUpdate s l r = some (n, t)) :
    t.lastId < 2 ^ 64 := by
  unfold joinUpdate at success
  split at success
  · cases success
    exact before
  · split at success
    · cases success
      exact before
    · exact allocateCapacity success

private theorem seedCapacity {s t : DecodedStore} {stop key value n : Nat}
    (success : insertAtStop s stop key value = some (n, t)) : t.lastId < 2 ^ 64 := by
  cases seed : leafUpdate s key value with
  | none => simp [insertAtStop, seed] at success
  | some pair =>
    obtain ⟨fresh, middle⟩ := pair
    have capacity := allocateCapacity seed
    simp only [insertAtStop, seed] at success
    split at success
    · cases success
      exact capacity
    · split at success <;> exact joinCapacity capacity success

private theorem popsCapacity {s t : DecodedStore} {key seed n : Nat} {parents : List Nat}
    (capacity : s.lastId < 2 ^ 64)
    (success : runPops key parents (seed, s) = some (n, t)) : t.lastId < 2 ^ 64 := by
  induction parents generalizing s seed with
  | nil =>
    cases success
    exact capacity
  | cons parent parents ih =>
    cases pop : popParent key parent (seed, s) with
    | none => simp [runPops, pop] at success
    | some pair =>
      obtain ⟨next, middle⟩ := pair
      have middleCapacity : middle.lastId < 2 ^ 64 := by
        simp only [popParent, rebuildAncestor] at pop
        split at pop <;> exact joinCapacity capacity pop
      exact ih middleCapacity (by simpa [runPops, pop] using success)

private theorem writeCapacity {s t : State} {root q word n : Nat}
    (write : SetNonzero s root q word t n) : t.tree.lastId < 2 ^ 64 := by
  cases write with
  | success _ _ _ _ seed pops => exact popsCapacity (seedCapacity seed) pops

private theorem historyCapacity {s t : State} (history : History s t)
    (before : s.tree.lastId < 2 ^ 64) : t.tree.lastId < 2 ^ 64 := by
  cases history with
  | refl => exact before
  | snoc _ write => exact writeCapacity write

private theorem rootFits {s : DecodedStore} {root : Nat} (valid : ValidInput s root)
    (capacity : s.lastId < 2 ^ 64) : root < 2 ^ 64 := by
  have allocated {node : Node} (read : allocatedPrefix s root = some node) : root < 2 ^ 64 := by
    unfold allocatedPrefix at read
    split at read
    · rename_i live
      exact Nat.lt_of_le_of_lt live.2 capacity
    · contradiction
  rcases valid with rfl | ⟨rep, bit, patricia⟩
  · decide
  · cases patricia with
    | leaf _ read _ => exact allocated read
    | branch _ read => exact allocated read

private theorem prepareValid {s t : State} {root next : Nat} {edge : Edge}
    (step : Prepare s root edge t next) (valid : s.Valid) (rootValid : ValidInput s.tree root)
    (capacity : s.tree.lastId < 2 ^ 64) :
    t.Valid ∧ ValidInput t.tree next ∧ t.tree.lastId < 2 ^ 64 := by
  cases step with
  | set _ write =>
    have facts := write.questionUpdate valid
    exact ⟨facts.1, facts.2.1, writeCapacity write⟩
  | inherit => exact ⟨valid, rootValid, capacity⟩

/-- Each edge can be run with any coordinator inputs that name its parent
    root and fork question. Interleavings retain the lineage's root handle. -/
inductive CheckedPath : State → Nat → List Edge → State → Nat → Prop where
  | nil : CheckedPath s root [] s root
  | advance :
      Prepare s root (q, proposal) t next →
      ValidInput t.tree next →
      (∀ (roots : Universe → Root) (questions : Universe → Word) (parent child : Universe),
        (roots parent).toNat = root → (questions parent).toNat = q →
        ∃ old, Reads s root q (storedWord old) ∧
          Selected s t roots questions parent child next proposal old) →
      CheckedPath t next edges u tip →
      CheckedPath s root ((q, proposal) :: edges) u tip
  | interleave :
      History s t → ValidInput t.tree root →
      CheckedPath t root edges u tip → CheckedPath s root edges u tip

theorem checkPath {s t : State} {root tip : Nat} {edges : List Edge}
    (path : Path s root edges t tip) (valid : s.Valid) (rootValid : ValidInput s.tree root)
    (capacity : s.tree.lastId < 2 ^ 64)
    (reads : ∀ q, ∃ old, Reads s root q (storedWord old)) :
    CheckedPath s root edges t tip ∧ ValidInput t.tree tip ∧ t.tree.lastId < 2 ^ 64 := by
  induction path with
  | nil => exact ⟨.nil, rootValid, capacity⟩
  | @advance s root edge t next edges u tip step _ ih =>
    obtain ⟨q, proposal⟩ := edge
    obtain ⟨valid', rootValid', capacity'⟩ := prepareValid step valid rootValid capacity
    have reads' : ∀ k, ∃ value, Reads t next k (storedWord value) := by
      intro k
      obtain ⟨old, read⟩ := reads k
      exact ⟨_, ((Path.advance step Path.nil).firstWriteFromValid valid rootValid read).2.2⟩
    obtain ⟨tail, tipValid, tipCapacity⟩ := ih valid' rootValid' capacity' reads'
    refine ⟨.advance step rootValid' ?_ tail, tipValid, tipCapacity⟩
    intro roots questions parent child atRoot atQuestion
    obtain ⟨old, read⟩ := reads q
    refine ⟨old, read, (selectedPrepare (roots := roots) (questions := questions)
      (parent := parent) (child := child) valid ?_ ?_ ?_ (rootFits rootValid' capacity')).2.2⟩
    · simpa only [atRoot] using rootValid
    · simpa only [atRoot, atQuestion] using read
    · simpa only [atRoot, atQuestion] using step
  | @interleave s t root edges u tip history _ ih =>
    have rootValid' := historyValidInput history valid rootValid
    have reads' : ∀ q, ∃ old, Reads t root q (storedWord old) := by
      intro q
      obtain ⟨old, read⟩ := reads q
      refine ⟨old, ?_⟩
      have kept := ((Path.interleave history Path.nil).firstWriteFromValid valid rootValid read).2.2
      cases old <;> simpa [firstProposal] using kept
    obtain ⟨tail, tipValid, tipCapacity⟩ :=
      ih (history.preserves valid).1 rootValid' (historyCapacity history capacity) reads'
    exact ⟨.interleave history rootValid' tail, tipValid, tipCapacity⟩

/-- An empty-root lineage realizes each selected edge and exposes its first proposal
    through the coordinator's public decoder at the final root. -/
theorem firstProposalPublic {s t : State} {tip : Nat} {edges : List Edge}
    (history : History State.empty s) (path : Path s 0 edges t tip) :
    CheckedPath s 0 edges t tip ∧ ValidInput t.tree tip ∧ tip < 2 ^ 64 ∧
      ∀ (map : MapInterface State) (roots : Universe → Root) (u : Universe) (q : Word),
        map.get = get → (roots u).toNat = tip →
        inheritedFixedOutcome map t roots u q = some (publicValue (firstProposal q.toNat edges)) := by
  obtain ⟨checked, tipValid, capacity⟩ := checkPath path (initializedHistoryValid history)
    (.inl rfl) (historyCapacity history (by decide)) (fun q => ⟨none, emptyRootReads s q⟩)
  refine ⟨checked, tipValid, rootFits tipValid capacity, ?_⟩
  intro map roots u q observe root
  apply publicRead map observe
  rw [root]
  exact decodedCatalogue.1 history path

/-- A later prepare at an already fixed question selects the parent's root,
    retains the store, and issues only the getter and assignment. -/
theorem inheritedPublic {s t u : State} {root tip next : Nat} {edges : List Edge}
    {old proposal : Outcome} {roots : Universe → Root} {questions : Universe → Word}
    {parent child : Universe}
    (history : History State.empty s) (rootValid : ValidInput s.tree root)
    (fixed : Reads s root (questions parent).toNat (storedWord (some old)))
    (path : Path s root edges t tip)
    (step : Prepare t tip ((questions parent).toNat, proposal) u next)
    (atRoot : (roots parent).toNat = tip) :
    u = t ∧ next = tip ∧ Selected t u roots questions parent child next proposal (some old) := by
  obtain ⟨sameStore, sameRoot, read⟩ := decodedCatalogue.2.1 history rootValid fixed path step
  have preserve {a b : State} {r n : Nat} {es : List Edge}
      (p : Path a r es b n) (v : a.Valid) (rv : ValidInput a.tree r)
      (cap : a.tree.lastId < 2 ^ 64) :
      b.Valid ∧ ValidInput b.tree n ∧ b.tree.lastId < 2 ^ 64 := by
    induction p with
    | nil => exact ⟨v, rv, cap⟩
    | advance edge _ ih =>
      obtain ⟨v', rv', cap'⟩ := prepareValid edge v rv cap
      exact ih v' rv' cap'
    | interleave later _ ih =>
      exact ih (later.preserves v).1 (historyValidInput later v rv) (historyCapacity later cap)
  obtain ⟨valid, tipValid, capacity⟩ := preserve path (initializedHistoryValid history)
    rootValid (historyCapacity history (by decide))
  refine ⟨sameStore, sameRoot, ?_⟩
  exact (selectedPrepare valid (by simpa only [atRoot] using tipValid)
    (by simpa only [atRoot, sameStore, sameRoot] using read)
    (by simpa only [atRoot] using step)
    (by simpa only [sameRoot] using rootFits tipValid capacity)).2.2

/-- The same shared store exposes absence at the parent, Invalid at the first
    child, and a different fixed outcome at the second child. -/
theorem sameStoreSiblings :
    ∃ (s : State) (other : Outcome), other.val ≠ 0 ∧
      CheckedPath State.empty 0 [(42, invalid)] s 1 ∧
      CheckedPath State.empty 0 [(42, other)] s 2 ∧
      ∀ (map : MapInterface State) (roots : Universe → Root) (parent left right : Universe),
        map.get = get →
        roots parent = 0 → roots left = 1 → roots right = 2 →
        inheritedFixedOutcome map s roots parent 42 = some (false, 0) ∧
        inheritedFixedOutcome map s roots left 42 = some (true, FixedInvalid.invalid) ∧
        inheritedFixedOutcome map s roots right 42 = some (true, (raw other).toFin) := by
  obtain ⟨s, other, nonzero, leftPath, rightPath, parentRead, leftRead, rightRead⟩ :=
    decodedCatalogue.2.2.2
  refine ⟨s, other, nonzero, (firstProposalPublic .refl leftPath).1,
    (firstProposalPublic .refl rightPath).1, ?_⟩
  intro map roots parent left right observe parentRoot leftRoot rightRoot
  refine ⟨?_, ?_, ?_⟩
  · exact publicRead map observe (v := none) (by simpa [parentRoot] using! parentRead)
  · have read := publicRead map observe (s := s) (roots := roots) (u := left) (q := 42) (v := some invalid)
        (by simpa [leftRoot, storedWord, invalid] using leftRead)
    have invalidCode : (raw invalid).toFin = FixedInvalid.invalid := by decide
    simpa [publicValue, invalidCode] using read
  · exact publicRead map observe (v := some other) (by simpa [rightRoot] using rightRead)

#print axioms selectedPrepare
#print axioms firstProposalPublic
#print axioms inheritedPublic
#print axioms sameStoreSiblings

end Inv16FreshRoot.Composition
