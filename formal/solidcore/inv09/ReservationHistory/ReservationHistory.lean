import ReadyRead
import Fenwick

namespace Inv09.ReservationHistory

open PositionStorage ReadyRead

def bucket (s : Store) (k : Nat) : Nat := s (bucketSlot k)
def order (s : Store) (id : Nat) : Nat := s (orderSlot id)

def changeBucket (old amount value : Nat) : Option Nat :=
  if old < amount then Word.add value (amount - old)
  else Word.sub value (old - amount)

/-- Successful iterations in write order. Earlier writes cannot affect the
operand at this cursor because the cursor strictly increases. -/
inductive Loop (s : Store) (old amount : Nat) : Nat → BucketUpdates → Prop where
  | stop {cursor} : capacity < cursor → Loop s old amount cursor []
  | step {cursor value tail} :
      0 < cursor → cursor ≤ capacity →
      changeBucket old amount (bucket s cursor) = some value →
      Loop s old amount (up cursor) tail →
      Loop s old amount cursor ((cursor, value) :: tail)

theorem complement_source {cursor : Nat} (positive : 0 < cursor) :
    Word.add (Word.limit - 1 - cursor) 1 = some (Word.limit - 1 - cursor + 1) := by
  have fits : Word.limit - 1 - cursor + 1 < Word.limit := by
    simp only [Word.limit]
    omega
  simp only [Word.add, ite_eq_left fits]

theorem cursor_source {cursor : Nat} (positive : 0 < cursor) (bound : cursor ≤ capacity) :
    Word.add cursor (cursor &&& ((Word.limit - 1 - cursor) + 1)) = some (up cursor) := by
  have fit : cursor < Word.limit := by
    simp only [capacity, Word.limit] at *
    omega
  rw [source_low positive fit]
  have jump : cursor + low cursor < Word.limit := by
    have le : low cursor ≤ cursor := Nat.sub_le _ _
    simp only [capacity, Word.limit] at *
    omega
  simp [Word.add, jump, up]

theorem Loop.lookup {s old amount cursor updates}
    (loop : Loop s old amount cursor updates) {k : Nat} (bound : k ≤ capacity) :
    (updates.lookup k = some value ↔
      Covers k cursor ∧ changeBucket old amount (bucket s k) = some value) := by
  induction loop with
  | @stop p past =>
    have missing : ¬ Covers k p := fun h => by have := h.2; omega
    simp [missing]
  | @step p v tail positive valid changed next ih =>
    by_cases same : k = p
    · subst k
      simp [List.lookup, Covers, down_lt positive, changed]
    · rw [show List.lookup k ((p, v) :: tail) = List.lookup k tail by
          simp [List.lookup, beq_eq_false_iff_ne.mpr same]]
      rw [ih]
      by_cases earlier : p < k
      · rw [covers_up positive earlier]
      · have greater := up_gt positive
        have hp : ¬ Covers k p := fun h => by have := h.2; omega
        have hu : ¬ Covers k (up p) := fun h => by have := h.2; omega
        simp [hp, hu]

/-- At the unchanged arm no order is read and there are no bucket writes. -/
inductive Sync (s : Store) (id amount : Nat) : BucketUpdates → Prop where
  | unchanged : reservation s id = amount → Sync s id amount []
  | changed {updates} : reservation s id ≠ amount →
      0 < order s id → order s id < capacity →
      Loop s (reservation s id) amount (order s id) updates →
      Sync s id amount updates

def sync (s : Store) (id amount : Nat) (updates : BucketUpdates) : Store :=
  applyWrites s (syncWrites s id amount updates)

