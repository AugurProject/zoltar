import Source

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
open Inv39.Current Inv39.CommittedWrites Inv39.FactoryExecution
namespace Inv39.TokenLifetime

set_option maxHeartbeats 2000000
attribute [local irreducible] key target freshRun initializeRun constructedState model

private def owner : Nat := 8
private def parent : Nat := 3
private def outcome : Nat := 1
private def child := key parent outcome
private def live : Nat := 0x8ad26259ed3bdef5ce1973ff075a9b92dfe42086
private def accounts (a : Nat) : Prop := a = 7 ∨ a = 9
private def keys (k : Nat) : Prop := k = child

private def world : World :=
  ⟨applyWrites State.empty [(rowBase parent, 12), (snapshotSlot parent, 23), (countSlot, 4)],
    fun _ => State.empty⟩

private def selected := freshRun world owner parent outcome false
@[irreducible] private def installed := selected.getD world

private theorem targetIsLive : target owner child = live := by native_decide

private theorem capture {α : Type} (result : Option α) (fallback : α) (ok : result.isSome = true) :
    result = some (result.getD fallback) := by
  cases result <;> simp_all

private theorem didInstall : freshRun world owner parent outcome false = some installed := by
  unfold installed
  exact capture selected world (by native_decide)

private def clears (query : Nat) : Init.Edit × State → Bool
  | (.scalar slot _ _, _) => decide (Shared.norm slot ≠ Shared.norm query)
  | (.metadata slot _ bytes, prior) =>
      decide (Shared.norm slot ≠ Shared.norm query) &&
        (List.range (max (bytes.length + 1) (oldChunks prior slot))).all
          (fun i => decide (Shared.norm (storageBytesLongDataSlot slot i) ≠ Shared.norm query))

private theorem metadataClear (query : Nat)
    (check : (Init.separated.footprint (metadataReplay (constructedState owner child) child
      (repNumber world.factory) (InitializerCap.writtenName (repNumber world.factory))
      (InitializerCap.writtenSymbol (repNumber world.factory)))).all (clears query) = true) :
    Init.separated query (metadataReplay (constructedState owner child) child (repNumber world.factory)
      (InitializerCap.writtenName (repNumber world.factory))
      (InitializerCap.writtenSymbol (repNumber world.factory))) := by
  intro edit prior member
  have item := List.all_eq_true.mp check _ member
  cases edit with
  | scalar slot allowed value =>
    change Shared.norm slot ≠ Shared.norm query
    exact of_decide_eq_true item
  | metadata slot allowed bytes =>
    simp only [clears, Bool.and_eq_true] at item
    exact ⟨of_decide_eq_true item.1,
      fun i hi => of_decide_eq_true (List.all_eq_true.mp item.2 i (List.mem_range.mpr hi))⟩

private theorem constructClear : TokenFrame accounts constructorWrites := by
  have clear (q : Nat) (check : constructorWrites.all (fun e => decide (Shared.norm e.1 ≠ Shared.norm q)) = true) :
      Avoids constructorWrites q := fun e he => of_decide_eq_true (List.all_eq_true.mp check e he)
  refine ⟨clear _ (by native_decide), clear _ (by native_decide), ?_⟩
  rintro a (rfl | rfl) <;> exact clear _ (by native_decide)

private theorem separate : SlotSeparation accounts := by
  refine ⟨?_, ?_, ?_⟩
  · rintro a b (rfl | rfl) (rfl | rfl)
    · exact fun _ => rfl
    · exact fun eq => False.elim ((by native_decide : Shared.norm (balanceSlot 7) ≠ Shared.norm (balanceSlot 9)) eq)
    · exact fun eq => False.elim ((by native_decide : Shared.norm (balanceSlot 9) ≠ Shared.norm (balanceSlot 7)) eq)
    · exact fun _ => rfl
  · rintro a (rfl | rfl) <;> native_decide
  · rintro a (rfl | rfl) <;> native_decide

private def discard := encoded live .mint [9, 4]
private def issue := encoded live .mint [7, 7]
private def approve := encoded live .approve [9, 11]
private def send := encoded live .transfer [9, 2]
private def spend := encoded live .transferFrom [7, 9, 1]
private def retire := encoded live .burn [7, 1]
private def getter := encoded live .balanceOf [9]
private def reset := encoded live .initialize [1, 1, 5]
private def start := installed.accounts live

