import Installation
import Inv16SetupWrites

set_option warningAsError true
set_option maxRecDepth 8192

namespace Inv16FreshRoot.NativePrepare

open Inv11.ChildSlots (Request nativeKey)
open Inv11.JournalKeys (Installation installation_provenance)
open AlreadyFixed (Universe)
open Getter PrepareHistory SetupWrites
open CoordinatorStorage (childKey)
open SolidCore.Solidity.Source (wordToBytesBE keccakWord)

abbrev Token := BitVec 160
abbrev TokenRead := Inv11.JournalKeys.NativePrepare

def operands (request : Invocation) : Request :=
  ⟨request.parent.toNat, request.outcome.toNat⟩

private theorem abiBytes (n v : Nat) :
    wordToBytesBE n v = (List.range n).map (fun i => (v >>> (8 * (n - 1 - i))) % 256) := by
  induction n generalizing v with
  | zero => rfl
  | succ n ih =>
    rw [wordToBytesBE, ih, List.range_succ, List.map_append]
    congr 1
    · apply List.map_congr_left
      intro i hi
      have bound := List.mem_range.mp hi
      congr 1
      rw [Nat.shiftRight_eq_div_pow, Nat.shiftRight_eq_div_pow, Nat.div_div_eq_div_mul]
      have shift : 8 * (n + 1 - 1 - i) = 8 + 8 * (n - 1 - i) := by omega
      rw [shift, Nat.pow_add]
    · simp [SolidCore.Solidity.Source.normByte, SolidCore.Solidity.Shared.Account.byte]

private theorem decodeBytes (bytes : List Nat) (acc : Nat) :
    bytes.foldl (fun a byte => a * 256 + byte % 256) acc =
      acc * (2 ^ (8 * bytes.length)) + SolidCore.Solidity.Source.Keccak.wordFromBytesBE bytes := by
  induction bytes generalizing acc with
  | nil => simp [EvmYul.SpongeHash.Keccak256.wordFromBytesBE]
  | cons byte bytes ih =>
    rw [List.foldl_cons, ih]
    simp only [List.length_cons, EvmYul.SpongeHash.Keccak256.wordFromBytesBE]
    rw [show 8 * (bytes.length + 1) = 8 + 8 * bytes.length by omega, Nat.pow_add]
    ring

private theorem hashWord (bytes : List Nat) :
    keccakWord bytes = SolidCore.Solidity.Source.Keccak.wordFromBytesBE
      (SolidCore.Solidity.Source.Keccak.keccak256Bytes bytes) % 2^256 := by
  unfold keccakWord SolidCore.Solidity.Source.bytesToWordBE SolidCore.Solidity.Shared.norm
  simp only [SolidCore.Solidity.Source.normByte, SolidCore.Solidity.Shared.Account.byte]
  change (_ % 2^256) = _
  rw [decodeBytes, Nat.zero_mul, Nat.zero_add]

private theorem sameHash (a b : Word) (bytes : List Nat)
    (encoding : bytes = wordBytes a ++ wordBytes b) :
    keccakWord bytes % 2^248 = ((mappingSlot a b).truncate 248).toNat := by
  subst bytes
  rw [hashWord]
  unfold mappingSlot
  rw [BitVec.truncate, BitVec.toNat_setWidth, BitVec.toNat_ofNat]

theorem canonicalKey (request : Invocation) :
    nativeKey (operands request) = request.childReply.toNat := by
  rw [request.canonical]
  apply sameHash
  simp only [operands, abiBytes, wordBytes, BitVec.zeroExtend_eq_setWidth,
    BitVec.toNat_setWidth_of_le (by decide : 248 ≤ 256)]

/-- Full request equality is scoped to the configured Zoltar's actual receipt
requests and the authenticated prepare operands. Repeated requests are allowed. -/
def keyCheck (zoltar : Nat) (receipts : List Installation) (prepares : List Request) : Bool :=
  let requests := (receipts.filter (fun r => r.zoltar == zoltar)).map Installation.request ++ prepares
  let rows := requests.map (fun r => (nativeKey r, r))
  rows.all fun a => rows.all fun b => a.1 != b.1 || decide (a.2 = b.2)

