import FirstFunding

namespace Inv12.FirstFunding.Examples

open Journal (Trace)
open Inv11.ChildSlots (Request)

private def choice : Inv11.GrossShare.OwnerChoice := ⟨1, 0, 2, 4⟩

private def cut : Journal.Cut :=
  ⟨100, .branch (.ordinary 1 4) (.ordinary 2 6), none, .empty⟩

private def trace : Trace :=
  ⟨7, cut, 1, 2, SourceGuard.deadline 1, [.other],
    [⟨2, .frame⟩, ⟨2, .choose ⟨choice, 0, false, false⟩⟩, ⟨3, .frame⟩,
      ⟨SourceGuard.deadline 1, .frame⟩], fun _ => ⟨0, 0, 0, 0⟩, fun _ => none⟩

private def key (r : Request) : Nat := r.source * 2 + r.outcome % 2

private def recoverAt (time : Nat) (commits : Bool) : Attempt :=
  ⟨.recover 7 ⟨time, 3, 1, 1⟩, true, commits⟩

private def historyAt (choiceTime : Nat) : List Attempt :=
  [recoverAt 1 false, ⟨.sourceFreeze 2 false, true, true⟩, ⟨.choose 7 choiceTime choice, true, true⟩,
    ⟨.sourceFreeze 3 true, true, true⟩, recoverAt (deadline trace) false]

private def history : List Attempt := historyAt 2

private def before : World := (run trace key constructed history).1

private def firstWorld : World :=
  (step trace key before (recoverAt (deadline trace) true)).1

theorem early :
    step trace key constructed (recoverAt 1 true) = (constructed, .other) :=
  predeadline trace key constructed ⟨1, 3, 1, 1⟩ (by decide) true true

theorem failed :
    let prior := (run trace key constructed (history.take 4)).1
    step trace key prior (recoverAt (deadline trace) false) = (prior, .other) ∧
      (fund trace (freeze trace (deadline trace) prior)).neutral = 60 := by
  exact ⟨rollback _ _ _ _ _, by decide⟩

theorem first :
    before.funded = false ∧ assigned trace before = 40 ∧
      firstWorld.funded = true ∧ firstWorld.neutral = 60 ∧ packed firstWorld = 0x10101 := by
  decide

theorem later :
    step trace key firstWorld (recoverAt (deadline trace + 1) true) = (firstWorld, .other) := by
  exact later_recovery _ _ _ _ (by decide) (by decide)

theorem inline :
    let result := (step trace key constructed (recoverAt (deadline trace) true)).1
    result.frozen = true ∧ result.funded = true ∧ result.neutral = 100 ∧ packed result = 0x101 := by
  decide

private def valid : Journal.Valid trace (fun _ => True) where
  represented := by
    simp [trace, cut, Journal.Cut.Represented, Journal.Cut.currentRoot, Journal.Root.Represented,
      Journal.Cut.inventory, Journal.Root.inventory, FullAllocation.Inventory.pieces,
      FullAllocation.Root.inventory]
  forkExists := by decide
  forkBeforeFreeze := by decide
  timeOrder := by decide
  recovery := Nat.le_refl _
  choicesOpen := by
    intro time read member
    have observed := (show time = 2 ∧ _ from by simpa [trace] using member).1
    subst time
    unfold SourceGuard.choose
    decide
  preFreeze := by simp [trace, Inv11.ChildSlots.Event.request]
  foreign := by simp [trace]
  sameBid := by simp [trace]
  covered := fun _ _ _ _ => trivial

private theorem inventory :
    Journal.InventoryRun trace.cut.inventory.pieces [] trace.entries [⟨2, 6, none⟩] := by
  apply Journal.InventoryRun.frame _ trivial
  apply Journal.InventoryRun.choose _ (by unfold Journal.validExport; decide)
  apply Journal.InventoryRun.frame _ trivial
  apply Journal.InventoryRun.frame _ trivial
  exact .done

private theorem noEarlier : NoRecovery trace key constructed history := by
  apply NoRecovery.cons (by simp [committedRecovery, recoverAt])
  apply NoRecovery.cons (by simp [committedRecovery])
  apply NoRecovery.cons (by simp [committedRecovery])
  apply NoRecovery.cons (by simp [committedRecovery])
  exact .cons (by simp [committedRecovery, recoverAt]) (.nil _)

private theorem separate : Inv11.ChildSlots.Separate key (fun _ => True) := by
  intro a b _ _ unequal same
  unfold key at same
  omega

private theorem aligned : JournalPrefix trace (run trace key constructed history).2 :=
  ⟨rfl, rfl⟩

theorem retimed_prefix :
    let replay := run trace key constructed (historyAt 3)
    replay.2.map Observation.event = trace.events ∧ replay.1.freezeTime = some trace.freezeTime ∧
      ¬ JournalPrefix trace replay.2 := by
  refine ⟨rfl, rfl, fun aligned => ?_⟩
  have mismatch := congrArg (List.map Prod.fst) aligned.entries
  change [2, 3, 3, deadline trace] = [2, 2, 3, deadline trace] at mismatch
  simp at mismatch

theorem start_branch :
    let request : Request := ⟨7, 0⟩
    let time := deadline trace
    let staged := (applyCall trace key constructed (.startBranch time request)).1
    let committed := (step trace key constructed ⟨.startBranch time request, true, true⟩).1
    let result := (step trace key committed (recoverAt time true)).1
    staged.slots.preparedBy (key request) = some request ∧ staged.migrationPrepared = true ∧
      step trace key constructed ⟨.startBranch time request, true, false⟩ = (constructed, .other) ∧
      committed.slots.preparedBy (key request) = some request ∧ packed committed = 0x10001 ∧
      packed result = 0x10101 ∧ result.neutral = 100 := by
  exact ⟨by decide, by decide, rollback _ _ _ _ _, by decide, by decide, by decide, by decide⟩

