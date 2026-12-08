import Inv16FirstFixExecution

set_option warningAsError true

namespace Inv16FreshRoot.PrepareHistory

open Getter QuestionMap SetterStorage
open AlreadyFixed (Universe)
open CoordinatorStorage (assignRoot assignedRoot childKey publicRead readRoot rootSlot)
open Inv16Coordinator (encode raw)
open Lineage (Edge Outcome Path firstProposal storedWord)

private abbrev base := CoordinatorStorage.Layout.fixedTree
abbrev Branches := Universe → Option (List Edge)

def install (branches : Branches) (child : Universe) (edges : List Edge) : Branches :=
  fun u => if u = child then some edges else branches u

def initialBranches (origin : Universe) : Branches :=
  fun u => if u = origin then some [] else none

def zeroStore : Storage := fun _ => 0

/-- The modeled account may change other fields, including neighbors of the
packed root. Observe exactly the fields required at the next cut. -/
structure Frame (s : State) (branches : Branches) (before after : Storage) : Prop where
  nodeCount : after (nodeCounter base) = before (nodeCounter base)
  indexCount : after (indexCounter base) = before (indexCounter base)
  index : ∀ q, readIndex after base q = readIndex before base q
  row : ∀ id, 0 < id → id ≤ s.tree.lastId →
    readRow after (treeBase base) (BitVec.ofNat 64 id) =
      readRow before (treeBase base) (BitVec.ofNat 64 id)
  root : ∀ u edges, branches u = some edges → readRoot after u = readRoot before u

/-- Whole-word agreement is sufficient for the field-level frame.
The root clause permits packed neighboring writes by checking the field. -/
theorem frame_of_words {s branches before after}
    (node : after (nodeCounter base) = before (nodeCounter base))
    (index : after (indexCounter base) = before (indexCounter base))
    (indices : ∀ q, after (indexSlot base q) = before (indexSlot base q))
    (rows : ∀ id, 0 < id → id ≤ s.tree.lastId →
      ∀ slot ∈ rowSlots base id, after slot = before slot)
    (roots : ∀ u es, branches u = some es → readRoot after u = readRoot before u) :
    Frame s branches before after := by
  refine ⟨node, index, fun q => ?_, fun id live bounded => ?_, roots⟩
  · exact congrArg (fun w => field 64 w 0) (indices q)
  · have key := rows id live bounded (rowBase base id + Layout.key) (by simp [rowSlots])
    have value := rows id live bounded (rowBase base id + Layout.value) (by simp [rowSlots])
    have links := rows id live bounded (rowBase base id + Layout.links) (by simp [rowSlots])
    unfold readRow
    change Row.mk (after (rowBase base id + Layout.key)) (after (rowBase base id + Layout.value))
      (field 64 (after (rowBase base id + Layout.links)) Layout.leftByte)
      (field 64 (after (rowBase base id + Layout.links)) Layout.rightByte)
      (field 16 (after (rowBase base id + Layout.links)) Layout.bitByte) = _
    rw [key, value, links]
    rfl

structure Represented (s : State) (storage : Storage) (branches : Branches) : Prop where
  history : History State.empty s
  map : CoordinatorStorage.StorageRep s storage
  counters : CounterRep s storage base
  fits : ∀ id, RowFits (s.tree.nodes id)
  paths : ∀ u edges, branches u = some edges →
    Path State.empty 0 edges s (readRoot storage u).toNat

theorem initialized (origin : Universe) :
    Represented State.empty zeroStore (initialBranches origin) := by
  have zeroFits : RowFits ⟨0, 0, 0, 0, 0⟩ := ⟨by decide, by decide, by decide, by decide, by decide⟩
  refine ⟨.refl, ⟨?_, fun _ => rfl⟩, ⟨rfl, rfl⟩, fun _ => zeroFits, ?_⟩
  · change allocatedPrefix State.empty.tree = allocatedPrefix (decodeTree zeroStore (treeBase base))
    funext id
    have zero : (decodeTree zeroStore (treeBase base)).lastId = 0 := rfl
    by_cases h : id = 0 <;> simp [allocatedPrefix, State.empty, zero, h]
  · intro u edges known
    by_cases he : u = origin
    · simp [initialBranches, he] at known
      subst edges
      have root : (readRoot zeroStore u).toNat = 0 := by
        simp [readRoot, field, zeroStore]
      rw [root]
      exact .nil
    · simp [initialBranches, he] at known

