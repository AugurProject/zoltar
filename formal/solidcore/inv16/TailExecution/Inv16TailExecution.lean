import Inv16NativePrepare

set_option warningAsError true
set_option maxHeartbeats 2000000

namespace Inv16FreshRoot.TailExecution

open Getter QuestionMap PrepareHistory SetterStorage
open AlreadyFixed (Universe)
open CoordinatorStorage (assignRoot childKey publicRead readRoot replaceRoot rootSlot)
open Inv16Coordinator (raw encode)
open Lineage (Outcome firstProposal)
open SetterTrace (Result Slot address MayWrite Relevant physicalWrites)

private abbrev tree := CoordinatorStorage.Layout.fixedTree

/-- Source projection of two consecutive coordinator cuts. The intermediate
storage is the setter return cut and the input to the packed publication. -/
structure ZeroExecution (s : State) (before : Storage) (parent : Universe)
    (q : Word) (proposal : Outcome) (middle after : Storage) (out : Result) : Prop where
  setter : FirstFixExecution.run before tree q (raw proposal + 1) s
    (readRoot before parent) = some out
  setterStores : middle = (physicalWrites tree out).foldl writeWord before
  publish : after = writeWord middle (rootSlot (childKey parent (raw proposal)),
    replaceRoot (middle (rootSlot (childKey parent (raw proposal))))
      (BitVec.ofNat 64 out.cursor.root))

/-- The non-index portion is finite: the two counters and three words per live row. -/
def LiveWord (count : Nat) : Slot → Prop
  | .index _ => False
  | slot => Relevant count slot

structure SetterSlots (q : Word) (s t : State) : Prop where
  live : ∀ writer, MayWrite s.tree.lastId t.tree.lastId q (s.indices.index q.toNat = 0) writer →
    ∀ reader, LiveWord t.tree.lastId reader → reader ≠ writer →
      address tree reader ≠ address tree writer
  indices : ∀ writer, MayWrite s.tree.lastId t.tree.lastId q (s.indices.index q.toNat = 0) writer →
    ∀ query : Word, Slot.index query ≠ writer → indexSlot tree query ≠ address tree writer

theorem SetterSlots.separate {q s t} (slots : SetterSlots q s t) :
    SetterTrace.Separate tree q s t := by
  intro writer written reader live distinct
  cases reader with
  | index query => exact slots.indices writer written query distinct
  | nodeCount => exact slots.live writer written .nodeCount live distinct
  | indexCount => exact slots.live writer written .indexCount live distinct
  | row id field => exact slots.live writer written (.row id field) live distinct

/-- Retention compares each registered root with the actual setter log and the
single publication slot. It does not impose a frame on unrelated words. -/
def RetainedSlots (branches : Branches) (out : Result) (child : Universe) : Prop :=
  ∀ u edges, branches u = some edges →
    rootSlot u ≠ rootSlot child ∧
    ∀ write ∈ physicalWrites tree out, rootSlot u ≠ write.1

theorem ZeroExecution.reached {s before parent q proposal middle after out}
    (execution : ZeroExecution s before parent q proposal middle after out)
    (zero : runQuestion before tree q 257 (readRoot before parent) = some 0) :
    FirstFixExecution.prepare before s parent (fun _ => q) proposal = some (out, after) := by
  have logEq : FirstFixExecution.replay before tree out.cursor.writes =
      (physicalWrites tree out).foldl writeWord before := by
    unfold FirstFixExecution.replay physicalWrites
    congr 1
  let child := childKey parent (raw proposal)
  let root := BitVec.ofNat 64 out.cursor.root
  have written : after = assignRoot middle child root := by
    refine execution.publish.trans ?_
    funext slot
    simp only [writeWord, assignRoot, child, root]
    split
    · rename_i same
      rw [same]
    · rfl
  have installed : after = assignRoot (FirstFixExecution.replay before tree out.cursor.writes)
      child root :=
    written.trans (congrArg (fun storage => assignRoot storage child root)
      (execution.setterStores.trans logEq.symm))
  dsimp only [child, root] at installed
  have ran := execution.setter
  simp only [FirstFixExecution.prepare, zero, ran]
  exact congrArg (fun storage => some (out, storage)) installed.symm

theorem onZero {s branches before parent q proposal middle after out}
    (execution : ZeroExecution s before parent q proposal middle after out)
    (slots : SetterSlots q s out.state)
    (publication : AssignmentSeparate out.state tree (childKey parent (raw proposal)))
    (retained : RetainedSlots branches out (childKey parent (raw proposal)))
    (zero : runQuestion before tree q 257 (readRoot before parent) = some 0) :
    ∃ result : Result,
      FirstFixExecution.prepare before s parent (fun _ => q) proposal = some (result, after) ∧
      out.state = result.state ∧ SetterTrace.Separate tree q s result.state ∧
      AssignmentSeparate result.state tree (childKey parent (raw proposal)) ∧
      ∀ u edges, branches u = some edges →
        FirstFixExecution.BranchSeparate tree result (childKey parent (raw proposal)) u :=
  ⟨out, execution.reached zero, rfl, slots.separate, publication, retained⟩

