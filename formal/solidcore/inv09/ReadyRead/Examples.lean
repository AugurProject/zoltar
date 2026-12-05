import ReadyRead

namespace Inv09.ReadyRead.Examples

open PositionStorage ServiceFrame Service

private def x (target : Nat) : Leaf := ⟨7, 10, 12, target⟩
private def y : Leaf := ⟨9, 20, 8, 3⟩

private def leafWords (entry : Leaf) (offset : Nat) : Nat :=
  if offset = Source.commitmentOffset then entry.commitment
  else if offset = Source.retainedCommitmentOffset then entry.retainedCommitment
  else if offset = Source.priceOffset ∨ offset = Source.maximumPriceOffset then entry.price
  else 0

private def detached : NodeWords := fun key offset =>
  if key = 7 then leafWords (x 5) offset else leafWords y offset

private def active : NodeWords := fun key offset =>
  if key = 7 then leafWords (x 0) offset else leafWords y offset

private def repaired : NodeWords := fun key offset =>
  if key ≠ 11 then detached key offset
  else if offset = Source.leftOffset then 7
  else if offset = Source.rightOffset then 9
  else if offset = Source.commitmentOffset then 20
  else if offset = Source.retainedCommitmentOffset then 8
  else if offset = Source.priceOffset then 10
  else if offset = Source.maximumPriceOffset then 20
  else 0

private theorem payloadHistory : History detached [(7, .leaf (x 5)), (9, .leaf y)] := by
  have first : History active [(7, .leaf (x 0))] :=
    .step (.empty active) (.refl []) (.create (x := x 0) ⟨by decide, rfl, rfl, rfl, rfl, rfl, rfl⟩)
      (by simp) (.refl _)
  have both : History active [(7, .leaf (x 0)), (9, .leaf y)] :=
    .step (before := []) (untouched := [(7, .leaf (x 0))])
      first (.refl _) (.create (x := y) ⟨by decide, rfl, rfl, rfl, rfl, rfl, rfl⟩)
      (by
        intro root h
        simp at h
        subst root
        exact ⟨⟨rfl, rfl, rfl, rfl, fun _ => rfl⟩, trivial⟩)
      (List.Perm.swap _ _ [])
  refine .step (before := [(7, .leaf (x 0))]) (after := [(7, .leaf (x 5))]) (untouched := [(9, .leaf y)])
    both (.refl _) (.payload (x := x 0) (y := x 5) rfl rfl rfl ⟨by decide, rfl, rfl, rfl, rfl, rfl, rfl⟩)
    ?_ (.refl _)
  intro root h
  simp at h
  subst root
  exact ⟨⟨rfl, rfl, rfl, rfl, fun mode => by cases mode <;> rfl⟩, trivial⟩

private theorem repairedHistory : History repaired [(11, .branch (.leaf (x 5)) (.leaf y))] := by
  have refresh : Refresh repaired 11 7 9 :=
    ⟨by decide, rfl, rfl, rfl, rfl, fun mode => by cases mode <;> decide⟩
  have left : Framed detached repaired 7 (.leaf (x 5)) :=
    ⟨⟨rfl, rfl, rfl, rfl, fun _ => rfl⟩, trivial⟩
  have right : Framed detached repaired 9 (.leaf y) :=
    ⟨⟨rfl, rfl, rfl, rfl, fun _ => rfl⟩, trivial⟩
  exact .step (untouched := []) payloadHistory (.refl _) (.refresh left right refresh)
    (by simp) (.refl _)

/-- At the selected leaf's exact threshold the repaired root supplies both
full and retained reads. Just above it the cursor follows the right child. -/
theorem repaired_readback :
    Represents repaired 11 (.branch (.leaf (x 5)) (.leaf y)) ∧
    cursorQuery repaired 10 false 2 11 0 = some 20 ∧
    cursorQuery repaired 10 true 2 11 0 = some 8 ∧
    cursorQuery repaired 11 true 2 11 0 = some 3 :=
  ⟨repairedHistory.certified (11, .branch (.leaf (x 5)) (.leaf y)) (by simp),
    by decide, by decide, by decide⟩