theorem Frame.transport {s branches before after}
    (frame : Frame s branches before after) (rep : Represented s before branches) :
    Represented s after branches := by
  have node := (congrArg (fun word => (field 64 word Layout.lastIdByte).toNat)
    frame.nodeCount).trans rep.counters.1
  have index := (congrArg (fun word => (field 64 word 0).toNat)
    frame.indexCount).trans rep.counters.2
  refine ⟨rep.history, ⟨?_, fun q => (rep.map.index q).trans
    (congrArg BitVec.toNat (frame.index q)).symm⟩, ⟨node, index⟩, rep.fits, ?_⟩
  · have old : (decodeTree before (treeBase base)).lastId = s.tree.lastId := rep.counters.1
    have new : (decodeTree after (treeBase base)).lastId = s.tree.lastId := node
    change allocatedPrefix s.tree = allocatedPrefix (decodeTree after (treeBase base))
    rw [rep.map.tree]
    change allocatedPrefix (decodeTree before (treeBase base)) = _
    funext id
    by_cases live : 0 < id ∧ id ≤ s.tree.lastId
    · simp [allocatedPrefix, old, new, live]
      change ((readRow before (treeBase base) (BitVec.ofNat 64 id)).toModel).decode = _
      rw [← frame.row id live.1 live.2]
      rfl
    · simp [allocatedPrefix, old, new, live]
  · intro u es known
    rw [frame.root u es known]
    exact rep.paths u es known

private theorem appendEdge {s t u : State} {root tip next : Nat}
    {edges : List Edge} {edge : Edge}
    (path : Path s root edges t tip) (step : Lineage.Prepare t tip edge u next) :
    Path s root (edges ++ [edge]) u next := by
  induction path with
  | nil => exact .advance step .nil
  | advance first _ ih => exact .advance first (ih step)
  | interleave writes _ ih => exact .interleave writes (ih step)

private theorem appendWrites {s t u : State} {root tip : Nat} {edges : List Edge}
    (path : Path s root edges t tip) (writes : History t u) : Path s root edges u tip := by
  induction path with
  | nil => exact .interleave writes .nil
  | advance first _ ih => exact .advance first (ih writes)
  | interleave first _ ih => exact .interleave first (ih writes)

/-- Abstract rows outside an allocation interval are unchanged. This
includes all out-of-range Nat IDs, which have no physical uint64 address. -/
private def Allocates (s t : DecodedStore) : Prop :=
  s.lastId ≤ t.lastId ∧
  ∀ id, ¬ (s.lastId < id ∧ id ≤ t.lastId) → t.nodes id = s.nodes id

private theorem allocatesRefl (s : DecodedStore) : Allocates s s :=
  ⟨Nat.le_refl _, fun _ _ => rfl⟩

private theorem allocatesTrans {s t u} (a : Allocates s t) (b : Allocates t u) : Allocates s u := by
  refine ⟨Nat.le_trans a.1 b.1, fun id outside => ?_⟩
  rw [b.2 id (by have := a.1; omega), a.2 id (by have := b.1; omega)]

private theorem allocRows {before map c row next}
    (h : SetterTrace.alloc before map c row = some next) : Allocates c.tree next.tree := by
  by_cases room : c.tree.lastId + 1 < 2 ^ 64
  · simp [SetterTrace.alloc, allocate, checkedIncrement, room] at h
    subst next
    refine ⟨Nat.le_succ _, fun id outside => ?_⟩
    change (if id = c.tree.lastId + 1 then row else c.tree.nodes id) = c.tree.nodes id
    apply ite_eq_right
    intro same
    exact outside ⟨by omega, by simp [same]⟩
  · simp [SetterTrace.alloc, allocate, checkedIncrement, room] at h

