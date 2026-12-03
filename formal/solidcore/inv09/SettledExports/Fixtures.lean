import SettledExports

namespace Inv09.SettledExports.Fixtures

open PositionStorage (Store)
open ReadyRead ReservationHistory OrderHistory
open Inv12.ExportInventory (ChoiceCall)
open Inv12.PendingHistory (Scope Clearing FirstClaim update)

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


private def physical (merged : Bool) : Physical where
  slot owner := if owner = 1 ∨ owner = 2 then owner else 0
  node := id
  leaf n := if n = 1 then ⟨if merged then 16 else 12, if merged then 12 else 10, false, false⟩
    else if n = 2 then ⟨20, 15, false, false⟩ else if n = 99 ∧ !merged then ⟨4, 2, false, false⟩ else ⟨0, 0, false, false⟩
  batch id := if id = 1 then 2 else if id = 2 then 1 else 0
  remaining id := if id = 1 then (if merged then 5 else 3) else if id = 2 then 4 else 0
  order id := if id = 1 then low else if id = 2 then high else 0
  currentBatch := 1

private def cut : Cut (physical false) where
  store := sourceStore
  points := _
  represented := sourceHistory.represented
  distinct := by
    intro a b live same
    by_cases ha : a = 1 ∨ a = 2 <;> by_cases hb : b = 1 ∨ b = 2 <;>
      simp [physical, ha, hb] at live same ⊢ <;> omega
  accounting := by
    intro owner r read
    by_cases one : owner = 1
    · subst owner
      have eq : r = ⟨1, low, 7⟩ := Option.some.inj read.symm
      subst r
      decide
    by_cases two : owner = 2
    · subst owner
      have eq : r = ⟨2, high, 11⟩ := Option.some.inj read.symm
      subst r
      decide
    simp [observe, physical, one, two, request] at read

private def highCall : ChoiceCall (physical false) where
  owner := 2
  outcome := 6
  adapter := 99
  pending := 0
  frozen := true
  exported := false
  recorded := false
  claimCommitment := 15
  settledSlot := 2
  returned := ⟨20, 15, 1, 4, high⟩
  frozenOk := rfl
  freshExport := rfl
  pendingOk := rfl
  ordinaryOwner := by decide
  freshChoice := rfl
  claimRead := fun _ => rfl
  settledRead := rfl
  payloadRead := rfl
  coordinatorRep := by decide
  importCommitment := by decide

private def lowCall : ChoiceCall (physical true) where
  owner := 1
  outcome := 6
  adapter := 99
  pending := 0
  frozen := true
  exported := false
  recorded := false
  claimCommitment := 12
  settledSlot := 1
  returned := ⟨16, 12, 2, 5, low⟩
  frozenOk := rfl
  freshExport := rfl
  pendingOk := rfl
  ordinaryOwner := by decide
  freshChoice := rfl
  claimRead := fun _ => rfl
  settledRead := rfl
  payloadRead := rfl
  coordinatorRep := by decide
  importCommitment := by decide

private theorem moved : ShareMove (physical false) (physical true) 1 99 1 4 2 where
  separate := by decide
  receiverNonzero := by decide
  cohortBefore := rfl
  cohortAfter := rfl
  slots := by
    funext owner
    by_cases same : owner = 1 <;> simp [same, update, physical]
  untouched := by
    intro id other cohort
    simp [Inv12.ExportInventory.Storage.accountOf, physical, other, cohort]
  branch := .inr ⟨rfl, rfl⟩

private def scope : Scope := ⟨100, 101, 102⟩

private def book : ClaimOrder.Snapshot := .bid .empty .empty 1 1 false 0 0
private def reads : Delivery.Reads :=
  ⟨[], fun owner => ⟨(physical false).slot owner, 0, 0⟩, 99, ClaimOrder.project 1 book, fun _ => False, 0, 0, fun _ => 0⟩

