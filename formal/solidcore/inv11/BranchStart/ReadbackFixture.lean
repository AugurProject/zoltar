-- Appended to the pinned CommittedAllocation fixture module by replay.py.
namespace Inv12.CommittedAllocation.Fixtures

open Inv11.BranchStart
open Inv11
open ChoiceWrites (input)

set_option maxRecDepth 8192
set_option maxHeartbeats 12000000

private def request : ChildSlots.Request := ⟨source, 6⟩
private def firstEntries : List Journal.Entry := sharedEntries.take 3

private theorem firstStream : Stream cut clearing start firstEntries one := by
  refine Stream.frame _ trivial ?_
  apply Stream.move (pending := afterWin) win
    ⟨⟨rfl, by decide⟩, rfl, by decide, rfl, rfl, rfl, rfl⟩ winRead delivery
    (by simp [start]) List.mem_cons_self (by simp [start]) rfl
  refine Stream.choose (s := ready) (ledger := storage true) (coordinator := one.coordinator) call rfl ownerOnePiece
    (by decide) (fun _ _ => rfl) rfl
    (accept := Inv12.CommittedAllocation.Fixtures.receipt (input call cut.source 10000 cut.seals)) (target := 10000) ?_
    (by unfold SourceGuard.choose; decide) (.done _)
  simp only [one, afterChoice, inputOne, keyA]
  rfl

open SolidCore.Solidity.Source (keccakWord wordToBytesBE)

private theorem requestKey : ChildSlots.nativeKey request =
    439890403334626593680959248503534780491405226310252005371418152623251364344 := keyA

private theorem forkHash : keccakWord (wordToBytesBE 32 source ++ wordToBytesBE 32 forkBase) =
    26494853523222223181306958614929728683222599574867504044544491204921596532163 := by
  decide +kernel

private theorem branchHash : keccakWord (
    wordToBytesBE 32 439890403334626593680959248503534780491405226310252005371418152623251364344
    ++ wordToBytesBE 32 branchBase) =
    59322272461553910359292181718053492281590361041316114392717872983078713858984 := by
  decide +kernel

private theorem chosenAddress : chosenSlot request =
    59322272461553910359292181718053492281590361041316114392717872983078713858987 := by
  rw [chosenSlot, slot, requestKey, branchHash]
  decide

private theorem cashAddress : cashSlot request =
    59322272461553910359292181718053492281590361041316114392717872983078713858988 := by
  rw [cashSlot, slot, requestKey, branchHash]
  decide

private theorem forkCashAddress : frozenCashSlot request =
    26494853523222223181306958614929728683222599574867504044544491204921596532165 := by
  change slot source forkBase cashOffset = _
  rw [slot, forkHash]
  decide

private theorem forkKAddress : frozenKSlot request =
    26494853523222223181306958614929728683222599574867504044544491204921596532164 := by
  change slot source forkBase commitmentOffset = _
  rw [slot, forkHash]
  decide

private theorem forkFlagsAddress : frozenFlagSlot request =
    26494853523222223181306958614929728683222599574867504044544491204921596532170 := by
  change slot source forkBase frozenOffset = _
  rw [slot, forkHash]
  decide

private theorem branchFlagsAddress : branchFlagsSlot request =
    59322272461553910359292181718053492281590361041316114392717872983078713858989 := by
  rw [branchFlagsSlot, slot, requestKey, branchHash]
  decide

private theorem branchParentAddress : branchParentSlot request =
    59322272461553910359292181718053492281590361041316114392717872983078713858984 := by
  rw [branchParentSlot, slot, requestKey, branchHash]
  decide

attribute [local simp] chosenAddress cashAddress forkCashAddress forkKAddress forkFlagsAddress
  branchFlagsAddress branchParentAddress

private def prepareWrites : List Store :=
  [(branchParentSlot request, source), (branchFlagsSlot request, 1 + 9 * 256^23)]

private def startPrefix : List Store := [(0, 1)]
private def startSuffix : List Store :=
  [(frozenFlagSlot request, 1 + 256^2),
   (branchFlagsSlot request, 1 + 256 + 100 * 256^3 + 9 * 256^23)]