private theorem joinRows {before map c l r next}
    (h : SetterTrace.join before map c l r = some next) : Allocates c.tree next.tree := by
  unfold SetterTrace.join at h
  split at h
  · cases h
    exact allocatesRefl _
  · split at h
    · cases h
      exact allocatesRefl _
    · exact allocRows h

private theorem seedRows {before map c stop key value next}
    (h : SetterTrace.seed before map c stop key value = some next) : Allocates c.tree next.tree := by
  cases leaf : SetterTrace.alloc before map c ⟨key, value, 0, 0, 0⟩ with
  | none => simp [SetterTrace.seed, leaf] at h
  | some first =>
    simp only [SetterTrace.seed, leaf] at h
    split at h
    · cases h
      exact allocRows leaf
    · split at h <;> exact allocatesTrans (allocRows leaf) (joinRows h)

private theorem popRows {before map c key parent next}
    (h : SetterTrace.pop before map key parent c = some next) : Allocates c.tree next.tree := by
  unfold SetterTrace.pop at h
  dsimp only at h
  split at h <;> exact joinRows h

private theorem popsRows {before map key c next path}
    (h : SetterTrace.pops before map key path c = some next) : Allocates c.tree next.tree := by
  induction path generalizing c with
  | nil =>
    cases h
    exact allocatesRefl _
  | cons parent rest ih =>
    cases p : SetterTrace.pop before map key parent c with
    | none => simp [SetterTrace.pops, p] at h
    | some mid => exact allocatesTrans (popRows p) (ih (by simpa [SetterTrace.pops, p] using h))

private theorem runRows {before map q value s root out}
    (h : SetterTrace.run before map q value s root = some out) :
    Allocates s.tree out.state.tree := by
  unfold SetterTrace.run at h
  split at h
  · contradiction
  · cases indexed : assignIndex s.indices q.toNat with
    | none => simp [indexed] at h
    | some indexedResult =>
      obtain ⟨key, indices⟩ := indexedResult
      cases descent : SetterTrace.descend s.tree key 257 root.toNat with
      | none => simp [indexed, descent] at h
      | some found =>
        obtain ⟨path, stop⟩ := found
        let c : SetterTrace.Cursor := ⟨root.toNat, s.tree, SetterTrace.indexWrites before map q s.indices key⟩
        change ((assignIndex s.indices q.toNat).bind fun (key, indices) =>
          (SetterTrace.descend s.tree key 257 root.toNat).bind fun (path, stop) =>
            (SetterTrace.seed before map
              ⟨root.toNat, s.tree, SetterTrace.indexWrites before map q s.indices key⟩
              stop key value.toNat).bind fun initial =>
                (SetterTrace.pops before map key path.reverse initial).bind fun final =>
                  some (⟨indices, final⟩ : SetterTrace.Result)) = some out at h
        simp only [indexed, descent, Option.bind_some] at h
        change ((SetterTrace.seed before map c stop key value.toNat).bind fun initial =>
          (SetterTrace.pops before map key path.reverse initial).bind fun final =>
            some (⟨indices, final⟩ : SetterTrace.Result)) = some out at h
        cases seed : SetterTrace.seed before map c stop key value.toNat with
        | none => simp [seed] at h
        | some first =>
          cases pops : SetterTrace.pops before map key path.reverse first with
          | none => simp [seed, pops] at h
          | some final =>
            have eq : (⟨indices, final⟩ : SetterTrace.Result) = out := by
              simpa [seed, pops] using h
            subst out
            exact allocatesTrans (seedRows seed) (popsRows pops)

private theorem effectsOutside {slot writes}
    (away : ∀ write ∈ writes, slot ≠ write.1) : effectsOf writes slot = none := by
  induction writes with
  | nil => rfl
  | cons write tail ih =>
    simp [effectsOf, ih (fun w atTail => away w (List.mem_cons_of_mem _ atTail)), away write (by simp)]