private def win : Inv12.Journal.Win where
  bid := 1
  reads := reads
  book := book
  receipt := ⟨[], 1, (ClaimOrder.removeFees (ClaimOrder.effective reads.order) []).1⟩
  after := ClaimOrder.winnerState reads.order []
  cut := 1
  bookRead := rfl
  backing := ⟨1, 4, 2, 4, 2, 12, 10, 0, 0, 16⟩
  position := (physical false).deliveryPosition
  committed := .winner rfl (by simp [reads, Delivery.Reads.order]) (by decide)
  wellFormed := by
    simp [Inv22.WellFormed, Delivery.Reads.cohort, reads, book, ClaimOrder.project,
      ClaimOrder.rawWeight, ClaimOrder.accepted, Inv61.FeeInvariant, Inv61.weight]
  lots := rfl
  rep := rfl
  commitment := rfl
  retirement := by unfold Delivery.retirementCovered; decide

private def clearing : Clearing scope :=
  ⟨fun id => if id = 1 then 1 else 0, fun id => if id = 1 then some win.piece else none⟩

private def registered : Inv12.PendingHistory.Storage scope :=
  ⟨1, fun id => if id = 1 then some 1 else none, fun owner => if owner = 1 then 1 else 0, fun _ => false⟩

private def claimed : Inv12.PendingHistory.Storage scope :=
  ⟨1, registered.bidder, fun _ => 0, fun id => id == 1⟩

private theorem firstClaim : FirstClaim registered claimed 1 1 where
  ownerRead := rfl
  nonzeroOwner := by decide
  clear := rfl
  positiveCounter := by decide
  bookFrame := rfl
  countFrame := rfl
  counterWrite := by funext owner; by_cases eq : owner = 1 <;> simp [claimed, registered, update, eq]
  bitWrite := by funext id; by_cases eq : id = 1 <;> simp [claimed, registered, update, eq]

private theorem settled : Settlement (physical false) (physical false) 1 :=
  ⟨fun _ => rfl, by funext owner; by_cases eq : owner = 1 <;> simp [update, eq, Inv12.ExportInventory.Storage.key, physical, Inv12.ExportInventory.Storage.accountOf]⟩

private theorem deliveredMove : Inv12.ExportInventory.Move (physical false) (physical true) win where
  slot := rfl
  leaf := rfl
  write := rfl
  frame := by
    intro owner other
    change owner ≠ 1 at other
    by_cases two : owner = 2 <;> simp [Inv12.ExportInventory.Storage.k, physical, other, two]
    rfl

private theorem suffix : Suffix clearing (physical false) registered (physical true) claimed :=
  (Suffix.start.step
    (.win (id := 1) (filled := 1) win firstClaim
      ⟨rfl, rfl, rfl, by decide, rfl, rfl⟩ deliveredMove settled moved)).step
    (.duplicate (id := 1) (owner := 1) ⟨rfl, by decide⟩ rfl)

private theorem pendingHistory : Inv12.PendingHistory.History clearing claimed [(1, 1)] [win] := by
  have registeredHistory : Inv12.PendingHistory.History clearing registered [(1, 1)] [] :=
    .register .start ⟨by decide, rfl, rfl, by decide, by decide, rfl, rfl, rfl, rfl⟩
  exact .win win (filled := 1) registeredHistory firstClaim ⟨rfl, rfl, rfl, by decide, rfl, rfl⟩

private theorem guard : Inv12.PendingHistory.ExportRead clearing claimed lowCall [win.piece] [1] [win] where
  guard := rfl
  piece := by
    intro p member _ id bid
    have same := List.mem_singleton.mp member
    subst p
    have eq : 1 = id := Option.some.inj bid
    subst id
    exact ⟨rfl, rfl, by decide⟩
  suffix := by
    intro w member _
    rw [List.mem_singleton.mp member]
    decide

