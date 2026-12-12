import Inv16TailExecution

set_option warningAsError true
set_option maxHeartbeats 300000
set_option maxRecDepth 8192

namespace Inv16FreshRoot.ExistingFixExecution

open Getter QuestionMap PrepareHistory SetterStorage TailExecution
open AlreadyFixed (Universe)
open CoordinatorStorage (assignRoot childKey publicRead readRoot replaceRoot rootSlot)
open Inv16Coordinator (raw encode)
open Lineage (Edge Outcome firstProposal)
open SetupWrites (World Reads setupSlots overwrites clockInput)
open NativePrepare (Observation certifiedCut)

private abbrev tree := CoordinatorStorage.Layout.fixedTree

/-- The nonzero guard skips the setter. The packed write uses the
captured parent root and the current child word. -/
def hitStore (before : Storage) (parent : Universe) (proposal : Outcome) : Storage :=
  let slot := rootSlot (childKey parent (raw proposal))
  writeWord before (slot, replaceRoot (before slot) (readRoot before parent))

theorem hitStore_eq (before : Storage) (parent : Universe) (proposal : Outcome) :
    hitStore before parent proposal =
      assignRoot before (childKey parent (raw proposal)) (readRoot before parent) := by
  funext slot
  simp only [hitStore, writeWord, assignRoot]
  split
  · rename_i same
    rw [same]
  · rfl

theorem hitTailCut {s branches before parent q proposal word}
    (read : runQuestion before tree q 257 (readRoot before parent) = some word)
    (nonzero : word ≠ 0)
    (publication : AssignmentSeparate s tree (childKey parent (raw proposal)))
    (retained : ∀ u es, branches u = some es →
      rootSlot u ≠ rootSlot (childKey parent (raw proposal))) :
    TailCut s branches before parent q proposal (hitStore before parent proposal) s := by
  constructor
  · intro zero
    exact (nonzero (Option.some.inj (read.symm.trans zero))).elim
  · intro _ _ _
    exact ⟨rfl, hitStore_eq .., publication, retained⟩

/-- Observations at the reached fresh guard. The hit output is computed
from the packed write. The zero output uses the checked setter log. -/
inductive FreshArm (s : State) (branches : Branches) (before : Storage)
    (parent : Universe) (q : Word) (proposal : Outcome) : State → Storage → Prop where
  | zero {middle after out} :
      ZeroExecution s before parent q proposal middle after out →
      runQuestion before tree q 257 (readRoot before parent) = some 0 →
      SetterSlots q s out.state →
      AssignmentSeparate out.state tree (childKey parent (raw proposal)) →
      RetainedSlots branches out (childKey parent (raw proposal)) →
      (∀ w ∈ SetterTrace.physicalWrites tree out,
        w.1 ∉ setupSlots (childKey parent (raw proposal))) →
      FreshArm s branches before parent q proposal out.state after
  | hit {word} :
      runQuestion before tree q 257 (readRoot before parent) = some word →
      word ≠ 0 →
      AssignmentSeparate s tree (childKey parent (raw proposal)) →
      (∀ u es, branches u = some es →
        rootSlot u ≠ rootSlot (childKey parent (raw proposal))) →
      FreshArm s branches before parent q proposal s (hitStore before parent proposal)

theorem FreshArm.sound {s branches before parent q proposal t after}
    (arm : FreshArm s branches before parent q proposal t after) :
    TailCut s branches before parent q proposal after t ∧
    ∀ out, FirstFixExecution.prepare before s parent (fun _ => q) proposal = some (out, after) →
      ∀ w ∈ SetterTrace.physicalWrites tree out,
        w.1 ∉ setupSlots (childKey parent (raw proposal)) := by
  cases arm with
  | zero execution zero slots publication retained away =>
    refine ⟨zeroTailCut execution slots publication retained zero, ?_⟩
    intro out ran
    have same : out = _ := congrArg Prod.fst (Option.some.inj (ran.symm.trans (execution.reached zero)))
    rw [same]
    exact away
  | hit read nonzero publication retained =>
    refine ⟨hitTailCut read nonzero publication retained, ?_⟩
    intro out ran
    simp [FirstFixExecution.prepare, read] at ran
    exact (nonzero ran.1).elim

/-- Dispatch after the outer freeze. The prepared arm bypasses the fresh
continuation. The outer wrapper forwards the internal return key. -/
def runPublic (entry : Storage) (parent : Universe) (outcome : Word)
    (fresh : Unit → Option (State × Storage)) (s : State) :
    Option (Universe × State × Storage) :=
  let child := childKey parent outcome
  if prepared entry child then some (child, s, entry)
  else (fresh ()).map fun (t, tail) => (child, t, tail)