structure Invocation where
  parent : Universe
  outcome : Word
  childReply : Universe
  canonical : childReply = childKey parent outcome

/-- Labels for one authenticated invocation and its configured Zoltar. -/
structure CallSite where
  coordinator : Nat
  pool : Nat
  zoltar : Nat
  transaction : Nat
  position : Nat

/-- Slot zero is the native Zoltar universe mapping. Its struct layout is
checked by the same native compiler as the coordinator layout. -/
def universeSlot (u : Universe) : Word :=
  mappingSlot (u.zeroExtend 256) 0

def universeForkTime (storage : Storage) (u : Universe) : Word :=
  storage (universeSlot u)

def universeQuestion (storage : Storage) (u : Universe) : Word :=
  storage (universeSlot u + 1)

def universeOutcome (storage : Storage) (u : Universe) : Word :=
  storage (universeSlot u + 2)

def universeToken (storage : Storage) (u : Universe) : BitVec 160 :=
  field 160 (storage (universeSlot u + 3)) 0

def universeParent (storage : Storage) (u : Universe) : Universe :=
  field 248 (storage (universeSlot u + 4)) 0

/-- Evidence of a canonical installation, either created at setup or
retained from an earlier deployment. The installed parent and outcome
must both match, including on the native token reuse path. -/
structure NativeChild (call : CallSite) (request : Invocation) where
  site : CallSite
  sameCall : site = call
  key : Universe
  selected : key = request.childReply
  parent : Universe
  parentMatches : parent = request.parent
  outcome : Word
  outcomeMatches : outcome = request.outcome
  token : BitVec 160
  installed : token ≠ 0
  setupReturn : Nat
  setupReached : call.position < setupReturn

/-- The authenticated universe tuple read after child setup. The parent's
question is independent of the child record's mutable fork question. -/
structure ForkReply (call : CallSite) (request : Invocation) where
  site : CallSite
  sameCall : site = call
  queried : Universe
  atParent : queried = request.parent
  forkTime : Word
  forked : forkTime ≠ 0
  question : Word
  outcome : Word
  token : BitVec 160
  parent : Universe

/-- The coordinator's prepared flag sits at byte zero of the root word. -/
def prepared (storage : Storage) (child : Universe) : Bool :=
  field 8 (storage (rootSlot child)) 0 != 0

structure FreshCut (call : CallSite) (request : Invocation) where
  native : NativeChild call request
  reply : ForkReply call request
  proposal : Outcome
  exactOutcome : raw proposal = request.outcome
  storage : Storage
  markedPrepared : prepared storage request.childReply = true
  parentWord : Word
  packedRead : storage (rootSlot request.parent) = parentWord
  zoltarStorage : Storage
  nativeParent : universeParent zoltarStorage native.key = native.parent
  nativeOutcome : universeOutcome zoltarStorage native.key = native.outcome
  nativeToken : universeToken zoltarStorage native.key = native.token
  forkTimeRead : universeForkTime zoltarStorage reply.queried = reply.forkTime
  questionRead : universeQuestion zoltarStorage reply.queried = reply.question
  rootReadPosition : Nat
  replyPosition : Nat
  afterSetup : native.setupReturn < rootReadPosition
  afterRoot : rootReadPosition < replyPosition