private def captureReturn (result : Option CallResult) : Option (State × List Source.Value) :=
  match result with
  | some (.returned post out) => some (post, out)
  | _ => none

private theorem actualReturn (result : Option CallResult)
    (ok : (captureReturn result).isSome = true) :
    result = some (.returned ((captureReturn result).getD (State.empty, [])).1
      ((captureReturn result).getD (State.empty, [])).2) := by
  cases result with
  | none => contradiction
  | some res => cases res <;> first | contradiction | rfl

private def discardedRun := publicResult owner discard .mint start
private def issuedRun := publicResult owner issue .mint start
private def discardedState := ((captureReturn discardedRun).getD (State.empty, [])).1
private def issuedState := ((captureReturn issuedRun).getD (State.empty, [])).1
private def approvedRun := publicResult 7 approve .approve issuedState
private def approvedState := ((captureReturn approvedRun).getD (State.empty, [])).1
private def sentRun := publicResult 7 send .transfer approvedState
private def sentState := ((captureReturn sentRun).getD (State.empty, [])).1
private def spentRun := publicResult 9 spend .transferFrom sentState
private def spentState := ((captureReturn spentRun).getD (State.empty, [])).1
private def retiredRun := publicResult owner retire .burn spentState
private def retiredState := ((captureReturn retiredRun).getD (State.empty, [])).1
private def getterRun := publicResult 7 getter .balanceOf retiredState
private def final := ((captureReturn getterRun).getD (State.empty, [])).1
private def resetReturn := captureReturn (publicResult owner reset .initialize start)
private def resetState := (resetReturn.getD (State.empty, [])).1

private def ownerWord (s : State) : Option Nat :=
  match s.immutable? "zoltar" with
  | some (.word address) => some address
  | _ => none

private theorem ownerWordSound {s : State} (read : ownerWord s = some owner) :
    s.immutable? "zoltar" = some (.word owner) := by
  unfold ownerWord at read
  split at read <;> simp_all

/-- The fixture observes checked results and reads their actual state. -/
private theorem executionObservations :
    (captureReturn discardedRun).isSome = true ∧
    (captureReturn issuedRun).isSome = true ∧
    (captureReturn approvedRun).isSome = true ∧
    ownerWord start = some owner ∧ ownerWord issuedState = some owner ∧
    resetReturn.isSome = true ∧ resetState.loadSlot theoretical.slot = 1 := by
  native_decide

private theorem startOwner : start.immutable? "zoltar" = some (.word owner) :=
  ownerWordSound executionObservations.2.2.2.1

private theorem mintOrigin (dst amount : Nat) :
    FactoryOrigin owner live owner start (encoded live .mint [dst, amount]) := by
  intro _
  exact ⟨installed, (· == owner), .inr (live, .mint, [dst, amount]), rfl, rfl⟩

private theorem discardRuns : SourceFrame accounts owner live owner start (.invoke discard true) discardedState := by
  refine .returnedCall (sel := .mint) rfl (by unfold Invocation.decodes; decide)
    (mintOrigin 9 4) rfl (by decide) startOwner (actualReturn discardedRun executionObservations.1)
    (.mint owner live 9 4 owner (by decide) (by decide) startOwner (by decide) (by decide))
    ?_ (by simp [PublicEntry.Separate])
  simp [PublicEntry.endpoints, accounts]

private theorem issueRuns : SourceFrame accounts owner live owner start (.invoke issue true) issuedState := by
  refine .returnedCall (sel := .mint) rfl (by unfold Invocation.decodes; decide)
    (mintOrigin 7 7) rfl (by decide) startOwner (actualReturn issuedRun executionObservations.2.1)
    (.mint owner live 7 7 owner (by decide) (by decide) startOwner (by decide) (by decide))
    ?_ (by simp [PublicEntry.Separate])
  simp [PublicEntry.endpoints, accounts]

private theorem approveRuns : SourceFrame accounts owner live 7 issuedState (.invoke approve true) approvedState := by
  refine .returnedCall (sel := .approve) rfl (by unfold Invocation.decodes; decide)
    (by intro eq; contradiction) rfl (by decide) (ownerWordSound executionObservations.2.2.2.2.1)
    (actualReturn approvedRun executionObservations.2.2.1) (.approve 7 live 9 11 (by decide) (by decide) (by decide))
    (by simp [PublicEntry.endpoints]) ?_
  refine ⟨?_, by native_decide, by native_decide⟩
  rintro a (rfl | rfl) <;> native_decide