theorem preparedReturn {entry : Storage} {s : State} {request : Invocation}
    (hit : prepared entry request.childReply = true) (fresh : Unit → Option (State × Storage)) :
    runPublic entry request.parent request.outcome fresh s = some (request.childReply, s, entry) := by
  simp only [runPublic, ← request.canonical, hit, ite_true]

private theorem dispatchFresh {entry : Storage} {s t : State} {request : Invocation}
    {fresh : Unit → Option (State × Storage)} {tail : Storage}
    (unprepared : prepared entry request.childReply = false) (ran : fresh () = some (t, tail)) :
    runPublic entry request.parent request.outcome fresh s = some (request.childReply, t, tail) := by
  simp only [runPublic, ← request.canonical, unprepared, Bool.false_eq_true, ite_false, ran,
    Option.map_some]

private theorem retainInstalled {branches : Branches} {child u : Universe} {edges old : List Edge}
    (absent : branches child = none) (registered : branches u = some old) :
    install branches child edges u = some old := by
  have distinct : u ≠ child := by
    intro same
    have impossible := (congrArg branches same).trans absent
    exact Option.some_ne_none old (registered.symm.trans impossible)
  exact (ite_eq_right distinct).trans registered

def extend (branches : Branches) (request : Invocation) (edges : List Edge)
    (q : Word) (proposal : Outcome) : Branches :=
  install branches request.childReply (edges ++ [(q.toNat, proposal)])

def runFresh {world call request} (reads : Reads world call request) (s : State) :
    Option (State × Storage) :=
  (SetupWrites.runSetup world call request reads.origin reads.forkTime
    reads.deadline reads.poolWrites).bind fun cut =>
      runTail cut s request.parent reads.reply.question reads.proposal

private theorem runFresh_of_cuts {world call request s t cut tail} (reads : Reads world call request)
    (setup : SetupWrites.runSetup world call request reads.origin reads.forkTime reads.deadline
      reads.poolWrites = some cut)
    (ran : runTail cut s request.parent reads.reply.question reads.proposal = some (t, tail)) :
    runFresh reads s = some (t, tail) := by
  simp only [runFresh, setup, Option.bind_some, ran]

/-- The shortcut's internal storage is its entry by construction.
The final frame covers surrounding writes, such as the lock epilogue. -/
inductive PublicStep (d : Deployment) (s : State) (prior : Storage) (branches : Branches)
    (world : World) (call : CallSite) (request : Invocation) :
    (Unit → Option (State × Storage)) → State → Storage → Branches → List Edge → Prop where
  | prepared {after edges} :
      d.matches call →
      Frame s branches prior (world call.coordinator) →
      PrepareHistory.prepared (world call.coordinator) request.childReply = true →
      branches request.childReply = some edges →
      Frame s branches (world call.coordinator) after →
      PublicStep d s prior branches world call request (fun _ => none) s after branches edges
  | fresh {t tail after edges time wall} (reads : Reads world call request)
      (obs : Observation reads time wall)
      (away : rootSlot request.parent ∉ setupSlots request.childReply) :
      clockInput (world call.coordinator) request.parent reads.origin reads.forkTime
        reads.deadline = some (time, wall) →
      d.matches call →
      Frame s branches prior (world call.coordinator) →
      PrepareHistory.prepared (world call.coordinator) request.childReply = false →
      branches request.childReply = none →
      branches request.parent = some edges →
      SetupWrites.Separate s branches request.childReply →
      FreshArm s branches (certifiedCut obs away).storage request.parent
        reads.reply.question reads.proposal t tail →
      rootSlot request.childReply ∉ overwrites request.childReply →
      Frame t (extend branches request edges reads.reply.question reads.proposal) tail after →
      PublicStep d s prior branches world call request (fun _ => runFresh reads s) t after
        (extend branches request edges reads.reply.question reads.proposal)
        (edges ++ [(reads.reply.question.toNat, reads.proposal)])