theorem FreshCut.operands {call request} (cut : FreshCut call request) :
    cut.native.key = childKey request.parent (raw cut.proposal) ∧
    cut.reply.queried = request.parent ∧
    readRoot cut.storage request.parent = cut.parentWord.extractLsb' 184 64 := by
  exact ⟨cut.native.selected.trans (request.canonical.trans (by rw [cut.exactOutcome])),
    cut.reply.atParent, (CoordinatorStorage.packedExtraction ..).trans
      (congrArg (fun w : Word => w.extractLsb' 184 64) cut.packedRead)⟩

theorem FreshCut.native_resolution {call request} (cut : FreshCut call request) :
    universeParent cut.zoltarStorage request.childReply = request.parent ∧
    universeOutcome cut.zoltarStorage request.childReply = request.outcome ∧
    universeToken cut.zoltarStorage request.childReply ≠ 0 ∧
    universeQuestion cut.zoltarStorage request.parent = cut.reply.question := by
  rw [← cut.native.selected, ← cut.reply.atParent]
  exact ⟨cut.nativeParent.trans (cut.native.parentMatches.trans cut.reply.atParent.symm),
    cut.nativeOutcome.trans cut.native.outcomeMatches,
    cut.nativeToken.symm ▸ cut.native.installed, cut.questionRead⟩

def runTail (storage : Storage) (s : State) (parent : Universe)
    (q : Word) (proposal : Outcome) : Option (State × Storage) := do
  let root := readRoot storage parent
  let word ← runQuestion storage base q 257 root
  if word = 0 then
    (FirstFixExecution.prepare storage s parent (fun _ => q) proposal).map
      (fun (out, after) => (out.state, after))
  else
    return (s, assignRoot storage (childKey parent (raw proposal)) root)

/-- Observations at the physical guard arms. The zero arm uses the
ordered checked setter. Both arms isolate all retained root fields. -/
structure TailCut (s : State) (branches : Branches) (storage : Storage)
    (parent : Universe) (q : Word) (proposal : Outcome) (after : Storage) (t : State) : Prop where
  onZero : runQuestion storage base q 257 (readRoot storage parent) = some 0 →
    ∃ out : SetterTrace.Result,
      FirstFixExecution.prepare storage s parent (fun _ => q) proposal = some (out, after) ∧
      t = out.state ∧
      SetterTrace.Separate base q s out.state ∧
      AssignmentSeparate out.state base (childKey parent (raw proposal)) ∧
      ∀ u edges, branches u = some edges →
        FirstFixExecution.BranchSeparate base out (childKey parent (raw proposal)) u
  onHit : ∀ word, word ≠ 0 →
    runQuestion storage base q 257 (readRoot storage parent) = some word →
    t = s ∧ after = assignRoot storage (childKey parent (raw proposal)) (readRoot storage parent) ∧
    AssignmentSeparate s base (childKey parent (raw proposal)) ∧
    ∀ u edges, branches u = some edges → rootSlot u ≠ rootSlot (childKey parent (raw proposal))

theorem tail_sound {s t : State} {before after : Storage} {branches : Branches}
    {parent : Universe} {edges : List Edge} {q : Word} {proposal : Outcome}
    (rep : Represented s before branches) (known : branches parent = some edges)
    (observed : TailCut s branches before parent q proposal after t) :
    let child := childKey parent (raw proposal)
    let extended := edges ++ [(q.toNat, proposal)]
    runTail before s parent q proposal = some (t, after) ∧
    Represented t after (install branches child extended) ∧
    ∀ u es, branches u = some es → readRoot after u = readRoot before u := by
  let child := childKey parent (raw proposal)
  let extended := edges ++ [(q.toNat, proposal)]
  have path := rep.paths parent edges known
  have valid := (CoordinatorStorage.firstProposalPublic .refl path).2.1
  have reads := Lineage.decodedCatalogue.1 (q := q.toNat) .refl path
  have getter := Readback.physicalRead rep.map valid reads
  have assemble (map : CoordinatorStorage.StorageRep t after) (counts : CounterRep t after base)
      (next : Path State.empty 0 extended t (readRoot after child).toNat)
      (writes : History s t)
      (hist : History State.empty t) (fits : ∀ id, RowFits (t.tree.nodes id))
      (keep : ∀ u es, branches u = some es → readRoot after u = readRoot before u) :
      Represented t after (install branches child extended) := by
    refine ⟨hist, map, counts, fits, ?_⟩
    intro u es installed
    by_cases same : u = child
    · subst u
      simp [install] at installed
      exact installed ▸ next
    · have old : branches u = some es := by simpa [install, same] using installed
      rw [keep u es old]
      exact appendWrites (rep.paths u es old) writes
  cases first : firstProposal q.toNat edges with
  | none =>
    rw [first] at getter
    have zero : runQuestion before base q 257 (readRoot before parent) = some 0 := getter
    obtain ⟨out, reached, eq, sep, assignment, away⟩ := observed.onZero zero
    subst t
    have execution : FirstFixExecution.run before base q (encode (some proposal)) s
          (readRoot before parent) = some out ∧
        after = assignRoot (SetterTrace.commit base before out) child (BitVec.ofNat 64 out.cursor.root) := by
      have result := reached
      simp only [FirstFixExecution.prepare, zero, (Inv16Coordinator.encodedWrite proposal).2] at result
      cases h : FirstFixExecution.run before base q (encode (some proposal)) s (readRoot before parent) with
      | none => simp [h] at result
      | some o =>
        simp [h] at result
        obtain ⟨rfl, rfl⟩ := result
        exact ⟨rfl, rfl⟩
    have successful := FirstFixExecution.run_refines execution.1
    have stateValid := initializedHistoryValid rep.history
    obtain ⟨write, width, writes⟩ := SetterTrace.certificate stateValid valid rep.fits successful sep
    have post := SetterStorage.postRepresentation stateValid rep.map rep.counters write writes
    have afterEq : after = assignRoot (applyEffects before (effectsOf (SetterTrace.physicalWrites base out)))
        child (BitVec.ofNat 64 out.cursor.root) :=
      execution.2.trans (congrArg (fun storage => assignRoot storage child _) (applyEffectsOf _ _).symm)
    have final := assignmentPreserves (root := BitVec.ofNat 64 out.cursor.root) post.1 post.2 assignment
    have next : Path State.empty 0 extended out.state (readRoot after child).toNat := by
      rw [afterEq, assignedRoot]
      simp only [BitVec.toNat_ofNat, Nat.mod_eq_of_lt width]
      rw [first] at reads
      have encoded : (encode (some proposal)).toNat = storedWord (some proposal) :=
        Nat.mod_eq_of_lt (FirstWrite.encodedInRange proposal)
      exact appendEdge path (.set reads (encoded ▸ write))
    have keep (u es) (old : branches u = some es) : readRoot after u = readRoot before u := by
      rw [afterEq]
      exact retainedBranch (effectsOutside (away u es old).2) (away u es old).1
    have fits (id : Nat) : RowFits (out.state.tree.nodes id) := by
      by_cases fresh : s.tree.lastId < id ∧ id ≤ out.state.tree.lastId
      · exact (writes.freshRows id fresh.1 fresh.2).1
      · rw [(runRows successful).2 id fresh]
        exact rep.fits id
    exact ⟨by simp [runTail, zero, reached], assemble (afterEq ▸ final.1) (afterEq ▸ final.2)
      next (.snoc .refl write) (.snoc rep.history write) fits keep, keep⟩
  | some old =>
    rw [first] at getter reads
    have nonzero : encode (some old) ≠ 0#256 := Inv16Coordinator.encodedFixed old
    obtain ⟨rfl, rfl, away, separate⟩ := observed.onHit _ nonzero getter
    obtain ⟨map, counts⟩ := assignmentPreserves rep.map rep.counters away
    have hit := Lineage.Prepare.inherit (outcome := proposal) reads
      (show storedWord (some old) ≠ 0 from Nat.succ_ne_zero _)
    have next := appendEdge path hit
    have keep (u es) (old : branches u = some es) :
        readRoot (assignRoot before child (readRoot before parent)) u = readRoot before u :=
      CoordinatorStorage.branchFrame (separate u es old)
    refine ⟨by simp [runTail, getter, nonzero], assemble map counts ?_ .refl rep.history rep.fits keep, keep⟩
    rw [assignedRoot]
    exact next

def runReuse (storage : Storage) (parent : Universe) (outcome : Word) :
    Option (Universe × Storage) :=
  let child := childKey parent outcome
  if prepared storage child then some (child, storage) else none

theorem reuse_returns {request : Invocation} {storage : Storage}
    (hit : prepared storage request.childReply = true) :
    runReuse storage request.parent request.outcome = some (request.childReply, storage) := by
  simp [runReuse, ← request.canonical, hit]

structure Deployment where
  origin : Universe
  coordinator : Nat
  pool : Nat
  zoltar : Nat

def Deployment.matches (d : Deployment) (call : CallSite) : Prop :=
  call.coordinator = d.coordinator ∧ call.pool = d.pool ∧ call.zoltar = d.zoltar

/-- A projected history of the same deployed coordinator. Only a fresh
prepare adds an edge. On a prepared shortcut the internal call returns at
the entry observation, before child setup, the parent-root read or the map
lookup. Surrounding committed writes must frame the observed projection. -/
inductive Committed (d : Deployment) : State → Storage → Branches → Prop where
  | initialized {storage} :
      Frame State.empty (initialBranches d.origin) zeroStore storage →
      Committed d State.empty storage (initialBranches d.origin)
  | other {s before after branches} :
      Committed d s before branches → Frame s branches before after →
      Committed d s after branches
  | reuse {s before entry after branches} (call : CallSite) (request : Invocation) :
      d.matches call →
      Committed d s before branches →
      Frame s branches before entry →
      prepared entry request.childReply = true →
      (∃ edges, branches request.childReply = some edges) →
      Frame s branches entry after →
      Committed d s after branches
  | fresh {s t before entry tail after branches edges}
      (call : CallSite) (request : Invocation) (cut : FreshCut call request) :
      d.matches call →
      Committed d s before branches →
      Frame s branches before entry →
      prepared entry request.childReply = false →
      branches request.childReply = none →
      branches request.parent = some edges →
      Frame s branches entry cut.storage →
      TailCut s branches cut.storage request.parent cut.reply.question cut.proposal tail t →
      Frame t (install branches request.childReply
        (edges ++ [(cut.reply.question.toNat, cut.proposal)])) tail after →
      Committed d t after (install branches request.childReply
        (edges ++ [(cut.reply.question.toNat, cut.proposal)]))

theorem fresh_execution {s t before after branches edges call request}
    (cut : FreshCut call request)
    (rep : Represented s before branches) (known : branches request.parent = some edges)
    (setup : Frame s branches before cut.storage)
    (observed : TailCut s branches cut.storage request.parent cut.reply.question cut.proposal after t) :
    cut.native.key = request.childReply ∧
    cut.reply.queried = request.parent ∧
    readRoot cut.storage request.parent = cut.parentWord.extractLsb' 184 64 ∧
    runTail cut.storage s request.parent cut.reply.question cut.proposal = some (t, after) ∧
    Represented t after (install branches request.childReply
      (edges ++ [(cut.reply.question.toNat, cut.proposal)])) := by
  have child : request.childReply = childKey request.parent (raw cut.proposal) :=
    request.canonical.trans (by rw [cut.exactOutcome])
  have checked := tail_sound (setup.transport rep) known observed
  rw [← child] at checked
  exact ⟨cut.native.selected, cut.operands.2.1, cut.operands.2.2, checked.1, checked.2.1⟩

theorem committed_sound {d s storage branches} (history : Committed d s storage branches) :
    Represented s storage branches := by
  induction history with
  | initialized frame => exact frame.transport (initialized d.origin)
  | other _ frame ih => exact frame.transport ih
  | reuse _ _ _ _ entry _ _ after ih => exact after.transport (entry.transport ih)
  | fresh _ _ cut _ _ entry _ _ known setup observed after ih =>
    exact after.transport (fresh_execution cut (entry.transport ih) known setup observed).2.2.2.2

theorem first_read {d s storage branches u edges} (history : Committed d s storage branches)
    (known : branches u = some edges) (query : Word) :
    runQuestion storage base query 257 (readRoot storage u) =
      some (encode (firstProposal query.toNat edges)) ∧
    publicRead storage u query = some (Composition.publicValue (firstProposal query.toNat edges)) := by
  have rep := committed_sound history
  have path := rep.paths u edges known
  have facts := CoordinatorStorage.firstProposalPublic .refl path
  exact ⟨Readback.physicalRead rep.map facts.2.1 (Lineage.decodedCatalogue.1 .refl path),
    facts.2.2.2 storage u query rep.map rfl⟩

theorem retained_read {d s t before after branches child parentEdges u edges edge}
    (prior : Committed d s before branches)
    (later : Committed d t after (install branches child (parentEdges ++ [edge])))
    (retained : u ≠ child) (known : branches u = some edges) (query : Word) :
    publicRead after u query = publicRead before u query := by
  have still : install branches child (parentEdges ++ [edge]) u = some edges := by
    simpa [install, retained] using known
  rw [(first_read later still query).2, (first_read prior known query).2]

theorem firstProposal_append (q : Nat) (edges tail : List Edge) :
    firstProposal q (edges ++ tail) = (firstProposal q edges).or (firstProposal q tail) := by
  induction edges with
  | nil => rfl
  | cons edge edges ih =>
    by_cases same : q = edge.1 <;> simp [firstProposal, same, ih]

theorem preserves_first {d s storage branches u edges tail} (history : Committed d s storage branches)
    (known : branches u = some (edges ++ tail)) {query : Word} {old : Outcome}
    (fixed : firstProposal query.toNat edges = some old) :
    runQuestion storage base query 257 (readRoot storage u) = some (encode (some old)) ∧
    publicRead storage u query = some (Composition.publicValue (some old)) := by
  simpa [firstProposal_append, fixed] using first_read history known query

/-- Two retained children in the same store can fix different outcomes at
their first proposal. This includes Invalid against any nonzero outcome. -/
theorem siblings {d s storage branches left right ancestors q invalidOther}
    (history : Committed d s storage branches)
    (absent : firstProposal q.toNat ancestors = none)
    (leftKnown : branches left = some (ancestors ++ [(q.toNat, Lineage.invalid)]))
    (rightKnown : branches right = some (ancestors ++ [(q.toNat, invalidOther)]))
    (distinct : invalidOther.val ≠ 0) :
    publicRead storage left q = some (true, 0) ∧
    publicRead storage right q ≠ publicRead storage left q := by
  have l := (first_read history leftKnown q).2
  have r := (first_read history rightKnown q).2
  rw [firstProposal_append, absent] at l r
  simp [firstProposal, Option.or] at l r
  refine ⟨l, ?_⟩
  rw [r, l]
  intro eq
  have same := congrArg (fun x => x.2.val) (Option.some.inj eq)
  change (raw invalidOther).toNat = (raw Lineage.invalid).toNat at same
  have width : invalidOther.val < 2 ^ 256 := by have := invalidOther.property; omega
  exact distinct (by simpa [raw, Nat.mod_eq_of_lt width, Lineage.invalid] using same)

theorem invalid_and_absent {d s storage branches u edges} (history : Committed d s storage branches)
    (known : branches u = some edges) (q : Word) :
    (firstProposal q.toNat edges = some Lineage.invalid →
      runQuestion storage base q 257 (readRoot storage u) = some 1 ∧
      publicRead storage u q = some (true, 0)) ∧
    (firstProposal q.toNat edges = none →
      runQuestion storage base q 257 (readRoot storage u) = some 0 ∧
      publicRead storage u q = some (false, 0)) := by
  constructor <;> intro value <;> simpa only [value] using! first_read history known q

#print axioms FreshCut.native_resolution
#print axioms frame_of_words
#print axioms fresh_execution
#print axioms reuse_returns
#print axioms tail_sound
#print axioms committed_sound
#print axioms first_read
#print axioms retained_read
#print axioms preserves_first
#print axioms siblings
#print axioms invalid_and_absent

end Inv16FreshRoot.PrepareHistory