theorem exactRequest {zoltar receipts prepares r req}
    (checked : keyCheck zoltar receipts prepares = true)
    (installed : r ∈ receipts) (account : r.zoltar = zoltar)
    (prepared : req ∈ prepares) (same : nativeKey r.request = nativeKey req) :
    r.request = req := by
  let requests := (receipts.filter (fun r => r.zoltar == zoltar)).map Installation.request ++ prepares
  have a : (nativeKey r.request, r.request) ∈ requests.map (fun x => (nativeKey x, x)) :=
    List.mem_map.mpr ⟨r.request, List.mem_append_left prepares
      (List.mem_map.mpr ⟨r, List.mem_filter.mpr ⟨installed, by simp [account]⟩, rfl⟩), rfl⟩
  have b : (nativeKey req, req) ∈ requests.map (fun x => (nativeKey x, x)) :=
    List.mem_map.mpr ⟨req, List.mem_append_right _ prepared, rfl⟩
  unfold keyCheck at checked
  have compare := List.all_eq_true.mp (List.all_eq_true.mp checked _ a) _ b
  simpa [same] using compare

/-- The five Universe assignments of deployChild. Packed fields preserve
their high bytes. The event operands supply the values installed. -/
private def rowWritesAt (before : World) (r : Installation) (question base : Word) : List AccountWrite :=
  let storage := before r.zoltar
  [(r.zoltar, base, 0), (r.zoltar, base + 1, question),
   (r.zoltar, base + 2, BitVec.ofNat 256 r.request.outcome),
   (r.zoltar, base + 3, replaceField (storage (base + 3)) 0 (BitVec.ofNat 160 r.token)),
   (r.zoltar, base + 4, replaceField (storage (base + 4)) 0 (BitVec.ofNat 248 r.request.source))]

def rowWrites (before : World) (r : Installation) (question : Word) : List AccountWrite :=
  rowWritesAt before r question (universeSlot (BitVec.ofNat 248 r.child))

inductive Step where
  | deploy (receipt : Installation) (question : Word)
  | other (writes : List AccountWrite)

def Step.receipt : Step → Option Installation
  | .deploy receipt _ => some receipt
  | .other _ => none

def Step.effects (before : World) : Step → List AccountWrite
  | .deploy receipt question => rowWrites before receipt question
  | .other writes => writes

def journal (before : World) : List Step → List AccountWrite
  | [] => []
  | step :: steps =>
    let writes := step.effects before
    writes ++ journal (poolEffects before writes) steps

theorem journalAppend (before : World) (prior pool : List Step) :
    journal before (prior ++ pool) = journal before prior ++
      journal (poolEffects before (journal before prior)) pool := by
  induction prior generalizing before with
  | nil => rfl
  | cons step prior ih =>
    simp only [List.cons_append, journal, ih, poolEffects, List.foldl_append, List.append_assoc]

def keepsRow (account : Nat) (child : Universe) (writes : List AccountWrite) : Bool :=
  writes.all fun (a, slot, _) =>
    a != account || (slot != universeSlot child + 2 &&
      slot != universeSlot child + 3 && slot != universeSlot child + 4)

private theorem wordFrame {before : World} {writes : List AccountWrite} {account slot}
    (away : ∀ w ∈ writes, w.1 ≠ account ∨ w.2.1 ≠ slot) :
    poolEffects before writes account slot = before account slot := by
  induction writes generalizing before with
  | nil => rfl
  | cons w rest ih =>
    rw [show poolEffects before (w :: rest) = poolEffects
      (fun a => if a = w.1 then SetterStorage.writeWord (before a) w.2 else before a) rest from rfl]
    rw [ih (fun a ha => away a (List.mem_cons_of_mem _ ha))]
    rcases away w (by simp) with accountAway | slotAway
    · simp [Ne.symm accountAway]
    · by_cases same : account = w.1 <;> simp [same, SetterStorage.writeWord, Ne.symm slotAway]

