-- Compiled in the namespace of the existing positive accounting fixture.
open Inv49.OpeningState

private def id := installation deployment invocation
private def childId (_ outcome : Nat) := outcome + 1
private def genesis := initial id
private def forkedGenesis := genesis.stamp 0 10
-- The funding mint history and both journal paths use this first split.
private def firstSplitRoute : Source.DeployEntry := .split
private def firstSplitReceipt := first.installation
private def installedChild :=
  forkedGenesis.install firstSplitReceipt.universeKey firstSplitReceipt.target
private def opening : State id := { installedChild with constructed := true }
private def vacantOpening : State id := { forkedGenesis with constructed := true }

private theorem genesisFork : Journal childId genesis forkedGenesis :=
  .nativeFork (u := 0) (wall := 10) (by decide) rfl

private theorem firstSplitWrite : Journal childId forkedGenesis installedChild :=
  .deployChild firstSplitRoute (parent := 0) (outcome := 0) (by decide) rfl (by decide)

theorem sharedFirstSplit :
    entries.head? = some (.install firstSplitRoute.fundingSite firstSplitReceipt) ∧
    firstSplitReceipt.universeKey = invocation.key.1 ∧
    firstSplitReceipt.target = invocation.child.installation.target ∧
    Journal childId forkedGenesis installedChild :=
  ⟨rfl, rfl, rfl, firstSplitWrite⟩

private theorem openingFacts : Opening invocation childId opening :=
  ⟨.seq genesisFork (.seq sharedFirstSplit.2.2.2 (.construct rfl)), rfl, rfl, rfl⟩

private theorem checks : Checks deployment invocation reporterEntry reporterExit reporterExit where
  funding :=
    ⟨installed, ⟨rfl, rfl, rfl, rfl, rfl⟩, rfl, rfl, by decide, by decide, by decide, by decide,
      by decide, allocated, Or.inl rfl, by decide, rfl, by decide, by decide, by decide⟩
  accounting := rfl
  reporter := rfl
  reporterClock := rfl
  protocol := rfl
  coordinatorProtocol := rfl
  registryRead := rfl
  nativeChild := by decide
  wallPositive := by decide
  registered := rfl
  ready := rfl
  nativeSubtraction := by decide
  intervening := unchanged _ _
  reporterReturn := rfl
  suffix := unchanged _ _


theorem publicApplication :
    opening.frozen invocation.key.1 = false ∧
    reporterExit.native.forkTime = 100 ∧ reporterExit.native.credit = 12 ∧
    reporterExit.rep.erc20.balanceOf 11 = 17 ∧ reporterExit.rep.theoretical = 26 := by
  obtain ⟨fresh, _, _, _, time, _, _, _, _, _, _, _, credit, _, _, payer, _, _, _, _, _, _,
    theoretical, _⟩ := successfulWrapperFromHistory openingFacts checks
  change reporterExit.rep.erc20.balanceOf 11 + 3 = 20 at payer
  exact ⟨fresh, time, credit, by omega, theoretical⟩

private def stamped := opening.stamp 1 100
private def otherChild := stamped.install 2 23
private def frozenChild := otherChild.freeze 1

private theorem interveningWrites : Journal childId stamped otherChild :=
  .seq (.reuseChild .split (parent := 0) (outcome := 0) (by decide))
    (.seq (.reuseChild .poolPreparation (parent := 0) (outcome := 0) (by decide))
      (.deployChild .prepareAndSplit (parent := 0) (outcome := 1) (by decide) rfl (by decide)))

private theorem freezeWrite : Journal childId stamped frozenChild :=
  .writeFreeze .freeze (u := 1) (read := 100) rfl rfl rfl (by decide) interveningWrites

theorem frozenChildAfterReuse :
    FrozenRequiresFork frozenChild ∧ frozenChild.forkTime 1 = 100 ∧
    frozenChild.tokenAt 2 = 23 ∧ frozenChild.frozen 2 = false := by
  have stamp : Journal childId opening stamped := .nativeFork (u := 1) (by decide) rfl
  have again : Journal childId frozenChild frozenChild := .reuseFreeze .freeze (u := 1) rfl rfl
  exact ⟨reachableFrozenRequiresFork (.seq openingFacts.history (.seq stamp (.seq freezeWrite again))),
    rfl, rfl, rfl⟩

theorem revertedEnclosingFrame :
    Reachable childId opening ∧ opening.forkTime 1 = 0 ∧ opening.frozen 1 = false ∧
    opening.tokenAt 2 = 0 := by
  have stamp : Journal childId opening stamped := .nativeFork (u := 1) (by decide) rfl
  exact ⟨.seq openingFacts.history (.revert (.seq stamp freezeWrite)), rfl, rfl, rfl⟩

private theorem vacantCannotJoin : ¬ Opening invocation childId vacantOpening :=
  fun facts => (openingToken facts checks).2 rfl

theorem absentInstallationCannotJoin :
    Reachable childId vacantOpening ∧ vacantOpening.constructed = true ∧
    vacantOpening.forkTime invocation.key.1 = 0 ∧
    vacantOpening.tokenAt invocation.key.1 = 0 ∧
    ¬ Opening invocation childId vacantOpening :=
  ⟨.seq genesisFork (.construct rfl), rfl, rfl, rfl, vacantCannotJoin⟩

theorem rolledBackInstallationCannotJoin :
    Journal childId forkedGenesis installedChild ∧
    installedChild.tokenAt invocation.key.1 = invocation.child.installation.target ∧
    Reachable childId vacantOpening ∧ vacantOpening.constructed = true ∧
    vacantOpening.forkTime invocation.key.1 = 0 ∧
    vacantOpening.tokenAt invocation.key.1 = 0 ∧
    ¬ Opening invocation childId vacantOpening :=
  ⟨firstSplitWrite, rfl, .seq genesisFork (.seq (.revert firstSplitWrite) (.construct rfl)),
    rfl, rfl, rfl, vacantCannotJoin⟩

theorem foreignForkDoesNotWitnessFreeze :
    opening.forkTime 0 ≠ 0 ∧
    ∀ final : State id, Journal childId opening final →
      ¬ (final.frozen 1 = true ∧ final.forkTime 1 = 0) :=
  ⟨by decide, fun _ continuation => noFrozenZeroContinuation openingFacts.history continuation 1⟩

end Inv49.ChildActivation.Examples