theorem ownerInitializeCannotEnter :
    resetReturn.isSome = true ∧ resetState.loadSlot theoretical.slot = 1 ∧
    ¬ ∃ post, SourceFrame accounts owner live 7 start
      (.external owner (.invoke reset true) true) post := by
  have resetObserved := executionObservations.2.2.2.2.2
  refine ⟨resetObserved.1, resetObserved.2, ?_⟩
  rintro ⟨post, run⟩
  cases run with
  | returns _ child =>
    cases child with
    | returnedCall receiver decoded origin _ _ stored =>
      have sel := Invocation.resolved decoded
      have requested : resolve reset = some .initialize := by decide
      rw [requested] at sel
      cases sel
      exact ownerInitializerExcluded origin stored stored receiver decoded

private def returnedWord (result : Option CallResult) : Option Nat :=
  match result with
  | some (.returned _ [.word value]) => some value
  | _ => none

private theorem mixedObservations :
    (captureReturn sentRun).isSome = true ∧
    (captureReturn spentRun).isSome = true ∧
    (captureReturn getterRun).isSome = true ∧
    ownerWord approvedState = some owner ∧ ownerWord sentState = some owner ∧
    ownerWord spentState = some owner ∧
    sentState.loadSlot (Allowance.slot 7 9) < R ∧
    final.loadSlot circulating.slot = 6 ∧ final.loadSlot theoretical.slot = 22 ∧
    final.loadSlot (balanceSlot 7) = 3 ∧ final.loadSlot (balanceSlot 9) = 3 ∧
    final.loadSlot (allowanceSlot 7 9) = 10 ∧
    returnedWord getterRun = some 3 ∧
    (captureReturn retiredRun).isSome = true ∧ ownerWord retiredState = some owner := by
  native_decide

private theorem sendRuns : SourceFrame accounts owner live 7 approvedState (.invoke send true) sentState := by
  refine .returnedCall (sel := .transfer) rfl (by unfold Invocation.decodes; decide)
    (by intro eq; contradiction) rfl (by decide) (ownerWordSound mixedObservations.2.2.2.1)
    (actualReturn sentRun mixedObservations.1) (.transfer 7 live 9 2 (by decide) (by decide) (by decide))
    ?_ (by simp [PublicEntry.Separate])
  simp [PublicEntry.endpoints, accounts]

private theorem spendRuns : SourceFrame accounts owner live 9 sentState (.invoke spend true) spentState := by
  refine .returnedCall (sel := .transferFrom) rfl (by unfold Invocation.decodes; decide)
    (by intro eq; contradiction) rfl (by decide) (ownerWordSound mixedObservations.2.2.2.2.1)
    (actualReturn spentRun mixedObservations.2.1)
    (.transferFrom 9 live 7 9 1 (by decide) (by decide) (by decide) (by decide)
      mixedObservations.2.2.2.2.2.2.1) ?_ ?_
  · simp [PublicEntry.endpoints, accounts]
  · intro _
    refine ⟨?_, by native_decide, by native_decide⟩
    rintro a (rfl | rfl) <;> native_decide

private theorem retirementObservations :
    (captureReturn retiredRun).isSome = true ∧ ownerWord retiredState = some owner := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, retired, stored⟩ := mixedObservations
  exact ⟨retired, stored⟩

private theorem retirementRuns : SourceFrame accounts owner live owner spentState (.invoke retire true) retiredState := by
  have stored := ownerWordSound mixedObservations.2.2.2.2.2.1
  refine .returnedCall (sel := .burn) rfl (by unfold Invocation.decodes; decide) ?_ rfl (by decide) stored
    (actualReturn retiredRun retirementObservations.1)
    (.burn owner live 7 1 owner (by decide) (by decide) stored (by decide) (by decide))
    (by simp [PublicEntry.endpoints, accounts]) (by simp [PublicEntry.Separate])
  intro _
  exact ⟨installed.writeAccount live spentState, (· == owner), .inr (live, .burn, [7, 1]),
    by simp [World.writeAccount], rfl⟩

private theorem getterRuns : SourceFrame accounts owner live 7 retiredState (.invoke getter true) final := by
  exact .returnedCall (sel := .balanceOf) rfl (by unfold Invocation.decodes; decide)
    (by intro eq; contradiction) rfl (by decide) (ownerWordSound retirementObservations.2)
    (actualReturn getterRun mixedObservations.2.2.1)
    (.view (by decide)) (by simp [PublicEntry.endpoints]) (by simp [PublicEntry.Separate])