private theorem bucketWrites (s : Store) (updates : BucketUpdates) (k : Nat) :
    bucket (applyWrites s (updates.map (fun (key, value) => (bucketSlot key, value)))) k =
      (updates.reverse.lookup k).getD (bucket s k) := by
  induction updates generalizing s with
  | nil => rfl
  | cons w tail ih =>
    obtain ⟨key, value⟩ := w
    change bucket (applyWrites (write s (bucketSlot key, value)) _) k = _
    rw [ih, List.reverse_cons, List.lookup_append]
    cases h : tail.reverse.lookup k with
    | none =>
      by_cases same : k = key
      · subst key
        simp [List.lookup, bucket, write]
      · have distinct : bucketSlot k ≠ bucketSlot key := by
          simp only [bucketSlot, ne_eq, Address.auxiliary.injEq]
          omega
        simp [List.lookup, beq_eq_false_iff_ne.mpr same, bucket, write, distinct]
    | some v => rfl

private theorem Loop.keys {s old amount cursor updates}
    (loop : Loop s old amount cursor updates) :
    ∀ w ∈ updates, cursor ≤ w.1 := by
  induction loop with
  | stop => simp
  | @step p v tail positive valid changed next ih =>
    intro w mem
    rcases List.mem_cons.mp mem with rfl | mem
    · exact Nat.le_refl _
    · exact Nat.le_trans (Nat.le_of_lt (up_gt positive)) (ih w mem)

private theorem Loop.reverse_lookup {s old amount cursor updates}
    (loop : Loop s old amount cursor updates) (k : Nat) :
    updates.reverse.lookup k = updates.lookup k := by
  induction loop with
  | stop => rfl
  | @step p v tail positive valid changed next ih =>
    rw [List.reverse_cons, List.lookup_append, ih]
    by_cases same : k = p
    · subst k
      cases h : tail.lookup p with
      | none => simp [List.lookup]
      | some found =>
        obtain ⟨left, right, eq, _⟩ := List.lookup_eq_some_iff.mp h
        have mem : (p, found) ∈ tail := by rw [eq]; simp
        have le := next.keys (p, found) mem
        have := up_gt positive
        omega
    · simp only [List.lookup, beq_eq_false_iff_ne.mpr same]
      cases tail.lookup k <;> rfl

private theorem Loop.present {s old amount cursor updates}
    (loop : Loop s old amount cursor updates) {k : Nat} (bound : k ≤ capacity)
    (covers : Covers k cursor) : ∃ value, updates.lookup k = some value := by
  induction loop with
  | stop past => have := covers.2; omega
  | @step p v tail pos valid changed next ih =>
    by_cases same : k = p
    · subst k
      exact ⟨v, by simp [List.lookup]⟩
    · have earlier : p < k := by have := covers.2; omega
      obtain ⟨value, found⟩ := ih ((covers_up pos earlier).mp covers)
      exact ⟨value, by simp [List.lookup, beq_eq_false_iff_ne.mpr same, found]⟩

theorem Loop.visits {s old amount cursor updates}
    (loop : Loop s old amount cursor updates) {k : Nat} (bound : k ≤ capacity) :
    (∃ value, updates.lookup k = some value) ↔ Covers k cursor := by
  constructor
  · rintro ⟨_, found⟩
    exact ((loop.lookup bound).mp found).1
  · exact loop.present bound

theorem sync_bucket {s id amount updates} (ok : Sync s id amount updates)
    {k : Nat} (bound : k ≤ capacity) :
    (bucket (sync s id amount updates) k : Int) =
      (bucket s k : Int) + if Covers k (order s id) then
        (amount : Int) - reservation s id else 0 := by
  cases ok with
  | unchanged eq => simp [sync, syncWrites, applyWrites, eq]
  | changed ne positive max loop =>
    have frame : bucket (write s (reservedSlot id, amount)) k = bucket s k := by
      have diff : bucketSlot k ≠ reservedSlot id := by
        simp only [bucketSlot, reservedSlot, ne_eq, Address.auxiliary.injEq]
        omega
      simp [bucket, write, diff]
    simp only [sync, syncWrites, ite_eq_right ne]
    change (bucket (applyWrites (write s (reservedSlot id, amount)) _) k : Int) = _
    rw [bucketWrites, frame, loop.reverse_lookup]
    cases found : updates.lookup k with
    | none =>
      have missing : ¬ Covers k (order s id) := by
        intro covers
        obtain ⟨v, present⟩ := (loop.visits bound).mpr covers
        rw [found] at present
        contradiction
      simp [missing]
    | some v =>
      obtain ⟨covers, changed⟩ := (loop.lookup bound).mp found
      rw [ite_eq_left covers]
      simp only [Option.getD_some]
      unfold changeBucket at changed
      split at changed
      · have := Word.add_value changed
        omega
      · have := Word.sub_value changed
        omega