theorem rowFrame {before : World} {writes account child}
    (checked : keepsRow account child writes = true) :
    let after := poolEffects before writes account
    universeParent after child = universeParent (before account) child ∧
    universeOutcome after child = universeOutcome (before account) child ∧
    universeToken after child = universeToken (before account) child := by
  have away (w : AccountWrite) (mem : w ∈ writes) := List.all_eq_true.mp checked w mem
  simp only [Bool.or_eq_true, Bool.and_eq_true, bne_iff_ne] at away
  exact ⟨congrArg (fun w => field 248 w 0) (wordFrame fun w hw =>
      (away w hw).imp_right fun h => h.2),
    wordFrame fun w hw => (away w hw).imp_right fun h => h.1.1,
    congrArg (fun w => field 160 w 0) (wordFrame fun w hw =>
      (away w hw).imp_right fun h => h.1.2)⟩

private theorem field248 (old : Word) (v : Universe) :
    field 248 (replaceField old 0 v) 0 = v := by
  change (replaceField old 0 v).truncate 248 = v
  -- Bitwise, without `bv_decide`: its Lean 4.36 certificates would add native-compiler trust here.
  apply BitVec.eq_of_getLsbD_eq
  intro i hi
  simp [replaceField, hi]

private theorem field160 (old : Word) (v : Token) :
    field 160 (replaceField old 0 v) 0 = v := by
  change (replaceField old 0 v).truncate 160 = v
  -- Bitwise, without `bv_decide`: its Lean 4.36 certificates would add native-compiler trust here.
  apply BitVec.eq_of_getLsbD_eq
  intro i hi
  simp [replaceField, hi]

private theorem installedRowAt (world : World) (r : Installation) (q base : Word) :
    let storage := poolEffects world (rowWritesAt world r q base) r.zoltar
    field 248 (storage (base + 4)) 0 = BitVec.ofNat 248 r.request.source ∧
    storage (base + 2) = BitVec.ofNat 256 r.request.outcome ∧
    field 160 (storage (base + 3)) 0 = BitVec.ofNat 160 r.token := by
  have sep (a b : Word) (diff : a ≠ b) : base + a ≠ base + b := by
    intro same
    exact diff (by simpa using congrArg (fun w => w - base) same)
  simp [rowWritesAt, poolEffects, SetterStorage.writeWord, sep, field248, field160]

theorem installedRow (world : World) (r : Installation) (q : Word) :
    let child := BitVec.ofNat 248 r.child
    let storage := poolEffects world (rowWrites world r q) r.zoltar
    universeParent storage child = BitVec.ofNat 248 r.request.source ∧
    universeOutcome storage child = BitVec.ofNat 256 r.request.outcome ∧
    universeToken storage child = BitVec.ofNat 160 r.token :=
  installedRowAt world r q _


def receipts (steps : List Step) : List Installation := steps.filterMap Step.receipt

private theorem poolAppend (world : World) (prior later : List AccountWrite) :
    poolEffects world (prior ++ later) = poolEffects (poolEffects world prior) later :=
  List.foldl_append ..

/-- Check the actual suffix after each receipt that can witness this token
read, including earlier intervening committed writes on the reuse arm. -/
def retention (account : Nat) (child : Universe) (read : TokenRead)
    (before : World) : List Step → Bool
  | [] => true
  | step :: steps =>
    let after := poolEffects before (step.effects before)
    let keep := match step with
      | .deploy r _ => !read.matches account r || keepsRow account child (journal after steps)
      | .other _ => true
    keep && retention account child read after steps

private theorem retentionAt {account child read suffix}
    (initial : World) (earlier : List Step) (r : Installation) (q : Word)
    (matched : read.matches account r = true)
    (checked : retention account child read initial (earlier ++ .deploy r q :: suffix) = true) :
    let before := poolEffects initial (journal initial earlier)
    let after := poolEffects before (rowWrites before r q)
    keepsRow account child (journal after suffix) = true := by
  induction earlier generalizing initial with
  | nil =>
    simpa [retention, matched, Step.effects] using! (Bool.and_eq_true_iff.mp checked).1
  | cons step earlier ih =>
    simp only [journal, poolAppend]
    exact ih _ (Bool.and_eq_true_iff.mp checked).2

