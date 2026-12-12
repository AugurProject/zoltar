import Inv16PrepareHistory
import Inv16SetupLayout

set_option warningAsError true

namespace Inv16FreshRoot.SetupWrites

open Getter QuestionMap SetterStorage PrepareHistory
open AlreadyFixed (Universe)
open CoordinatorStorage (assignRoot assignedRoot childKey readRoot rootSlot)

private abbrev tree := CoordinatorStorage.Layout.fixedTree

def clockSlot (u : Universe) : Word :=
  mappingSlot (u.zeroExtend 256) Layout.clocks + Layout.clockTimeSlot

def branchBase (u : Universe) : Word := mappingSlot (u.zeroExtend 256) Layout.branches

def parentSlot (u : Universe) : Word := branchBase u + Layout.branchParentSlot
def outcomeSlot (u : Universe) : Word := branchBase u + Layout.branchOutcomeSlot

theorem sameLayout (u : Universe) :
    branchBase u + Layout.branchPreparedSlot = rootSlot u ∧
    branchBase u + Layout.branchRootSlot = rootSlot u ∧
    Layout.branchRootByte = CoordinatorStorage.Layout.fixedRootByte := ⟨rfl, rfl, rfl⟩

def replaceField (old : BitVec 256) (byte : Nat) (value : BitVec width) : BitVec 256 :=
  let mask := (BitVec.allOnes width).zeroExtend 256 <<< (8 * byte)
  (old &&& ~~~mask) ||| (value.zeroExtend 256 <<< (8 * byte))

