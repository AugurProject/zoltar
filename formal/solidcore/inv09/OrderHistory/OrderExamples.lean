import OrderHistory

namespace Inv09.OrderHistory.Examples

open PositionStorage ReadyRead ReservationHistory

private def empty : Store := fun _ => 0
private def zero : Points := fun _ => 0
private def low := capacity - 3
private def high := capacity - 2
private def lowWrites : BucketUpdates := [(low, 7), (high, 7), (capacity, 7)]
private def sourceHighWrites : BucketUpdates := [(high, 18), (capacity, 18)]
private def childHighWrites : BucketUpdates := [(high, 11), (capacity, 11)]
private def childLowWrites : BucketUpdates := [(low, 7), (high, 18), (capacity, 18)]

private theorem emptyHistory : History empty zero :=
  .fresh (fun _ => rfl) (fun _ => rfl) (fun _ => rfl)

private def lowAssigned := assign empty 1 low
private def lowStore := sync lowAssigned 1 7 lowWrites
private def highAssigned := assign lowStore 2 high
private def sourceStore := sync highAssigned 2 11 sourceHighWrites

private theorem sourceHistory : History sourceStore
    (updated highAssigned (updated lowAssigned zero 1 7) 2 11) := by
  have lowAssignedHistory : History lowAssigned zero :=
    emptyHistory.assign ⟨by decide, by decide, rfl, fun _ => show 0 ≠ low by decide⟩
  have lowHistory : History lowStore (updated lowAssigned zero 1 7) :=
    lowAssignedHistory.sync (.changed (by decide) (by decide) (by decide)
      (.step (by decide) (by decide) (by decide)
        (.step (by decide) (by decide) (by decide)
          (.step (by decide) (by decide) (by decide) (.stop (by decide))))))
  have highAssignedHistory : History highAssigned (updated lowAssigned zero 1 7) := by
    refine lowHistory.assign ⟨by decide, by decide, by decide, ?_⟩
    intro other
    unfold lowStore lowAssigned
    rw [sync_order, assign_order]
    split
    · decide
    · exact (by decide : 0 ≠ high)
  exact highAssignedHistory.sync (.changed (by decide) (by decide) (by decide)
    (.step (by decide) (by decide) (by decide)
      (.step (by decide) (by decide) (by decide) (.stop (by decide)))))

private def source : Source :=
  ⟨sourceStore, _, sourceHistory.represented, id, fun _ _ _ eq => eq⟩

private def highExport : QueuedExport source 2 :=
  ⟨20, 15, 4, 1, by decide, .inl rfl, by decide, by decide, by decide⟩

private def lowExport : QueuedExport source 1 :=
  ⟨12, 10, 3, 2, by decide, .inr rfl, by decide, by decide, by decide⟩

private def childHigh := assign empty 41 high
private def childOne := sync childHigh 41 11 childHighWrites
private def childLow := assign childOne 42 low
private def childTwo := sync childLow 42 7 childLowWrites
private def childPoints := updated childLow (updated childHigh zero 41 11) 42 7

private theorem one : OpenHistory source [2] childOne high (updated childHigh zero 41 11) := by
  have started : OpenHistory source [] empty 0 zero :=
    .fresh (fun _ => rfl) (fun _ => rfl) (fun _ => rfl)
  exact started.queuedChoice (by decide) highExport rfl
    (.changed (by decide) (by decide) (by decide)
      (.step (by decide) (by decide) (by decide)
        (.step (by decide) (by decide) (by decide) (.stop (by decide)))))

example : Assignment childOne 42 low :=
  one.import_assignment (by decide) lowExport (by decide)

example : ∀ id, order childOne id ≠ low := one.unused (by decide) lowExport

private theorem two : OpenHistory source [1, 2] childTwo high childPoints :=
  one.queuedChoice (by decide) lowExport (by decide)
    (.changed (by decide) (by decide) (by decide)
      (.step (by decide) (by decide) (by decide)
        (.step (by decide) (by decide) (by decide)
          (.step (by decide) (by decide) (by decide) (.stop (by decide))))))

private theorem ordinary : SealedHistory source (assign childTwo 43 (high + 1)) (high + 1) childPoints :=
  (SealedHistory.sealed two ⟨fun _ => rfl, fun _ => rfl, fun _ => rfl⟩).next (by decide) (by decide)

private def ordinaryStore := assign childTwo 43 (high + 1)

example : order ordinaryStore 41 = high ∧ order ordinaryStore 42 = low ∧
    order ordinaryStore 43 = high + 1 :=
  ⟨by decide, by decide, by decide⟩

example : reservation ordinaryStore 41 = 11 ∧ reservation ordinaryStore 42 = 7 :=
  ⟨by decide, by decide⟩

-- The sealed history supplies an executable prefix read at the new order.
example : ∃ value, queuedAhead (order ordinaryStore 43) (bucket ordinaryStore) 65 = some value ∧
    (value : Int) = pointPrefix childPoints (order ordinaryStore 43 - 1) := by
  obtain ⟨value, read⟩ := ahead_executes (id := 43) ordinary.committed.1 (by decide)
  exact ⟨value, read, ordinary.ahead read⟩

-- Carrying an order in a payload alone would not ensure arbitrary reuse is fresh.
example : ¬ Assignment childOne 42 high := fun h => h.unused 41 (by decide)

end Inv09.OrderHistory.Examples