structure Trace (world : World) (call : CallSite) (request : Invocation)
    (poolWrites : List AccountWrite) where
  initial : World
  prior : List Step
  pool : List Step
  prepares : List Request
  read : TokenRead
  atEntry : world = poolEffects initial (journal initial prior)
  effects : poolWrites = journal world pool
  operandsMatch : read.request = operands request
  inHistory : read.request ∈ prepares
  priorOrder : ∀ r ∈ receipts prior, r.cut < read.cut
  poolOrder : ∀ r ∈ receipts pool, read.cut ≤ r.cut
  cutAfterEntry : call.position < read.cut
  tokenWidth : read.afterToken < 2 ^ 160
  provenance : read.check call.zoltar (receipts (prior ++ pool)) = true
  identity : keyCheck call.zoltar (receipts (prior ++ pool)) prepares = true
  retained : retention call.zoltar request.childReply read initial (prior ++ pool) = true

/-- On the creation arm the matching installation is in this pool CALL;
on reuse it is strictly earlier and the observed token is preserved. -/
def TokenPath {world call request poolWrites} (trace : Trace world call request poolWrites)
    (r : Installation) : Prop :=
  (trace.read.beforeToken = 0 ∧ r ∈ receipts trace.pool ∧ r.cut = trace.read.cut) ∨
  (trace.read.beforeToken ≠ 0 ∧ r ∈ receipts trace.prior ∧ r.cut < trace.read.cut ∧
    trace.read.beforeToken = trace.read.afterToken)

theorem resolve {world call request poolWrites} (trace : Trace world call request poolWrites) :
    let storage := poolEffects world poolWrites call.zoltar
    ∃ r ∈ receipts (trace.prior ++ trace.pool),
      TokenPath trace r ∧
      universeParent storage request.childReply = request.parent ∧
      universeOutcome storage request.childReply = request.outcome ∧
      universeToken storage request.childReply = BitVec.ofNat 160 trace.read.afterToken ∧
      universeToken storage request.childReply ≠ 0 := by
  obtain ⟨r, mem, matched⟩ := List.any_eq_true.mp trace.provenance
  have one : trace.read.check call.zoltar [r] = true :=
    List.any_eq_true.mpr ⟨r, by simp, matched⟩
  obtain ⟨receipt, only, account, key, canonical, token, nonzero, branch⟩ :=
    installation_provenance trace.read call.zoltar [r] one
  simp at only
  subst receipt
  have id := exactRequest trace.identity mem account trace.inHistory (canonical.symm.trans key)
  have child : BitVec.ofNat 248 r.child = request.childReply := by
    rw [key, trace.operandsMatch, canonicalKey, BitVec.ofNat_toNat, BitVec.setWidth_eq]
  have source : BitVec.ofNat 248 r.request.source = request.parent := by
    rw [id, trace.operandsMatch]
    simp [operands]
  have outcome : BitVec.ofNat 256 r.request.outcome = request.outcome := by
    rw [id, trace.operandsMatch]
    simp [operands]
  have path : TokenPath trace r := by
    have splitMem : r ∈ receipts trace.prior ∨ r ∈ receipts trace.pool := by
      simpa [receipts] using mem
    by_cases zero : trace.read.beforeToken = 0
    · have eq := (ite_eq_left zero ▸ branch).1
      exact .inl ⟨zero, splitMem.resolve_left fun h => by
        have lt := trace.priorOrder r h
        omega, eq⟩
    · have h := ite_eq_right zero ▸ branch
      exact .inr ⟨zero, splitMem.resolve_right fun m =>
        (Nat.not_lt_of_ge (trace.poolOrder r m)) h.1, h.1, h.2.1⟩
  obtain ⟨step, stepMem, decoded⟩ := List.mem_filterMap.mp mem
  cases step with
  | other => contradiction
  | deploy actual q =>
    have same := Option.some.inj decoded
    subst actual
    obtain ⟨earlier, suffix, splitHistory⟩ := List.append_of_mem stepMem
    have checked := retentionAt trace.initial earlier r q matched (splitHistory ▸ trace.retained)
    let before := poolEffects trace.initial (journal trace.initial earlier)
    have frame := rowFrame (before := poolEffects before (rowWrites before r q)) checked
    have wrote := installedRow (poolEffects trace.initial (journal trace.initial earlier)) r q
    rw [account, child, source, outcome, token] at wrote
    have combined : poolEffects world poolWrites =
        poolEffects trace.initial (journal trace.initial (trace.prior ++ trace.pool)) := by
      rw [journalAppend, poolAppend, ← trace.atEntry, ← trace.effects]
    rw [combined, splitHistory, journalAppend, poolAppend]
    simp only [journal, Step.effects, poolAppend]
    have tokenAt := frame.2.2.trans wrote.2.2
    refine ⟨r, splitHistory ▸ mem, path, frame.1.trans wrote.1,
      frame.2.1.trans wrote.2.1, tokenAt, ?_⟩
    rw [tokenAt]
    intro zero
    have value := congrArg BitVec.toNat zero
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt trace.tokenWidth] at value
    exact nonzero (token.trans value)