theorem winning_merge_export :
    Nonempty (Inv12.ExportInventory.Pending lowCall [win.piece] [1]) ∧
      cut.source.position 1 = 1 ∧ cut.source.key 1 = low :=
  pending_and_common cut suffix lowCall pendingHistory guard (.inr rfl) (by decide)

private def childHigh := assign empty 41 high
private def childOne := sync childHigh 41 11 childHighWrites
private def childLow := assign childOne 42 low
private def childTwo := sync childLow 42 7 childLowWrites
private def childPoints := updated childLow (updated childHigh zero 41 11) 42 7

private theorem one : OpenHistory cut.source [2] childOne high (updated childHigh zero 41 11) := by
  have started : OpenHistory cut.source [] empty 0 zero :=
    .fresh (fun _ => rfl) (fun _ => rfl) (fun _ => rfl)
  simpa only [Nat.max_eq_right (Nat.zero_le _)] using
    import_step cut (fun _ => rfl) highCall (.inl rfl) (by decide) (id := 41) started (by decide) rfl
      (.changed (by decide) (by decide) (by decide)
        (.step (by decide) (by decide) (by decide)
          (.step (by decide) (by decide) (by decide) (.stop (by decide)))))

private theorem two : OpenHistory cut.source [1, 2] childTwo high childPoints := by
  have le : lowCall.returned.order ≤ high := by decide
  simpa only [Nat.max_eq_left le] using
    import_step cut suffix.common lowCall (.inr rfl) (by decide) (id := 42) one (by decide) (by decide)
      (.changed (by decide) (by decide) (by decide)
        (.step (by decide) (by decide) (by decide)
          (.step (by decide) (by decide) (by decide)
            (.step (by decide) (by decide) (by decide) (.stop (by decide))))))

theorem imports_then_prefix :
    Assignment childOne 42 low ∧ Assignment childTwo 43 (high + 1) ∧
      ∃ value, queuedAhead (order (assign childTwo 43 (high + 1)) 43)
          (bucket (assign childTwo 43 (high + 1))) 65 = some value ∧
        (value : Int) = pointPrefix childPoints high := by
  refine ⟨fresh_import cut suffix.common lowCall (.inr rfl) (by decide) one (by decide) (by decide), ?_⟩
  exact sealed_prefix (.sealed two ⟨fun _ => rfl, fun _ => rfl, fun _ => rfl⟩)
    (by decide) (by decide) (by decide)

theorem rejects_reused_key : ¬ Assignment childOne 42 high :=
  fun assignment => assignment.unused 41 (by decide)

private def rebound : Physical :=
  let s := physical false
  { s with
    slot := fun owner => if owner = 1 then 3 else s.slot owner
    node := fun i => if i = 3 then 3 else s.node i
    leaf := fun n => if n = 3 then s.leaf 1 else s.leaf n
    batch := fun i => if i = 3 then s.batch 1 else s.batch i
    remaining := fun i => if i = 3 then s.remaining 1 else s.remaining i
    order := fun i => if i = 3 then s.order 1 else s.order i }

theorem rejects_different_binding :
    observe (physical false) 1 = some ⟨1, low, 7⟩ ∧
    observe rebound 1 = some ⟨3, low, 7⟩ ∧
    ¬ Preserves (physical false) rebound :=
  ⟨rfl, rfl, fun common => (by decide : observe rebound 1 ≠ observe (physical false) 1) (common 1)⟩

theorem rejects_changed_reduction :
    ¬ Preserves (physical false) { physical true with remaining := fun _ => 3 } :=
  fun common => (by decide : observe { physical true with remaining := fun _ => 3 } 1 ≠
    observe (physical false) 1) (common 1)

#print axioms winning_merge_export
#print axioms imports_then_prefix
#print axioms rejects_reused_key
#print axioms rejects_different_binding
#print axioms rejects_changed_reduction

end Inv09.SettledExports.Fixtures