abbrev Points := Nat → Nat

def setPoint (points : Points) (key value : Nat) : Points :=
  fun k => if k = key then value else points k

def pointPrefix (points : Points) : Nat → Int
  | 0 => 0
  | n + 1 => pointPrefix points n + points (n + 1)

theorem prefix_set (points : Points) (key value n : Nat) (positive : 0 < key) :
    pointPrefix (setPoint points key value) n =
      pointPrefix points n + if key ≤ n then (value : Int) - points key else 0 := by
  induction n with
  | zero => simp [pointPrefix, show ¬ key ≤ 0 by omega]
  | succ n ih =>
    simp only [pointPrefix, ih, setPoint]
    by_cases earlier : key ≤ n
    · have diff : n + 1 ≠ key := by omega
      simp only [ite_eq_left earlier, ite_eq_left (show key ≤ n + 1 by omega), ite_eq_right diff]
      omega
    · by_cases eq : n + 1 = key
      · simp only [ite_eq_right earlier, ite_eq_left eq, ite_eq_left (show key ≤ n + 1 by omega)]
        rw [eq]
        omega
      · simp [earlier, eq, show ¬ key ≤ n + 1 by omega]

/-- Every nonzero order is a unique uint64 key. Unowned points are zero. -/
structure Represents (s : Store) (points : Points) : Prop where
  range : ∀ id, order s id < capacity
  unique : ∀ id other, 0 < order s id → order s id = order s other → id = other
  point : ∀ id, reservation s id = if order s id = 0 then 0 else points (order s id)
  unowned : ∀ key, (∀ id, order s id ≠ key ∨ key = 0) → points key = 0
  sums : ∀ k, k ≤ capacity → (bucket s k : Int) = pointPrefix points k - pointPrefix points (down k)

structure Frame (a b : Store) : Prop where
  points : ∀ id, reservation b id = reservation a id
  orders : ∀ id, order b id = order a id
  buckets : ∀ k, bucket b k = bucket a k

theorem Represents.frame {a b points} (h : Represents a points) (f : Frame a b) :
    Represents b points := by
  constructor
  · simpa only [f.orders] using h.range
  · simpa only [f.orders] using h.unique
  · simpa only [f.points, f.orders] using h.point
  · simpa only [f.orders] using h.unowned
  · simpa only [f.buckets] using h.sums

/-- Order assignment can move an ID only after its old reservation is cleared.
A supplied import order must be unused, just like a newly allocated order. -/
structure Assignment (s : Store) (id key : Nat) : Prop where
  positive : 0 < key
  fits : key < capacity
  cleared : reservation s id = 0
  unused : ∀ other, order s other ≠ key

def assign (s : Store) (id key : Nat) : Store := write s (orderSlot id, key)

theorem assign_order (s : Store) (id key other : Nat) :
    order (assign s id key) other = if other = id then key else order s other := by
  by_cases same : other = id
  · subst other
    simp [order, assign, write]
  · have diff : orderSlot other ≠ orderSlot id := by
      simp only [orderSlot, ne_eq, Address.auxiliary.injEq]
      omega
    simp [order, assign, write, diff, same]