private def frozenWords := packedFreeze cut request []
private def firstWords := updateChoice request 4 (stores frozenWords prepareWrites)
private def secondWords := updateChoice request 8 firstWords

private theorem prepareFrame : Frames prepareWrites (trackedSlots request) := by
  intro effect member
  simp only [prepareWrites, List.mem_cons, List.not_mem_nil, or_false] at member
  rcases member with rfl | rfl <;> simp [trackedSlots]

private theorem prefixFrame : Frames startPrefix [cashSlot request] := by
  intro effect member
  simp only [startPrefix, List.mem_cons, List.not_mem_nil, or_false] at member
  subst effect
  simp

private theorem suffixFrame : Frames startSuffix [cashSlot request] := by
  intro effect member
  simp only [startSuffix, List.mem_cons, List.not_mem_nil, or_false] at member
  rcases member with rfl | rfl <;> simp

private theorem packedFirst :
    PackedRun request frozenWords (slots cut firstEntries) firstWords := by
  refine .skip (effects := []) (by exact id) (by simp [Frames]) ?_
  refine .skip (effects := []) (by exact id) (by simp [Frames]) ?_
  exact .choose (before := prepareWrites) (after := []) (source := source) (choice := call.read.record) rfl
    prepareFrame (by simp [Frames]) (.done _)

private theorem packedSecond :
    PackedRun request frozenWords (slots cut sharedEntries) secondWords := by
  refine .skip (effects := []) (by exact id) (by simp [Frames]) ?_
  refine .skip (effects := []) (by exact id) (by simp [Frames]) ?_
  refine .choose (before := prepareWrites) (after := []) (source := source) (choice := call.read.record) rfl
    prepareFrame (by simp [Frames]) ?_
  exact .choose (before := []) (after := []) (source := source) (choice := chooseTwo.read.record) rfl
    (by simp [Frames]) (by simp [Frames]) (.done _)

private theorem firstStart :
    startBranch request firstWords startPrefix startSuffix (SourceGuard.deadline sourceFork)
      (SourceGuard.deadline sourceFork) = some (ChildSlots.nativeKey request, 1) := by
  simp only [startBranch, firstWords, frozenWords, packedFreeze, firstFreeze, updateChoice,
    prepareWrites, startPrefix, startSuffix, Inv11.BranchStart.receipt, chosenAddress, cashAddress, forkCashAddress,
    forkKAddress, forkFlagsAddress, branchFlagsAddress, branchParentAddress, requestKey]
  decide

private theorem secondStart :
    startBranch request secondWords startPrefix startSuffix (SourceGuard.deadline sourceFork)
      (SourceGuard.deadline sourceFork) = some (ChildSlots.nativeKey request, 3) := by
  simp only [startBranch, secondWords, firstWords, frozenWords, packedFreeze, firstFreeze, updateChoice,
    prepareWrites, startPrefix, startSuffix, Inv11.BranchStart.receipt, chosenAddress, cashAddress, forkCashAddress,
    forkKAddress, forkFlagsAddress, branchFlagsAddress, branchParentAddress, requestKey]
  decide

private theorem parentKeyForFixture : ChildSlots.nativeKey parent = source := by
  decide +kernel

private theorem prefixKeys (second : Bool) : JournalKeys.check ChildSlots.nativeKey
    ((prior ++ slots cut (if second then sharedEntries else firstEntries)) ++
      [.query ⟨request, if second then 3 else 1⟩]) = true := by
  cases second
  · change (let rows := [(ChildSlots.nativeKey parent, 0), (ChildSlots.nativeKey parent, 0),
      (ChildSlots.nativeKey request, source), (ChildSlots.nativeKey request, source)]
      rows.all fun a => rows.all fun b => a.1 != b.1 || a.2 == b.2) = true
    rw [parentKeyForFixture, requestKey]
    decide
  · change (let rows := [(ChildSlots.nativeKey parent, 0), (ChildSlots.nativeKey parent, 0),
      (ChildSlots.nativeKey request, source), (ChildSlots.nativeKey request, source), (ChildSlots.nativeKey request, source)]
      rows.all fun a => rows.all fun b => a.1 != b.1 || a.2 == b.2) = true
    rw [parentKeyForFixture, requestKey]
    decide

