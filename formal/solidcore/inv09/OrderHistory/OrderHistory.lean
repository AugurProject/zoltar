import Composition

namespace Inv09.OrderHistory

open PositionStorage ReadyRead ReservationHistory

/-- One source index at the frozen accounting cut, with the live owner bindings
used by successful exports. The execution projection links each settled export
back to this cut. -/
structure Source where
  store : Store
  points : Points
  represented : ReservationHistory.Represents store points
  position : Nat → Nat
  distinct : ∀ a b, position a ≠ 0 → position a = position b → a = b

def Source.key (source : Source) (owner : Nat) : Nat :=
  order source.store (source.position owner)

/-- The queued arm reads the settled owner position and copies its order.
The accounting link identifies the exported reduction with its source point. -/
structure QueuedExport (source : Source) (owner : Nat) where
  rep : Nat
  commitment : Nat
  remaining : Nat
  batch : Nat
  repPositive : 0 < rep
  retiring : batch = 1 ∨ batch = 2
  reduction : remaining < commitment
  boundOwner : source.position owner ≠ 0
  accounting : reservation source.store (source.position owner) = commitment - remaining

theorem QueuedExport.positive {source owner} (e : QueuedExport source owner) :
    0 < source.key owner := by
  have point := source.represented.point (source.position owner)
  apply Nat.pos_of_ne_zero
  intro zero
  have eq : order source.store (source.position owner) = 0 := by
    change source.key owner = 0
    omega
  rw [eq, ite_eq_left rfl, e.accounting] at point
  have := e.reduction
  omega

theorem QueuedExport.sameOwner {source owner other} (e : QueuedExport source owner)
    (same : source.key owner = source.key other) : owner = other :=
  source.distinct owner other e.boundOwner
    (source.represented.unique _ _ e.positive same)

def Dominates (s : Store) (last : Nat) : Prop :=
  ∀ id, order s id ≤ last

theorem dominates_assign {s last id key} (h : Dominates s last) :
    Dominates (assign s id key) (max last key) := by
  intro other
  rw [assign_order]
  split
  · exact Nat.le_max_right _ _
  · exact Nat.le_trans (h other) (Nat.le_max_left _ _)

/-- Committed cuts of one prepared child, up to sealing. The list records
successful source choices into this child (active choices count as well).
An auction installation is batch zero and shares the framing case. -/
inductive OpenHistory (source : Source) : List Nat → Store → Nat → Points → Prop where
  | fresh {s} : (∀ id, reservation s id = 0) → (∀ id, order s id = 0) →
      (∀ k, bucket s k = 0) → OpenHistory source [] s 0 (fun _ => 0)
  | frame {owners a b last points} : OpenHistory source owners a last points →
      Frame a b → OpenHistory source owners b last points
  | activeChoice {owners s t last points owner} : OpenHistory source owners s last points →
      owner ∉ owners → Frame s t → OpenHistory source (owner :: owners) t last points
  | queuedChoice {owners s last points owner id updates} :
      OpenHistory source owners s last points →
      owner ∉ owners → (exported : QueuedExport source owner) →
      order s id = 0 →
      Sync (assign s id (source.key owner)) id (exported.commitment - exported.remaining) updates →
      OpenHistory source (owner :: owners)
        (sync (assign s id (source.key owner)) id (exported.commitment - exported.remaining) updates)
        (max last (source.key owner))
        (updated (assign s id (source.key owner)) points id (exported.commitment - exported.remaining))

private theorem OpenHistory.origin {source owners s last points}
    (h : OpenHistory source owners s last points) :
    ∀ id, order s id = 0 ∨ ∃ owner ∈ owners, order s id = source.key owner := by
  induction h with
  | fresh _ orders _ => exact fun id => .inl (orders id)
  | frame _ f ih => simpa only [f.orders] using ih
  | activeChoice _ _ f ih =>
    intro id
    rw [f.orders]
    rcases ih id with zero | ⟨owner, member, eq⟩
    · exact .inl zero
    · exact .inr ⟨owner, List.mem_cons_of_mem _ member, eq⟩
  | @queuedChoice owners s last points owner id updates _ _ _ _ _ ih =>
    intro other
    rw [sync_order, assign_order]
    by_cases same : other = id
    · exact .inr ⟨owner, by simp, ite_eq_left same⟩
    · rw [ite_eq_right same]
      rcases ih other with zero | ⟨prior, member, eq⟩
      · exact .inl zero
      · exact .inr ⟨prior, List.mem_cons_of_mem _ member, eq⟩