theorem Represents.afterAssign {s points id key} (h : Represents s points)
    (a : Assignment s id key) : Represents (assign s id key) points := by
  have res (other : Nat) : reservation (assign s id key) other = reservation s other := by
    have diff : reservedSlot other ≠ orderSlot id := by
      simp only [reservedSlot, orderSlot, ne_eq, Address.auxiliary.injEq]
      omega
    simp [reservation, assign, write, diff]
  constructor
  · intro other
    rw [assign_order]
    split
    · exact a.fits
    · exact h.range other
  · intro x y hx eq
    rw [assign_order] at hx
    simp only [assign_order] at eq
    split at eq <;> split at eq
    · omega
    · exact (a.unused y eq.symm).elim
    · exact (a.unused x eq).elim
    · have pos : 0 < order s x := by
        simpa [assign_order, *] using hx
      exact h.unique x y pos eq
  · intro x
    rw [res, assign_order]
    by_cases same : x = id
    · subst x
      simp [a.cleared, Nat.ne_of_gt a.positive, h.unowned key (fun other => .inl (a.unused other))]
    · simpa only [ite_eq_right same] using h.point x
  · intro k absent
    by_cases old : order s id = k
    · by_cases zero : k = 0
      · exact h.unowned k (fun _ => .inr zero)
      · have val := h.point id
        rw [old, ite_eq_right zero, a.cleared] at val
        exact val.symm
    · apply h.unowned
      intro other
      by_cases same : other = id
      · subst other
        exact .inl old
      · simpa only [assign_order, ite_eq_right same] using absent other
  · intro k bound
    have diff : bucketSlot k ≠ orderSlot id := by
      simp only [bucketSlot, orderSlot, ne_eq, Address.auxiliary.injEq]
      omega
    simpa [bucket, assign, write, diff] using h.sums k bound

theorem next_assignment {s id last}
    (watermark : ∀ other, order s other ≤ last) (room : last + 1 < capacity)
    (cleared : reservation s id = 0) : Assignment s id (last + 1) :=
  ⟨by omega, room, cleared, fun other eq => by have := watermark other; omega⟩

private theorem sync_other (s : Store) (id amount : Nat) (updates : BucketUpdates)
    (addr : Address) (point : addr ≠ reservedSlot id) (buckets : ∀ k, addr ≠ bucketSlot k) :
    sync s id amount updates addr = s addr := by
  have frame (entry : Store) (us : BucketUpdates) :
      applyWrites entry (us.map (fun (key, value) => (bucketSlot key, value))) addr =
        entry addr := by
    induction us generalizing entry with
    | nil => rfl
    | cons w tail ih =>
      obtain ⟨k, v⟩ := w
      change applyWrites (write entry (bucketSlot k, v)) _ addr = _
      rw [ih]
      simp [write, buckets]
  unfold sync syncWrites
  split
  · rfl
  · change applyWrites (write s (reservedSlot id, amount)) _ addr = _
    rw [frame]
    simp [write, point]

theorem sync_order (s : Store) (id amount : Nat) (updates : BucketUpdates) (other : Nat) :
    order (sync s id amount updates) other = order s other := by
  apply sync_other
  · simp only [orderSlot, reservedSlot, ne_eq, Address.auxiliary.injEq]
    omega
  · intro k
    simp only [orderSlot, bucketSlot, ne_eq, Address.auxiliary.injEq]
    omega

theorem sync_reservation (s : Store) (id amount : Nat) (updates : BucketUpdates) (other : Nat)
    (distinct : other ≠ id) :
    reservation (sync s id amount updates) other = reservation s other := by
  apply sync_other
  · simp only [reservedSlot, ne_eq, Address.auxiliary.injEq]
    omega
  · intro k
    simp only [reservedSlot, bucketSlot, ne_eq, Address.auxiliary.injEq]
    omega

def updated (s : Store) (points : Points) (id amount : Nat) : Points :=
  if reservation s id = amount then points else setPoint points (order s id) amount