private def trace : Trace :=
  .sequence (.external 19 (.external owner (.invoke discard true) true) false)
    (.sequence (.external owner (.invoke issue true) true)
      (.sequence (.invoke approve true)
        (.sequence (.invoke send true) (.sequence (.external 9 (.invoke spend true) true)
          (.sequence (.external owner (.invoke retire true) true) (.invoke getter true))))))

private theorem traceRuns : SourceFrame accounts owner live 7 start trace final := by
  have distinct : owner ≠ live := by decide
  exact .sequence (.reverts (by decide) (.returns distinct discardRuns))
    (.sequence (.returns distinct issueRuns)
      (.sequence approveRuns
        (.sequence sendRuns
          (.sequence (.returns (by decide) spendRuns)
            (.sequence (.returns distinct retirementRuns) getterRuns)))))

theorem mixedCommittedLifetime :
    registered installed.factory child = live ∧
    start.loadSlot circulating.slot = 0 ∧ start.loadSlot theoretical.slot = 23 ∧
    trace.project.attemptedMints = [4, 7] ∧
    trace.project.committedCalls = [(some .mint, 7), (some .approve, 0), (some .transfer, 2),
      (some .transferFrom, 1), (some .burn, 1), (some .balanceOf, 0)] ∧
    (∀ entry ∈ trace.project.committedCalls, entry.1 ≠ some .initialize) ∧
    final.loadSlot circulating.slot = 6 ∧ final.loadSlot theoretical.slot = 22 ∧
    final.loadSlot theoretical.slot - final.loadSlot circulating.slot = 16 ∧
    final.loadSlot (allowanceSlot 7 9) = 10 ∧
    returnedWord getterRun = some 3 ∧
    ∃ b, Books accounts final b ∧ balance 7 b = 3 ∧ balance 9 b = 3 := by
  have selectedRun : SourceFrame accounts owner (target owner child) 7
      (installed.accounts (target owner child)) trace final := by
    rw [targetIsLive]
    exact traceRuns
  have code (k : Nat) (hk : keys k) (present : registered world.factory k ≠ 0) :
      (registered world.factory k == owner) = true := by
    change k = child at hk
    subst k
    exact False.elim (present (by native_decide))
  have clear : RegistryFrame keys (sideWrites world.factory owner parent outcome) := by
    have checked : (sideWrites world.factory owner parent outcome).all
        (fun e => decide (Shared.norm e.1 ≠ Shared.norm (registrySlot child))) = true := by native_decide
    intro k hk e he
    change k = child at hk
    subst k
    exact of_decide_eq_true (List.all_eq_true.mp checked _ he)
  have metadata : InitializerCap.MetadataSeparated accounts (constructedState owner child)
      child (repNumber world.factory) := by
    refine ⟨metadataClear _ (by native_decide), ?_⟩
    rintro a (rfl | rfl) <;> exact metadataClear _ (by native_decide)
  have result := sourceLifetime .splitIteration didInstall (by decide) (by native_decide)
    (by native_decide) (show keys child from rfl) (· == owner) (by decide) (by native_decide)
    code rfl constructClear metadata clear (by native_decide) (by native_decide) separate selectedRun
  have cap : snapshot world.factory parent = 23 := by native_decide
  dsimp only at result
  rw [show target owner (key parent outcome) = live from targetIsLive, cap] at result
  obtain ⟨registeredLive, _, zero, ceiling, _, noReset, b, books, _, _, headroom, _⟩ := result
  have calls : trace.project.committedCalls = [(some .mint, 7), (some .approve, 0), (some .transfer, 2),
      (some .transferFrom, 1), (some .burn, 1), (some .balanceOf, 0)] := by decide
  rw [calls] at headroom
  obtain ⟨_, _, _, _, _, _, _, issued, finalCap, sourceBalance, destinationBalance, allowance, read, _, _⟩ :=
    mixedObservations
  exact ⟨registeredLive, zero, ceiling, by decide, calls, noReset, issued, finalCap,
    headroom, allowance, read, b, books,
    (books.balances 7 (.inl rfl)).symm.trans sourceBalance,
    (books.balances 9 (.inr rfl)).symm.trans destinationBalance⟩

end Inv39.TokenLifetime