theorem setupNativeReads {world call request} (reads : Reads world call request)
    {time wall : BitVec 48} (trace : Trace world call request reads.poolWrites)
    (token : reads.native.token.toNat = trace.read.afterToken)
    (sameReturn : trace.read.cut < reads.native.setupReturn)
    (forkTime : universeForkTime (zoltarAfter reads time wall) reads.reply.queried = reads.reply.forkTime)
    (question : universeQuestion (zoltarAfter reads time wall) reads.reply.queried = reads.reply.question) :
    NativeReads reads time wall ∧ call.position < trace.read.cut ∧
    trace.read.cut < reads.native.setupReturn ∧ ∃ r ∈ receipts (trace.prior ++ trace.pool), TokenPath trace r := by
  have entry : withCoordinator world call
      (writeClock (world call.coordinator) request.childReply time wall) call.zoltar =
      world call.zoltar := by simp [withCoordinator, Ne.symm reads.zoltarSeparate]
  -- Pool writes use only their own account's prior value.
  have localEffects (before after : World) (writes : List AccountWrite)
      (same : before call.zoltar = after call.zoltar) :
      poolEffects before writes call.zoltar = poolEffects after writes call.zoltar := by
    induction writes generalizing before after with
    | nil => exact same
    | cons w rest ih =>
      apply ih
      change (if call.zoltar = w.1 then SetterStorage.writeWord (before call.zoltar) w.2
          else before call.zoltar) =
        (if call.zoltar = w.1 then SetterStorage.writeWord (after call.zoltar) w.2
          else after call.zoltar)
      rw [same]
  obtain ⟨r, mem, path, parent, outcome, installed, _⟩ := resolve trace
  have project : zoltarAfter reads time wall = poolEffects world reads.poolWrites call.zoltar :=
    localEffects _ _ _ entry
  refine ⟨⟨?_, ?_, ?_, forkTime, question⟩, trace.cutAfterEntry, sameReturn, r, mem, path⟩
  · rw [project, reads.native.selected, parent, reads.native.parentMatches]
  · rw [project, reads.native.selected, outcome, reads.native.outcomeMatches]
  · rw [project, reads.native.selected, installed, ← token, BitVec.ofNat_toNat, BitVec.setWidth_eq]

/-- The expected token is decoded from the authenticated native branch. The
    fork reply has its own independent read projection at the same setup cut. -/
structure Observation {world call request} (reads : Reads world call request)
    (time wall : BitVec 48) where
  trace : Trace world call request reads.poolWrites
  token : reads.native.token.toNat = trace.read.afterToken
  returned : trace.read.cut < reads.native.setupReturn
  forkTime : universeForkTime (zoltarAfter reads time wall) reads.reply.queried = reads.reply.forkTime
  question : universeQuestion (zoltarAfter reads time wall) reads.reply.queried = reads.reply.question