/-- Order 7 visits buckets 6 and 4. Spare exactly covers the earlier
reservation and the healthy selected leaf's 12 - 5 reduction. -/
theorem exact_threshold :
    queuedAhead 7 (fun n => if n = 6 then 1 else if n = 4 then 2 else 0) 3 = some 3 ∧
    Word.sub 12 5 = some 7 ∧
    spare 20 10 = 10 ∧
    previewStatus false 1 12 20 10 3 10 10 7 = .ready ∧
    previewStatus false 1 12 20 11 3 10 10 7 = .insufficientSpare ∧
    previewStatus false 1 12 8 5 3 10 11 7 = .ready := by
  decide

-- Public ID 70 and node key 7 are deliberately distinct.
private def initial : Store := fun address =>
  if address = .position 70 Layout.binding then 7
  else if address = .node 7 Layout.commitment then 12
  else if address = reservedSlot 7 then 19
  else 0

private def noSide : SideWrites key := ⟨[], by simp⟩

private def pointWrite (id value : Nat) : SideWrites key :=
  ⟨[(reservedSlot id, value)], by
    intro w hw
    have same := List.mem_singleton.mp hw
    subst w
    trivial⟩

private def queued : Store :=
  request initial 70 5 noSide noSide
    (requestSync initial 70 5 7 noSide noSide (pointWrite 70 2) [(6, 8)])

private def wrongInstall : Store :=
  applyWrites queuedBeforeSync (syncWrites queuedBeforeSync 7 7 [(6, 8)])
where
  queuedBeforeSync := requestEntry initial 70 5 noSide noSide (pointWrite 70 2)

theorem install_readback :
    reservation queued 70 = 7 ∧
    reservation queued 7 = 19 ∧
    queued (bucketSlot 6) = 8 ∧
    reservation wrongInstall 70 = 2 ∧
    reservation (write queued (reservedSlot 70, 9)) 70 = 9 := by
  decide

theorem clear_readback :
    let s := queued
    let interim := partialRetire s 70 noSide noSide (pointWrite 7 11) [(6, 1)]
    reservation (fullRetire s 70 noSide noSide (pointWrite 7 11) [(6, 1)]) 70 = 0 ∧
    reservation (replace interim 70 18 noSide noSide (pointWrite 7 13)) 70 = 0 ∧
    reservation (replace interim 70 18 noSide noSide (pointWrite 7 13)) 7 = 13 ∧
    interim (bucketSlot 6) = 1 ∧
    reservation (applyWrites s (syncWrites s 7 0 [(6, 1)])) 70 = 7 ∧
    reservation (fullRetire s 70 noSide noSide (pointWrite 70 9) [(6, 1)]) 70 = 9 ∧
    reservation (replace interim 70 18 noSide noSide (pointWrite 70 9)) 70 = 9 ∧
    ¬ PreservesReservation 70 (pointWrite (key := 7) 70 9).val := by
  dsimp only
  refine ⟨by decide, by decide, by decide, by decide, by decide, by decide, by decide, ?_⟩
  intro frame
  exact frame (reservedSlot 70, 9) (by simp [pointWrite]) rfl

-- Insertion has already installed the target, so sync must leave the bucket alone.
example :
    let insert := pointWrite (key := nodeOf initial 70) 70 7
    let post := request initial 70 5 noSide noSide
      (requestSync initial 70 5 7 noSide noSide insert [(6, 8)])
    reservation post 70 = 7 ∧ post (bucketSlot 6) = 0 := by decide

-- Detach has already cleared the point. Both completion branches skip the bucket update.
example :
    let detach := pointWrite (key := nodeOf queued 70) 70 0
    let full := fullRetire queued 70 noSide detach noSide [(6, 1)]
    let partialState := partialRetire queued 70 noSide detach noSide [(6, 1)]
    full (bucketSlot 6) = 8 ∧ partialState (bucketSlot 6) = 8 := by decide

theorem unchanged_sync :
    syncWrites queued 70 7 [(6, 9)] = [] := by
  decide

end Inv09.ReadyRead.Examples