def clockWord (old : Word) (time wall : BitVec 48) : Word :=
  replaceField (replaceField (replaceField (replaceField old Layout.clockTimeByte time)
    Layout.clockWallByte wall) Layout.clockRegisteredByte 1#8) Layout.clockReadyByte 0#8

def parentWord (old : Word) (parent : Universe) : Word :=
  replaceField old Layout.branchParentByte parent

def preparedWord (old : Word) : Word :=
  replaceField old Layout.branchPreparedByte 1#8

private theorem replaceFieldBit (old : Word) (byte : Nat) (value : BitVec width)
    (i : Nat) (inWord : i < 256) :
    (replaceField old byte value).getLsbD i =
      if 8 * byte ≤ i ∧ i - 8 * byte < width then value.getLsbD (i - 8 * byte)
      else old.getLsbD i := by
  have reduced : i - 8 * byte < 256 := by omega
  simp only [replaceField, BitVec.getLsbD_or, BitVec.getLsbD_and, BitVec.getLsbD_not,
    BitVec.getLsbD_shiftLeft, BitVec.zeroExtend_eq_setWidth, BitVec.getLsbD_setWidth,
    BitVec.getLsbD_allOnes, inWord, reduced, decide_true, Bool.true_and]
  by_cases below : i < 8 * byte
  · have outside : ¬ (8 * byte ≤ i ∧ i - 8 * byte < width) := by omega
    simp [below, outside]
  · by_cases inside : i - 8 * byte < width
    · have atField : 8 * byte ≤ i ∧ i - 8 * byte < width := ⟨by omega, inside⟩
      simp [below, inside, atField]
    · simp [below, inside, BitVec.getLsbD_of_ge value _ (by omega : width ≤ i - 8 * byte)]

private theorem replaceExtract (old : Word) (byte : Nat) (value : BitVec width)
    (fits : 8 * byte + width ≤ 256) :
    (replaceField old byte value).extractLsb' (8 * byte) width = value := by
  apply BitVec.eq_of_getLsbD_eq
  intro i hi
  have atField : 8 * byte ≤ 8 * byte + i ∧ 8 * byte + i - 8 * byte < width := by omega
  simp [hi, replaceFieldBit _ _ _ _ (by omega : 8 * byte + i < 256), atField]

private theorem replaceOutside (old : Word) (byte : Nat) (value : BitVec width)
    (start size : Nat) (fits : start + size ≤ 256)
    (away : start + size ≤ 8 * byte ∨ 8 * byte + width ≤ start) :
    (replaceField old byte value).extractLsb' start size = old.extractLsb' start size := by
  apply BitVec.eq_of_getLsbD_eq
  intro i hi
  have outside : ¬ (8 * byte ≤ start + i ∧ start + i - 8 * byte < width) := by omega
  simp [hi, replaceFieldBit _ _ _ _ (by omega : start + i < 256), outside]

theorem clockFields (old : Word) (time wall : BitVec 48) :
    (clockWord old time wall).extractLsb' 0 48 = time ∧
    (clockWord old time wall).extractLsb' 48 48 = wall ∧
    (clockWord old time wall).extractLsb' 96 8 = 1 ∧
    (clockWord old time wall).extractLsb' 104 8 = 0 ∧
    (clockWord old time wall).extractLsb' 112 144 = old.extractLsb' 112 144 := by
  unfold clockWord
  refine ⟨?_, ?_, ?_, replaceExtract _ _ _ (by decide), ?_⟩
  · rw [replaceOutside _ _ _ 0 48 (by decide) (by decide),
        replaceOutside _ _ _ 0 48 (by decide) (by decide),
        replaceOutside _ _ _ 0 48 (by decide) (by decide)]
    exact replaceExtract _ _ _ (by decide)
  · rw [replaceOutside _ _ _ 48 48 (by decide) (by decide),
        replaceOutside _ _ _ 48 48 (by decide) (by decide)]
    exact replaceExtract _ _ _ (by decide)
  · rw [replaceOutside _ _ _ 96 8 (by decide) (by decide)]
    exact replaceExtract _ _ _ (by decide)
  · repeat rw [replaceOutside _ _ _ 112 144 (by decide) (by decide)]

theorem parentFields (old : Word) (parent : Universe) :
    (parentWord old parent).extractLsb' 0 248 = parent ∧
    (parentWord old parent).extractLsb' 248 8 = old.extractLsb' 248 8 :=
  ⟨replaceExtract _ _ _ (by decide), replaceOutside _ _ _ _ _ (by decide) (by decide)⟩

theorem preparedFields (old : Word) :
    (preparedWord old).extractLsb' 0 8 = 1 ∧
    (preparedWord old).extractLsb' 8 248 = old.extractLsb' 8 248 ∧
    (preparedWord old).extractLsb' 184 64 = old.extractLsb' 184 64 :=
  ⟨replaceExtract _ _ _ (by decide), replaceOutside _ _ _ _ _ (by decide) (by decide),
    replaceOutside _ _ _ _ _ (by decide) (by decide)⟩

abbrev World := Nat → Storage
abbrev AccountWrite := Nat × (Word × Word)

def poolEffects (world : World) (writes : List AccountWrite) : World :=
  writes.foldl (fun w (account, effect) a =>
    if a = account then writeWord (w a) effect else w a) world

theorem poolFrame {world : World} {writes : List AccountWrite} {account : Nat}
    (separate : ∀ w ∈ writes, account ≠ w.1) :
    poolEffects world writes account = world account := by
  induction writes generalizing world with
  | nil => rfl
  | cons w rest ih =>
    unfold poolEffects
    rw [List.foldl_cons]
    change poolEffects _ rest account = _
    rw [ih (fun a ha => separate a (List.mem_cons_of_mem _ ha))]
    exact ite_eq_right (separate w (by simp))

def writeClock (s : Storage) (child : Universe) (time wall : BitVec 48) : Storage :=
  writeWord s (clockSlot child, clockWord (s (clockSlot child)) time wall)

def writeParent (s : Storage) (child parent : Universe) : Storage :=
  writeWord s (parentSlot child, parentWord (s (parentSlot child)) parent)

def writeOutcome (s : Storage) (child : Universe) (outcome : Word) : Storage :=
  writeWord s (outcomeSlot child, outcome)

def writePrepared (s : Storage) (child : Universe) : Storage :=
  writeWord s (rootSlot child, preparedWord (s (rootSlot child)))

def metadata (s : Storage) (request : Invocation) : Storage :=
  writePrepared (writeOutcome (writeParent s request.childReply request.parent)
    request.childReply request.outcome) request.childReply

def setup (s : Storage) (request : Invocation) (time wall : BitVec 48) : Storage :=
  metadata (writeClock s request.childReply time wall) request

def withCoordinator (world : World) (call : CallSite) (s : Storage) : World :=
  fun a => if a = call.coordinator then s else world a

def afterPool (world : World) (call : CallSite) (request : Invocation)
    (time wall : BitVec 48) (writes : List AccountWrite) : World :=
  poolEffects (withCoordinator world call
    (writeClock (world call.coordinator) request.childReply time wall)) writes

theorem setupProjection {world : World} {call : CallSite} {request : Invocation}
    {time wall : BitVec 48} {writes : List AccountWrite}
    (away : ∀ w ∈ writes, call.coordinator ≠ w.1) :
    metadata (afterPool world call request time wall writes call.coordinator) request =
      setup (world call.coordinator) request time wall := by
  rw [afterPool, poolFrame away]
  simp [withCoordinator, setup]

def overwrites (child : Universe) : List Word := [clockSlot child, parentSlot child, outcomeSlot child]
def setupSlots (child : Universe) : List Word := rootSlot child :: overwrites child

theorem setupWord {s : Storage} {request : Invocation} {time wall : BitVec 48} {slot : Word}
    (away : slot ∉ setupSlots request.childReply) : setup s request time wall slot = s slot := by
  simp [setupSlots, overwrites] at away
  simp [setup, metadata, writeClock, writeParent, writeOutcome, writePrepared, writeWord,
    away.1, away.2.1, away.2.2.1, away.2.2.2]

theorem setupRoot {s : Storage} {request : Invocation} {time wall : BitVec 48} {u : Universe}
    (away : rootSlot u ∉ overwrites request.childReply) :
    readRoot (setup s request time wall) u = readRoot s u := by
  simp [overwrites] at away
  simp only [CoordinatorStorage.packedExtraction, setup, metadata, writePrepared, writeWord]
  by_cases same : rootSlot u = rootSlot request.childReply
  · rw [ite_eq_left same, (preparedFields _).2.2, ← same]
    simp only [writeOutcome, writeParent, writeClock, writeWord,
      ite_eq_right away.1, ite_eq_right away.2.1, ite_eq_right away.2.2]
  · simp only [ite_eq_right same, writeOutcome, writeParent, writeClock, writeWord,
      ite_eq_right away.1, ite_eq_right away.2.1, ite_eq_right away.2.2]

/-- The prepared byte is the only change to the entry child root word
when the three other setup stores are at distinct addresses from it. -/
theorem setupPacked {entry : Storage} {request : Invocation} {time wall : BitVec 48}
    (away : rootSlot request.childReply ∉ overwrites request.childReply) :
    setup entry request time wall (rootSlot request.childReply) =
      preparedWord (entry (rootSlot request.childReply)) := by
  simp [overwrites] at away
  simp [setup, metadata, writeClock, writeParent, writeOutcome, writePrepared, writeWord,
    away.1, away.2.1, away.2.2]

structure Separate (state : State) (branches : Branches) (child : Universe) : Prop where
  node : nodeCounter tree ∉ setupSlots child
  index : indexCounter tree ∉ setupSlots child
  indices : ∀ q, indexSlot tree q ∉ setupSlots child
  rows : ∀ id, 0 < id → id ≤ state.tree.lastId →
    ∀ slot ∈ rowSlots tree id, slot ∉ setupSlots child
  roots : ∀ u es, branches u = some es → rootSlot u ∉ overwrites child

theorem setupFrame {s : State} {branches : Branches} {entry : Storage} {request : Invocation}
    {time wall : BitVec 48} (separate : Separate s branches request.childReply) :
    Frame s branches entry (setup entry request time wall) :=
  frame_of_words (setupWord separate.node) (setupWord separate.index)
    (fun q => setupWord (separate.indices q))
    (fun id positive live slot member => setupWord (separate.rows id positive live slot member))
    (fun u es known => setupRoot (separate.roots u es known))

theorem marked (entry : Storage) (request : Invocation) (time wall : BitVec 48) :
    prepared (setup entry request time wall) request.childReply = true := by
  simp only [prepared, setup, metadata, writePrepared, writeWord]
  change ((preparedWord _).extractLsb' 0 8 != 0) = true
  rw [(preparedFields _).1]
  decide

/-- Independently sampled read operands and the successful pool CALL boundary.
The trace enumerates committed storage writes of the complete subcall. -/
structure Reads (world : World) (call : CallSite) (request : Invocation) where
  origin : Universe
  forkTime : Word
  deadline : Word
  poolWrites : List AccountWrite
  poolSeparate : call.coordinator ≠ call.pool
  zoltarSeparate : call.coordinator ≠ call.zoltar
  noCoordinatorWrite : ∀ w ∈ poolWrites, call.coordinator ≠ w.1
  native : NativeChild call request
  reply : ForkReply call request
  proposal : Lineage.Outcome
  exactOutcome : Inv16Coordinator.raw proposal = request.outcome
  parentWord : Word
  parentAtEntry : world call.coordinator (rootSlot request.parent) = parentWord
  rootReadPosition : Nat
  replyPosition : Nat
  afterSetup : native.setupReturn < rootReadPosition
  afterRoot : rootReadPosition < replyPosition

/-- Successful evaluation of the read-only clock helper and uint48 guard. -/
def clockInput (entry : Storage) (parent origin : Universe) (forkTime deadline : Word) :
    Option (BitVec 48 × BitVec 48) :=
  let word := entry (clockSlot parent)
  let time := field 48 word Layout.clockTimeByte
  let wall := field 48 word Layout.clockWallByte
  let active := field 8 word Layout.clockReadyByte != 0 || parent == origin
  let elapsed := if active && wall.toNat < forkTime.toNat then forkTime.toNat - wall.toNat else 0
  let total := time.toNat + elapsed
  if deadline.toNat < 2 ^ 48 && field 8 word Layout.clockRegisteredByte != 0 && total < 2 ^ 48
    then some (BitVec.ofNat 48 total, deadline.truncate 48)
    else none

def zoltarAfter {world call request} (reads : Reads world call request)
    (time wall : BitVec 48) : Storage :=
  afterPool world call request time wall reads.poolWrites call.zoltar

structure NativeReads {world call request} (reads : Reads world call request)
    (time wall : BitVec 48) : Prop where
  parent : universeParent (zoltarAfter reads time wall) reads.native.key = reads.native.parent
  outcome : universeOutcome (zoltarAfter reads time wall) reads.native.key = reads.native.outcome
  token : universeToken (zoltarAfter reads time wall) reads.native.key = reads.native.token
  forkTime : universeForkTime (zoltarAfter reads time wall) reads.reply.queried = reads.reply.forkTime
  question : universeQuestion (zoltarAfter reads time wall) reads.reply.queried = reads.reply.question

def freshCut {world call request} (reads : Reads world call request) {time wall : BitVec 48}
    (native : NativeReads reads time wall)
    (parentAway : rootSlot request.parent ∉ setupSlots request.childReply) :
    FreshCut call request where
  native := reads.native
  reply := reads.reply
  proposal := reads.proposal
  exactOutcome := reads.exactOutcome
  storage := setup (world call.coordinator) request time wall
  markedPrepared := marked _ _ _ _
  parentWord := reads.parentWord
  packedRead := (setupWord parentAway).trans reads.parentAtEntry
  zoltarStorage := zoltarAfter reads time wall
  nativeParent := native.parent
  nativeOutcome := native.outcome
  nativeToken := native.token
  forkTimeRead := native.forkTime
  questionRead := native.question
  rootReadPosition := reads.rootReadPosition
  replyPosition := reads.replyPosition
  afterSetup := reads.afterSetup
  afterRoot := reads.afterRoot

def enter (world : World) (call : CallSite) (request : Invocation) :
    Universe × Option World :=
  if prepared (world call.coordinator) request.childReply then (request.childReply, some world)
  else (request.childReply, none)

theorem preparedReturn {world call request}
    (hit : prepared (world call.coordinator) request.childReply = true) :
    enter world call request = (request.childReply, some world) ∧
    runReuse (world call.coordinator) request.parent request.outcome =
      some (request.childReply, world call.coordinator) :=
  ⟨by simp [enter, hit], reuse_returns hit⟩

theorem freshParentRoot {world call request} (reads : Reads world call request)
    {time wall : BitVec 48} (native : NativeReads reads time wall)
    (parentAway : rootSlot request.parent ∉ setupSlots request.childReply) :
    let cut := freshCut reads native parentAway
    readRoot cut.storage request.parent = readRoot (world call.coordinator) request.parent ∧
    readRoot cut.storage request.parent = reads.parentWord.extractLsb' 184 64 := by
  have away : rootSlot request.parent ∉ overwrites request.childReply :=
    fun h => parentAway (List.mem_cons_of_mem _ h)
  exact ⟨setupRoot away, (freshCut reads native parentAway).operands.2.2⟩

theorem observedSetup {world call request} (reads : Reads world call request)
    {time wall : BitVec 48} (native : NativeReads reads time wall)
    (parentAway : rootSlot request.parent ∉ setupSlots request.childReply) :
    (freshCut reads native parentAway).storage =
      metadata (afterPool world call request time wall reads.poolWrites call.coordinator) request :=
  (setupProjection reads.noCoordinatorWrite).symm

theorem foldFrame {writes : List (Word × Word)} {storage : Storage} {slot : Word}
    (away : ∀ w ∈ writes, slot ≠ w.1) :
    writes.foldl writeWord storage slot = storage slot := by
  induction writes generalizing storage with
  | nil => rfl
  | cons w rest ih =>
    rw [List.foldl_cons, ih (fun a ha => away a (List.mem_cons_of_mem _ ha))]
    exact ite_eq_right (away w (by simp))

/-- The selected publication only changes the root slice. The other three
setup words are separate from that assignment and the setter footprint. -/
def Published (before after : Storage) (child : Universe) (root : Root) : Prop :=
  readRoot after child = root ∧
  (after (rootSlot child)).extractLsb' 0 184 = (before (rootSlot child)).extractLsb' 0 184 ∧
  (after (rootSlot child)).extractLsb' 248 8 = (before (rootSlot child)).extractLsb' 248 8 ∧
  ∀ slot ∈ overwrites child, after slot = before slot

theorem publish {before : Storage} {child : Universe} {root : Root}
    (apart : rootSlot child ∉ overwrites child) :
    Published before (assignRoot before child root) child root := by
  obtain ⟨low, high⟩ := CoordinatorStorage.replaceNeighbors (before (rootSlot child)) root
  exact ⟨assignedRoot .., by simpa [assignRoot] using low, by simpa [assignRoot] using high,
    fun slot member => CoordinatorStorage.wordFrame (fun eq => apart (eq ▸ member))⟩

def TailPublication (before after : Storage) (s : State) (parent child : Universe)
    (q : Word) (proposal : Lineage.Outcome) : Prop :=
  (∃ word, word ≠ 0 ∧ runQuestion before tree q 257 (readRoot before parent) = some word ∧
    Published before after child (readRoot before parent)) ∨
  (∃ out, FirstFixExecution.prepare before s parent (fun _ => q) proposal = some (out, after) ∧
    Published before after child (BitVec.ofNat 64 out.cursor.root))

theorem publication {s t : State} {before after : Storage} {branches : Branches}
    {parent : Universe} {q : Word} {proposal : Lineage.Outcome}
    (observed : TailCut s branches before parent q proposal after t)
    (reached : runTail before s parent q proposal = some (t, after))
    (apart : rootSlot (childKey parent (Inv16Coordinator.raw proposal)) ∉
      overwrites (childKey parent (Inv16Coordinator.raw proposal)))
    (setterAway : ∀ out, FirstFixExecution.prepare before s parent (fun _ => q) proposal =
        some (out, after) → ∀ w ∈ SetterTrace.physicalWrites tree out,
          w.1 ∉ setupSlots (childKey parent (Inv16Coordinator.raw proposal))) :
    TailPublication before after s parent (childKey parent (Inv16Coordinator.raw proposal))
      q proposal := by
  unfold TailPublication
  let child := childKey parent (Inv16Coordinator.raw proposal)
  cases guard : runQuestion before tree q 257 (readRoot before parent) with
  | none => simp [runTail, guard] at reached
  | some word =>
    by_cases zero : word = 0
    · subst word
      obtain ⟨out, ran, _, _, _, _⟩ := observed.onZero guard
      have avoid (slot : Word) (member : slot ∈ setupSlots child) :
          SetterTrace.commit tree before out slot = before slot :=
        foldFrame (fun w atWrite eq => setterAway out ran w atWrite (eq ▸ member))
      have installed :
          after = assignRoot (SetterTrace.commit tree before out) child
            (BitVec.ofNat 64 out.cursor.root) := by
        simp only [FirstFixExecution.prepare, guard] at ran
        cases executed : FirstFixExecution.run before tree q
            (Inv16Coordinator.raw proposal + 1#256) s (readRoot before parent) with
        | none => simp [executed] at ran
        | some result =>
          simp [executed] at ran
          obtain ⟨rfl, eq⟩ := ran
          exact eq.symm
      have keep := publish (before := SetterTrace.commit tree before out)
        (root := BitVec.ofNat 64 out.cursor.root) apart
      rw [← installed] at keep
      have packed := avoid (rootSlot child) (by simp [setupSlots])
      have neighbors := FirstFixExecution.childPacked ran
      exact .inr ⟨out, ran, keep.1, neighbors.1.trans (congrArg (fun w => w.extractLsb' 0 184) packed),
        neighbors.2.trans (congrArg (fun w => w.extractLsb' 248 8) packed),
        fun slot member => (keep.2.2.2 slot member).trans
          (avoid slot (List.mem_cons_of_mem _ member))⟩
    · obtain ⟨_, installed, _, _⟩ := observed.onHit word zero guard
      exact .inl ⟨word, zero, rfl, installed.symm ▸ publish apart⟩

/-- Execute the fresh setup projection after the packed guard, using
the successful pool return's ordered account writes. -/
def runSetup (world : World) (call : CallSite) (request : Invocation) (origin : Universe)
    (forkTime deadline : Word) (writes : List AccountWrite) : Option Storage := do
  if prepared (world call.coordinator) request.childReply then none else
    let (time, wall) ← clockInput (world call.coordinator) request.parent origin forkTime deadline
    return metadata (afterPool world call request time wall writes call.coordinator) request

/-- A fresh committed step from the projected setup writes and the
existing checked tail. No entry-to-cut frame is supplied by the caller. -/
theorem committedFresh {d s t prior tail after branches edges world call request}
    (reads : Reads world call request) {time wall : BitVec 48}
    (native : NativeReads reads time wall)
    (parentAway : rootSlot request.parent ∉ setupSlots request.childReply)
    (clock : clockInput (world call.coordinator) request.parent reads.origin reads.forkTime
      reads.deadline = some (time, wall))
    (deployed : d.matches call)
    (history : Committed d s prior branches)
    (entry : Frame s branches prior (world call.coordinator))
    (unprepared : prepared (world call.coordinator) request.childReply = false)
    (absent : branches request.childReply = none)
    (known : branches request.parent = some edges)
    (separate : Separate s branches request.childReply)
    (observed : TailCut s branches (freshCut reads native parentAway).storage request.parent
      reads.reply.question reads.proposal tail t)
    (publicationApart : rootSlot request.childReply ∉ overwrites request.childReply)
    (setterAway : ∀ out, FirstFixExecution.prepare (freshCut reads native parentAway).storage
        s request.parent (fun _ => reads.reply.question) reads.proposal = some (out, tail) →
        ∀ w ∈ SetterTrace.physicalWrites tree out, w.1 ∉ setupSlots request.childReply)
    (continuation : Frame t (install branches request.childReply
      (edges ++ [(reads.reply.question.toNat, reads.proposal)])) tail after) :
    let cut := freshCut reads native parentAway
    let extended := install branches request.childReply
      (edges ++ [(reads.reply.question.toNat, reads.proposal)])
    runSetup world call request reads.origin reads.forkTime reads.deadline reads.poolWrites =
      some cut.storage ∧
    runTail cut.storage s request.parent reads.reply.question reads.proposal = some (t, tail) ∧
    TailPublication cut.storage tail s request.parent request.childReply
      reads.reply.question reads.proposal ∧
    Committed d t after extended ∧ Represented t after extended := by
  let cut := freshCut reads native parentAway
  have frame := setupFrame (entry := world call.coordinator) (time := time) (wall := wall)
    (request := request) separate
  have checked := fresh_execution cut (entry.transport (committed_sound history)) known frame observed
  have next := Committed.fresh call request cut deployed history entry unprepared absent known
    frame observed continuation
  have ran : runSetup world call request reads.origin reads.forkTime reads.deadline reads.poolWrites =
      some cut.storage := by
    simp [runSetup, clock, unprepared]
    exact (observedSetup reads native parentAway).symm
  have child : request.childReply = childKey request.parent (Inv16Coordinator.raw reads.proposal) :=
    request.canonical.trans (by rw [reads.exactOutcome])
  have published := publication observed checked.2.2.2.1
    (child ▸ publicationApart) (child ▸ setterAway)
  rw [← child] at published
  exact ⟨ran, checked.2.2.2.1, published, next, committed_sound next⟩

#print axioms clockFields
#print axioms parentFields
#print axioms preparedFields
#print axioms poolFrame
#print axioms setupPacked
#print axioms setupFrame
#print axioms freshCut
#print axioms freshParentRoot
#print axioms preparedReturn
#print axioms publication
#print axioms committedFresh

end Inv16FreshRoot.SetupWrites