theorem Observation.nativeReads {world call request reads time wall}
    (obs : Observation (world := world) (call := call) (request := request) reads time wall) :
    NativeReads reads time wall :=
  (setupNativeReads reads obs.trace obs.token obs.returned obs.forkTime obs.question).1

def certifiedCut {world call request reads time wall}
    (obs : Observation (world := world) (call := call) (request := request) reads time wall)
    (away : CoordinatorStorage.rootSlot request.parent ∉ setupSlots request.childReply) :
    FreshCut call request :=
  freshCut reads obs.nativeReads away

theorem certifiedFields {world call request reads time wall}
    (obs : Observation (world := world) (call := call) (request := request) reads time wall)
    (away : CoordinatorStorage.rootSlot request.parent ∉ setupSlots request.childReply) :
    let cut := certifiedCut obs away
    universeParent cut.zoltarStorage request.childReply = request.parent ∧
    universeOutcome cut.zoltarStorage request.childReply = request.outcome ∧
    universeToken cut.zoltarStorage request.childReply = BitVec.ofNat 160 obs.trace.read.afterToken := by
  let cut := certifiedCut obs away
  refine ⟨cut.native_resolution.1, cut.native_resolution.2.1, ?_⟩
  rw [← cut.native.selected, cut.nativeToken]
  change reads.native.token = _
  rw [← obs.token]
  simp

/-- Feed the derived setup cut to the published committed-step theorem. -/
theorem committedPreparation {d s t prior tail after branches edges world call request}
    (reads : Reads world call request) {time wall : BitVec 48}
    (obs : Observation reads time wall)
    (away : CoordinatorStorage.rootSlot request.parent ∉ setupSlots request.childReply)
    (clock : clockInput (world call.coordinator) request.parent reads.origin reads.forkTime
      reads.deadline = some (time, wall))
    (deployed : d.matches call)
    (history : Committed d s prior branches)
    (entry : Frame s branches prior (world call.coordinator))
    (unprepared : prepared (world call.coordinator) request.childReply = false)
    (absent : branches request.childReply = none)
    (known : branches request.parent = some edges)
    (separate : Separate s branches request.childReply)
    (tailCut : TailCut s branches (certifiedCut obs away).storage request.parent
      reads.reply.question reads.proposal tail t)
    (publicationApart : CoordinatorStorage.rootSlot request.childReply ∉ overwrites request.childReply)
    (setterAway : ∀ out, FirstFixExecution.prepare (certifiedCut obs away).storage s request.parent
        (fun _ => reads.reply.question) reads.proposal = some (out, tail) →
        ∀ w ∈ SetterTrace.physicalWrites CoordinatorStorage.Layout.fixedTree out,
          w.1 ∉ setupSlots request.childReply)
    (continuation : Frame t (install branches request.childReply
      (edges ++ [(reads.reply.question.toNat, reads.proposal)])) tail after) :
    let cut := certifiedCut obs away
    let extended := install branches request.childReply
      (edges ++ [(reads.reply.question.toNat, reads.proposal)])
    runSetup world call request reads.origin reads.forkTime reads.deadline reads.poolWrites =
      some cut.storage ∧
    runTail cut.storage s request.parent reads.reply.question reads.proposal = some (t, tail) ∧
    TailPublication cut.storage tail s request.parent request.childReply
      reads.reply.question reads.proposal ∧
    Committed d t after extended ∧ Represented t after extended :=
  committedFresh reads obs.nativeReads away clock deployed history entry unprepared absent known
    separate tailCut publicationApart setterAway continuation

private theorem frameRefl (s : QuestionMap.State) (branches : Branches) (storage : Storage) :
    Frame s branches storage storage :=
  ⟨rfl, rfl, fun _ => rfl, fun _ _ _ => rfl, fun _ _ _ => rfl⟩