theorem finalizer_paths :
    let request : Request := ⟨7, 0⟩
    let child := key request
    let time := deadline trace + 30 * 86400
    let ensure := ensureAttempt trace key constructed child 0 time request 11 false
    let ensured := (step trace key constructed (ensure true)).1
    let recovered := (step trace key ensured (recoverAt (time + 1) true)).1
    let prepared := (step trace key constructed ⟨.prepare 2 request, true, true⟩).1
    let finalize := finalizeAttempt trace prepared child time false
    let finalized := (step trace key prepared (finalize true)).1
    ensured.freezeTime = some time ∧ recovered.freezeTime = some time ∧
      ensured.slots.preparedBy child = some request ∧ packed recovered = 0x10101 ∧
      step trace key constructed (ensure false) = (constructed, .other) ∧
      prepared.migrationPrepared = false ∧ finalized.migrationPrepared = true ∧
      finalized.freezeTime = some 2 ∧ finalized.slots.preparedBy child = some request ∧
      step trace key prepared (finalize false) = (prepared, .other) := by
  refine ⟨rfl, rfl, rfl, rfl, ?_, rfl, rfl, rfl, rfl, ?_⟩ <;> rfl

theorem finalizer_guards :
    let localRequest : Request := ⟨7, 0⟩
    let foreignRequest : Request := ⟨8, 1⟩
    let child := key localRequest
    let time := deadline trace + 30 * 86400
    let localPrepared := (step trace key constructed ⟨.prepare 2 localRequest, true, true⟩).1
    let foreignPrepared := (step trace key constructed ⟨.prepare 2 foreignRequest, true, true⟩).1
    let foreignCall := finalizeAttempt trace foreignPrepared (key foreignRequest) time false true
    let alreadyPrepared := ensureAttempt trace key localPrepared child 0 time foreignRequest 0 false true
    let missingToken := ensureAttempt trace key constructed child 0 time localRequest 0 false true
    let wrongKey := ensureAttempt trace key constructed child 0 time foreignRequest 11 false true
    step trace key foreignPrepared foreignCall = (foreignPrepared, .other) ∧
      (step trace key localPrepared alreadyPrepared).1.migrationPrepared = true ∧
      (step trace key localPrepared alreadyPrepared).1.freezeTime = some 2 ∧
      missingToken.prefixOK = false ∧ wrongKey.prefixOK = false ∧
      step trace key constructed missingToken = (constructed, .other) ∧
      step trace key constructed wrongKey = (constructed, .other) := by
  exact ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩

theorem same_journal :
    firstWorld.neutral = RecoveryBoundary.initialNeutral (Journal.boundary valid key inventory) ∧
      before.slots.counters (key ⟨7, 0⟩) =
        Inv11.ChildSlots.view (RecoveryBoundary.beforeFunding (Journal.boundary valid key inventory))
          (key ⟨7, 0⟩) := by
  have joined := journal_first_funding valid separate inventory ⟨7, 0⟩ trivial rfl
    history aligned (recoverAt (deadline trace) true) ⟨deadline trace, 3, 1, 1⟩ rfl rfl
    ⟨_, rfl, rfl, rfl, by decide⟩ noEarlier rfl
  exact ⟨joined.2.2.2.1, joined.2.2.2.2.2.1⟩

private def inlineTrace : Trace :=
  { trace with freezeTime := trace.fundingTime, entries := [] }

private def inlineValid : Journal.Valid inlineTrace (fun _ => True) where
  represented := valid.represented
  forkExists := valid.forkExists
  forkBeforeFreeze := by decide
  timeOrder := by decide
  recovery := valid.recovery
  choicesOpen := by simp [inlineTrace]
  preFreeze := valid.preFreeze
  foreign := by simp [inlineTrace]
  sameBid := by simp [inlineTrace]
  covered := fun _ _ _ _ => trivial

private theorem inlineInventory :
    Journal.InventoryRun inlineTrace.cut.inventory.pieces [] inlineTrace.entries
      inlineTrace.cut.inventory.pieces := .done

theorem inline_journal :
    let result := (step inlineTrace key constructed (recoverAt (deadline trace) true)).1
    result.neutral = RecoveryBoundary.initialNeutral
      (Journal.boundary inlineValid key inlineInventory) ∧
      result.freezeTime = some inlineTrace.freezeTime := by
  let calls := [recoverAt 1 false]
  have noCommit : NoRecovery inlineTrace key constructed calls :=
    .cons (by simp [committedRecovery, recoverAt]) (.nil _)
  have joined := journal_first_funding inlineValid separate inlineInventory ⟨7, 0⟩ trivial rfl
    calls ⟨rfl, rfl⟩ (recoverAt (deadline trace) true) ⟨deadline trace, 3, 1, 1⟩ rfl rfl
    ⟨_, rfl, rfl, rfl, by decide⟩ noCommit rfl
  exact ⟨joined.2.2.2.1, joined.2.2.2.2.2.2.2⟩

#print axioms early
#print axioms failed
#print axioms first
#print axioms later
#print axioms inline
#print axioms same_journal
#print axioms finalizer_guards
#print axioms finalizer_paths
#print axioms start_branch
#print axioms retimed_prefix
#print axioms inline_journal

end Inv12.FirstFunding.Examples