private theorem fixtureRun (second : Bool) :
    StartCut cut clearing prior (if second then sharedEntries else firstEntries) start
      (if second then two else one) request (ChildSlots.nativeKey request, if second then 3 else 1) := by
  refine ⟨atCut, ?_, rfl, ?_, ?_⟩
  · cases second
    · exact firstStream
    · exact suffix (.done two)
  · exact prefixKeys second
  · refine ⟨[], (if second then secondWords else firstWords), startPrefix, startSuffix,
      SourceGuard.deadline sourceFork, by simp [distinct, trackedSlots], by simp [trackedSlots], by simp [Frames],
      ?_, prefixFrame, suffixFrame, by simp, ?_, ?_⟩
    · cases second
      · exact packedFirst
      · exact packedSecond
    · cases second <;> decide
    · cases second
      · exact firstStart
      · exact secondStart

-- Two alternative start cuts at the same deadline. The second includes one
-- additional committed export to the same native branch before that deadline.
theorem twoPrefixReadback :
    let deadline := SourceGuard.deadline sourceFork
    startBranch request firstWords startPrefix startSuffix deadline deadline =
      some (ChildSlots.nativeKey request, 1) ∧
    startBranch request secondWords startPrefix startSuffix deadline deadline =
      some (ChildSlots.nativeKey request, 3) ∧
    (1 : Nat) = cut.reads.coordinatorCash * (one.coordinator.counters (ChildSlots.nativeKey request)).commitment /
      cut.reads.coordinatorK ∧
    (3 : Nat) = cut.reads.coordinatorCash * (two.coordinator.counters (ChildSlots.nativeKey request)).commitment /
      cut.reads.coordinatorK := by
  have oneRead := (readback (fixtureRun false) (by decide)).1
  have twoRead := (readback (fixtureRun true) (by decide)).1
  exact ⟨firstStart, secondStart, congrArg Prod.snd oneRead, congrArg Prod.snd twoRead⟩

-- The terminal call prepares this untouched child and reads its zero gross cash.
theorem untouchedReadback :
    startBranch request frozenWords prepareWrites startSuffix (SourceGuard.deadline sourceFork)
      (SourceGuard.deadline sourceFork) = some (ChildSlots.nativeKey request, 0) ∧
    (0 : Nat) = cut.reads.coordinatorCash * (start.coordinator.counters (ChildSlots.nativeKey request)).commitment /
      cut.reads.coordinatorK := by
  have ran : startBranch request frozenWords prepareWrites startSuffix (SourceGuard.deadline sourceFork)
      (SourceGuard.deadline sourceFork) = some (ChildSlots.nativeKey request, 0) := by
    simp only [startBranch, frozenWords, packedFreeze, firstFreeze, prepareWrites, startSuffix,
      Inv11.BranchStart.receipt, cashAddress, forkCashAddress, forkKAddress,
      forkFlagsAddress, branchFlagsAddress, branchParentAddress, requestKey]
    decide
  have run : StartCut cut clearing prior [] start start request (ChildSlots.nativeKey request, 0) := by
    refine ⟨atCut, .done _, rfl, ?_, [], frozenWords, prepareWrites, startSuffix,
      SourceGuard.deadline sourceFork, by simp [distinct, trackedSlots], by simp [trackedSlots],
      by simp [Frames], .done _, ?_, suffixFrame, by simp, by decide, ran⟩
    · change (let rows := [(ChildSlots.nativeKey parent, 0), (ChildSlots.nativeKey parent, 0),
        (ChildSlots.nativeKey request, source)]
        rows.all fun a => rows.all fun b => a.1 != b.1 || a.2 == b.2) = true
      rw [parentKeyForFixture, requestKey]
      decide
    · intro effect member
      simp only [prepareWrites, List.mem_cons, List.not_mem_nil, or_false] at member
      rcases member with rfl | rfl <;> simp
  exact ⟨ran, congrArg Prod.snd (readback run (by decide)).1⟩

#print axioms untouchedReadback
#print axioms twoPrefixReadback

end Inv12.CommittedAllocation.Fixtures