theorem zeroTailCut {s branches before parent q proposal middle after out}
    (execution : ZeroExecution s before parent q proposal middle after out)
    (slots : SetterSlots q s out.state)
    (publication : AssignmentSeparate out.state tree (childKey parent (raw proposal)))
    (retained : RetainedSlots branches out (childKey parent (raw proposal)))
    (zero : runQuestion before tree q 257 (readRoot before parent) = some 0) :
    TailCut s branches before parent q proposal after out.state :=
  ⟨onZero execution slots publication retained, fun _ nonzero hit =>
    False.elim (nonzero (Option.some.inj (hit.symm.trans zero)))⟩

open SetupWrites (setupSlots overwrites clockInput)
open NativePrepare (Observation certifiedCut committedPreparation)

theorem freshPublic {d s prior middle tail after branches edges world call request}
    (reads : SetupWrites.Reads world call request) {time wall : BitVec 48}
    (obs : Observation reads time wall)
    (away : rootSlot request.parent ∉ setupSlots request.childReply)
    (clock : clockInput (world call.coordinator) request.parent reads.origin reads.forkTime
      reads.deadline = some (time, wall))
    (deployed : d.matches call)
    (history : Committed d s prior branches)
    (entry : Frame s branches prior (world call.coordinator))
    (unprepared : prepared (world call.coordinator) request.childReply = false)
    (absent : branches request.childReply = none)
    (known : branches request.parent = some edges)
    (setupSlotsSeparate : SetupWrites.Separate s branches request.childReply)
    {out : Result}
    (execution : ZeroExecution s (certifiedCut obs away).storage request.parent
      reads.reply.question reads.proposal middle tail out)
    (zero : runQuestion (certifiedCut obs away).storage tree reads.reply.question 257
      (readRoot (certifiedCut obs away).storage request.parent) = some 0)
    (slots : SetterSlots reads.reply.question s out.state)
    (publication : AssignmentSeparate out.state tree (childKey request.parent (raw reads.proposal)))
    (retained : RetainedSlots branches out (childKey request.parent (raw reads.proposal)))
    (publicationApart : rootSlot request.childReply ∉ overwrites request.childReply)
    (setterAway : ∀ w ∈ physicalWrites tree out, w.1 ∉ setupSlots request.childReply)
    (continuation : Frame out.state (install branches request.childReply
      (edges ++ [(reads.reply.question.toNat, reads.proposal)])) tail after) :
    Committed d out.state after (install branches request.childReply
      (edges ++ [(reads.reply.question.toNat, reads.proposal)])) ∧
    publicRead after request.childReply reads.reply.question =
      some (Composition.publicValue (some reads.proposal)) ∧
    (∀ u es, branches u = some es → ∀ query, publicRead after u query = publicRead prior u query) := by
  have tailCut := zeroTailCut execution slots publication retained zero
  have reached := execution.reached zero
  have setterFootprint : ∀ result, FirstFixExecution.prepare (certifiedCut obs away).storage
      s request.parent (fun _ => reads.reply.question) reads.proposal = some (result, tail) →
      ∀ w ∈ physicalWrites tree result, w.1 ∉ setupSlots request.childReply := by
    intro r ran
    have same : out = r := congrArg Prod.fst (Option.some.inj (reached.symm.trans ran))
    subst r
    exact setterAway
  obtain ⟨_, _, _, next, _⟩ := committedPreparation reads obs away clock deployed history
    entry unprepared absent known setupSlotsSeparate tailCut publicationApart setterFootprint continuation
  have setupHistory := Committed.other (Committed.other history entry)
    (SetupWrites.setupFrame (time := time) (wall := wall) setupSlotsSeparate)
  have old := (first_read setupHistory known reads.reply.question).1
  have noneBefore : firstProposal reads.reply.question.toNat edges = none := by
    have word := Option.some.inj (old.symm.trans zero)
    cases first : firstProposal reads.reply.question.toNat edges with
    | none => rfl
    | some outcome =>
      rw [first] at word
      exact (Inv16Coordinator.encodedFixed outcome word).elim
  have installed : install branches request.childReply
      (edges ++ [(reads.reply.question.toNat, reads.proposal)]) request.childReply =
      some (edges ++ [(reads.reply.question.toNat, reads.proposal)]) := by simp [install]
  refine ⟨next, ?_, ?_⟩
  · simpa [firstProposal_append, noneBefore, firstProposal] using
      (first_read next installed reads.reply.question).2
  · intro u es registered query
    have different : u ≠ request.childReply := by
      intro eq
      have impossible : (none : Option (List Lineage.Edge)) = some es :=
        absent.symm.trans (eq ▸ registered)
      cases impossible
    exact retained_read history next different registered query

#print axioms SetterSlots.separate
#print axioms ZeroExecution.reached
#print axioms onZero
#print axioms zeroTailCut
#print axioms freshPublic

end Inv16FreshRoot.TailExecution