theorem Represents.afterSync {s points id amount updates} (h : Represents s points)
    (ok : Sync s id amount updates) :
    Represents (sync s id amount updates) (updated s points id amount) := by
  cases ok with
  | unchanged eq => simpa [updated, sync, syncWrites, eq, applyWrites] using h
  | changed diff positive fits loop =>
    have old : reservation s id = points (order s id) := by
      simpa only [ite_eq_right (Nat.ne_of_gt positive)] using h.point id
    constructor
    · simpa only [sync_order] using h.range
    · simpa only [sync_order] using h.unique
    · intro other
      rw [sync_order]
      by_cases same : other = id
      · subst other
        rw [sync, sync_readback]
        simp [updated, diff, setPoint, Nat.ne_of_gt positive]
      · rw [sync_reservation _ _ _ _ _ same, h.point]
        have distinct : order s other ≠ order s id := fun eq =>
          same (h.unique id other positive eq.symm).symm
        simp [updated, diff, setPoint, distinct]
    · intro key absent
      simp only [sync_order] at absent
      have distinct : key ≠ order s id := by
        intro eq
        subst key
        exact (absent id).elim (fun ne => ne rfl) (Nat.ne_of_gt positive)
      simp [updated, diff, setPoint, distinct, h.unowned key absent]
    · intro k bound
      rw [sync_bucket (.changed diff positive fits loop) bound, h.sums k bound, old]
      simp only [updated, ite_eq_right diff, prefix_set _ _ _ _ positive]
      have smaller : down k ≤ k := Nat.and_le_left
      unfold Covers
      -- Lean 4.36's `split` rejects these conditionals; case on the three comparisons instead.
      by_cases a : order s id ≤ k <;> by_cases b : order s id ≤ down k <;>
        by_cases c : down k < order s id <;>
        simp only [a, b, c, and_true, and_false, ↓reduceIte] <;> omega

/-- Chronological committed cuts for one index, beginning with fresh mappings. -/
inductive History : Store → Points → Prop where
  | fresh {s} : (∀ id, reservation s id = 0) → (∀ id, order s id = 0) →
      (∀ k, bucket s k = 0) → History s (fun _ => 0)
  | frame {a b points} : History a points → Frame a b → History b points
  | assign {s points id key} : History s points → Assignment s id key →
      History (assign s id key) points
  | sync {s points id amount updates} : History s points → Sync s id amount updates →
      History (sync s id amount updates) (updated s points id amount)

private theorem prefix_zero (n : Nat) : pointPrefix (fun _ => 0) n = 0 := by
  induction n with
  | zero => rfl
  | succ n ih => simp [pointPrefix, ih]

theorem History.represented {s points} (history : History s points) : Represents s points := by
  induction history with
  | fresh point orders sums =>
    exact ⟨fun id => by rw [orders]; decide, fun id _ pos _ => by simp [orders id] at pos,
      fun id => by simp [point id], fun _ _ => rfl,
      fun k _ => by simp [sums k, prefix_zero]⟩
  | frame _ f ih => exact ih.frame f
  | assign _ a ih => exact ih.afterAssign a
  | sync _ ok ih => exact ih.afterSync ok

private theorem Loop.scaled_length {s old amount cursor updates}
    (loop : Loop s old amount cursor updates) {shift : Nat}
    (scaled : ∃ q, 0 < q ∧ cursor = 2 ^ shift * q) :
    updates.length ≤ 65 - shift := by
  induction loop generalizing shift with
  | stop => simp
  | @step p v tail positive valid changed next ih =>
    obtain ⟨q, qPos, eq⟩ := scaled
    have le : 2 ^ shift ≤ p := by
      rw [eq]
      exact Nat.le_mul_of_pos_right _ qPos
    have bits : shift ≤ 64 := (Nat.pow_le_pow_iff_right (by decide : 1 < 2)).mp
      (Nat.le_trans le valid)
    obtain ⟨r, hr⟩ := up_even_value qPos
    have rp : 0 < r := by have := up_gt qPos; omega
    have step : up p = 2 ^ (shift + 1) * r := by
      rw [eq, up_scaled _ _ qPos, hr, Nat.pow_succ, Nat.mul_assoc]
    have := ih ⟨r, rp, step⟩
    simp only [List.length_cons]
    omega

theorem Loop.length_bound {s old amount cursor updates}
    (loop : Loop s old amount cursor updates) (positive : 0 < cursor) :
    updates.length ≤ 65 := by
  simpa using loop.scaled_length (shift := 0) ⟨cursor, positive, by simp⟩

end Inv09.ReservationHistory