/-- Publish the Invalid and nonzero sibling cuts into the same history and
    read them back using the existing siblings theorem. -/
theorem siblingReadback {d s t u initial middle final branches ancestors
    wl cl il wr cr ir} {rl : Reads wl cl il} {rr : Reads wr cr ir} {tl bl tr br : BitVec 48}
    (l : Observation rl tl bl) (r : Observation rr tr br)
    (la : CoordinatorStorage.rootSlot il.parent ∉ setupSlots il.childReply)
    (ra : CoordinatorStorage.rootSlot ir.parent ∉ setupSlots ir.childReply)
    (history : Committed d s initial branches)
    (ld : d.matches cl) (rd : d.matches cr)
    (lp : Frame s branches initial (wl cl.coordinator))
    (lu : prepared (wl cl.coordinator) il.childReply = false)
    (ln : branches il.childReply = none)
    (lk : branches il.parent = some ancestors)
    (ls : Separate s branches il.childReply)
    (lt : TailCut s branches (certifiedCut l la).storage il.parent rl.reply.question
      rl.proposal middle t)
    (rp : Frame t (install branches il.childReply
      (ancestors ++ [(rl.reply.question.toNat, rl.proposal)])) middle (wr cr.coordinator))
    (ru : prepared (wr cr.coordinator) ir.childReply = false)
    (rn : branches ir.childReply = none)
    (rs : Separate t (install branches il.childReply
      (ancestors ++ [(rl.reply.question.toNat, rl.proposal)])) ir.childReply)
    (rt : TailCut t (install branches il.childReply
      (ancestors ++ [(rl.reply.question.toNat, rl.proposal)])) (certifiedCut r ra).storage
      ir.parent rr.reply.question rr.proposal final u)
    (parent : ir.parent = il.parent) (question : rr.reply.question = rl.reply.question)
    (distinct : il.childReply ≠ ir.childReply) (oldParent : il.parent ≠ il.childReply)
    (first : Lineage.firstProposal rl.reply.question.toNat ancestors = none)
    (invalid : rl.proposal = Lineage.invalid) (nonzero : rr.proposal.val ≠ 0) :
    CoordinatorStorage.publicRead final il.childReply rl.reply.question = some (true, 0) ∧
    CoordinatorStorage.publicRead final ir.childReply rl.reply.question ≠
      CoordinatorStorage.publicRead final il.childReply rl.reply.question := by
  let leftEdges := ancestors ++ [(rl.reply.question.toNat, rl.proposal)]
  let rightEdges := ancestors ++ [(rr.reply.question.toNat, rr.proposal)]
  have left : Committed d t middle (install branches il.childReply leftEdges) :=
    .fresh cl il (certifiedCut l la) ld history lp lu ln lk (setupFrame ls) lt
      (frameRefl _ _ _)
  have right : Committed d u final
      (install (install branches il.childReply leftEdges) ir.childReply rightEdges) :=
    .fresh cr ir (certifiedCut r ra) rd left rp ru
      (by simp [install, Ne.symm distinct, rn])
      (by simpa [parent, install, oldParent] using lk) (setupFrame rs) rt
      (frameRefl _ _ _)
  apply siblings (invalidOther := rr.proposal) right first
  · simp [install, distinct, leftEdges, invalid]
  · simp [install, rightEdges, question]
  · exact nonzero

/-- The coordinator's prepared shortcut is independent of the native token
read or installation journal and returns the original world. -/
theorem shortcut {world call request}
    (hit : prepared (world call.coordinator) request.childReply = true) :
    enter world call request = (request.childReply, some world) ∧
    runReuse (world call.coordinator) request.parent request.outcome =
      some (request.childReply, world call.coordinator) :=
  preparedReturn hit

#print axioms canonicalKey
#print axioms exactRequest
#print axioms installedRow
#print axioms resolve
#print axioms setupNativeReads
#print axioms certifiedFields
#print axioms committedPreparation
#print axioms siblingReadback
#print axioms shortcut

end Inv16FreshRoot.NativePrepare