theorem OpenHistory.unused {source owners s last points owner}
    (h : OpenHistory source owners s last points) (new : owner ∉ owners)
    (exported : QueuedExport source owner) : ∀ id, order s id ≠ source.key owner := by
  intro id eq
  rcases h.origin id with zero | ⟨prior, member, copied⟩
  · have := exported.positive
    omega
  · exact new ((exported.sameOwner (eq.symm.trans copied)).symm ▸ member)

theorem OpenHistory.committed {source owners s last points}
    (h : OpenHistory source owners s last points) :
    History s points ∧ Dominates s last := by
  induction h with
  | fresh reservations orders buckets =>
    exact ⟨.fresh reservations orders buckets, fun id => by simp [orders]⟩
  | frame _ f ih | activeChoice _ _ f ih =>
    exact ⟨ih.1.frame f, fun id => by rw [f.orders]; exact ih.2 id⟩
  | @queuedChoice owners s last points owner id updates h new exported blank synced ih =>
    have cleared : reservation s id = 0 := by
      rw [ih.1.represented.point, blank, ite_eq_left rfl]
    have assignment : Assignment _ _ _ :=
      ⟨exported.positive, source.represented.range _, cleared, h.unused new exported⟩
    exact ⟨(ih.1.assign assignment).sync synced,
      fun other => by rw [sync_order]; exact dominates_assign ih.2 other⟩

theorem OpenHistory.import_assignment {source owners s last points owner id}
    (h : OpenHistory source owners s last points) (new : owner ∉ owners)
    (exported : QueuedExport source owner) (blank : order s id = 0) :
    Assignment s id (source.key owner) :=
  ⟨exported.positive, source.represented.range _, by
    rw [h.committed.1.represented.point, blank, ite_eq_left rfl], h.unused new exported⟩

/-- A nonzero source order is copied even when below the child watermark. -/
theorem imported_accounting {source s owner id updates} (exported : QueuedExport source owner)
    (_ok : Sync (assign s id (source.key owner)) id (exported.commitment - exported.remaining) updates) :
    order (sync (assign s id (source.key owner)) id
      (exported.commitment - exported.remaining) updates) id = source.key owner ∧
    reservation (sync (assign s id (source.key owner)) id
      (exported.commitment - exported.remaining) updates) id =
        exported.commitment - exported.remaining := by
  exact ⟨by rw [sync_order, assign_order, ite_eq_left rfl], sync_readback _ _ _ _⟩

/-- Sealing frames the accounting mappings and watermark. Thereafter the
operational writers may sync and assign sequentially, including reassignment
after a successful clear. -/
inductive SealedHistory (source : Source) : Store → Nat → Points → Prop where
  | sealed {owners s t last points} : OpenHistory source owners s last points →
      Frame s t → SealedHistory source t last points
  | frame {s t last points} : SealedHistory source s last points →
      Frame s t → SealedHistory source t last points
  | sync {s last points id amount updates} : SealedHistory source s last points →
      Sync s id amount updates →
      SealedHistory source (ReservationHistory.sync s id amount updates) last (updated s points id amount)
  | next {s last points id} : SealedHistory source s last points →
      last + 1 < capacity → reservation s id = 0 →
      SealedHistory source (assign s id (last + 1)) (last + 1) points

theorem SealedHistory.committed {source s last points} (h : SealedHistory source s last points) :
    History s points ∧ Dominates s last := by
  induction h with
  | sealed h f => exact ⟨h.committed.1.frame f, fun id => by rw [f.orders]; exact h.committed.2 id⟩
  | frame _ f ih => exact ⟨ih.1.frame f, fun id => by rw [f.orders]; exact ih.2 id⟩
  | sync _ ok ih => exact ⟨ih.1.sync ok, fun id => by rw [sync_order]; exact ih.2 id⟩
  | @next s last points id _ room cleared ih =>
    exact ⟨ih.1.assign (next_assignment ih.2 room cleared), by
      simpa only [Nat.max_eq_right (Nat.le_succ _)] using
        (dominates_assign (id := id) (key := last + 1) ih.2)⟩

theorem SealedHistory.ahead {source s last points id fuel value}
    (h : SealedHistory source s last points)
    (read : queuedAhead (order s id) (bucket s) fuel = some value) :
    (value : Int) = pointPrefix points (order s id - 1) :=
  ahead_read h.committed.1 read

end Inv09.OrderHistory