private theorem freshObserved {d s prior branches world call request t tail after edges time wall}
    (history : Committed d s prior branches)
    (reads : Reads world call request) (obs : Observation reads time wall)
    (away : rootSlot request.parent ∉ setupSlots request.childReply)
    (clock : clockInput (world call.coordinator) request.parent reads.origin reads.forkTime
        reads.deadline = some (time, wall))
    (deployed : d.matches call)
    (entry : Frame s branches prior (world call.coordinator))
    (unprepared : prepared (world call.coordinator) request.childReply = false)
    (absent : branches request.childReply = none)
    (known : branches request.parent = some edges)
    (separate : SetupWrites.Separate s branches request.childReply)
    (arm : FreshArm s branches (certifiedCut obs away).storage request.parent
        reads.reply.question reads.proposal t tail)
    (apart : rootSlot request.childReply ∉ overwrites request.childReply)
    (continuation : Frame t (extend branches request edges reads.reply.question reads.proposal) tail after) :
    let next := extend branches request edges reads.reply.question reads.proposal
    (∃ tail,
      runPublic (world call.coordinator) request.parent request.outcome (fun _ => runFresh reads s) s =
        some (request.childReply, t, tail) ∧ Frame t next tail after) ∧
      Committed d t after next ∧
      next request.childReply = some (edges ++ [(reads.reply.question.toNat, reads.proposal)]) ∧
      (∀ u es, branches u = some es → next u = some es) := by
  have key : request.childReply = childKey request.parent (raw reads.proposal) :=
    request.canonical.trans (congrArg (childKey request.parent) reads.exactOutcome.symm)
  obtain ⟨observed, writes⟩ := arm.sound
  have footprint (w : Word × Word)
      (avoid : w.1 ∉ setupSlots (childKey request.parent (raw reads.proposal))) :
      w.1 ∉ setupSlots request.childReply := key.symm ▸ avoid
  obtain ⟨setup, ran, _, nextHistory, _⟩ := NativePrepare.committedPreparation reads obs away
    clock deployed history entry unprepared absent known separate observed apart
      (fun out reached w mem => footprint w (writes out reached w mem)) continuation
  have execution := runFresh_of_cuts reads setup ran
  have dispatch := dispatchFresh (fresh := fun _ => runFresh reads s) (s := s) unprepared execution
  exact ⟨⟨tail, dispatch, continuation⟩, nextHistory, ite_eq_left rfl,
    fun _ _ registered => retainInstalled absent registered⟩

private theorem observed {d s prior branches world call request fresh t after next edges}
    (history : Committed d s prior branches)
    (step : PublicStep d s prior branches world call request fresh t after next edges) :
    (∃ tail,
      runPublic (world call.coordinator) request.parent request.outcome fresh s =
        some (request.childReply, t, tail) ∧ Frame t next tail after) ∧
      Committed d t after next ∧ next request.childReply = some edges ∧
      (∀ u es, branches u = some es → next u = some es) := by
  cases step with
  | prepared deployed entry hit known continuation =>
    exact ⟨⟨_, preparedReturn hit _, continuation⟩,
      .reuse call request deployed history entry hit ⟨_, known⟩ continuation, known,
      fun _ _ registered => registered⟩
  | fresh reads obs away clock deployed entry unprepared absent known separate arm apart continuation =>
    exact freshObserved history reads obs away clock deployed entry unprepared absent known separate
      arm apart continuation

/-- In every arm the returned child exposes the literal earliest proposal
for each query. A fresh edge appends the raw proposal even on a hit.
A repeated preparation keeps the already registered lineage. -/
theorem publicLineage {d s prior branches world call request fresh t after next edges}
    (history : Committed d s prior branches)
    (step : PublicStep d s prior branches world call request fresh t after next edges) :
    (∃ tail,
      runPublic (world call.coordinator) request.parent request.outcome fresh s =
        some (request.childReply, t, tail) ∧ Frame t next tail after) ∧
    Committed d t after next ∧
    next request.childReply = some edges ∧
    (∀ query, runQuestion after tree query 257 (readRoot after request.childReply) =
      some (encode (firstProposal query.toNat edges)) ∧
      publicRead after request.childReply query =
        some (Composition.publicValue (firstProposal query.toNat edges))) ∧
    (∀ u es, branches u = some es → ∀ query,
      publicRead after u query = publicRead prior u query) := by
  obtain ⟨run, nextHistory, known, retained⟩ := observed history step
  exact ⟨run, nextHistory, known, first_read nextHistory known,
    fun u es old q => (first_read nextHistory (retained u es old) q).2.trans
      (first_read history old q).2.symm⟩

#print axioms hitStore_eq
#print axioms hitTailCut
#print axioms FreshArm.sound
#print axioms preparedReturn
#print axioms publicLineage

end Inv16FreshRoot.ExistingFixExecution
