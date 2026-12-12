import Source

namespace ChildFunding
open Inv46

-- The only remainder slots that can have been written are allocated IDs.
def UntouchedCarry (s : Storage) : Prop :=
  ∀ id, s.lastId < id → s.carry id = 0

def Allocated (s : Storage) (id : Nat) : Prop := 0 < id ∧ id ≤ s.lastId

theorem untouched_initial {s : Storage} (empty : s.carry = fun _ => 0) :
    UntouchedCarry s := by
  intro id _
  rw [empty]

theorem untouched_allocated_write {s : Storage} {id : Nat} (value : Nat)
    (fresh : UntouchedCarry s) (allocated : Allocated s id) :
    UntouchedCarry { s with carry := put s.carry id value } := by
  intro other beyond
  change s.lastId < other at beyond
  have different : other ≠ id := by have := allocated.2; omega
  simp [put, different, fresh other beyond]

theorem child_writes (s : Storage) (id parent auction : Nat)
    (fresh : UntouchedCarry s) :
    read (initializeChild s id parent auction) (s.lastId + 1) =
      (read s id).child (parent + auction) := by
  have zero := fresh (s.lastId + 1) (by omega)
  simp [initializeChild, createChildBook, read, Book.child, Book.childTarget,
    childTarget, Book.requiredCash, requiredCash, put, zero]
  rfl

theorem child_leaves_old_book (s : Storage) (id parent auction old : Nat)
    (allocated : Allocated s old) :
    read (initializeChild s id parent auction) old = read s old := by
  have different : old ≠ s.lastId + 1 := by have := allocated.2; omega
  simp [initializeChild, createChildBook, read, put, different]

theorem topUp_writes (s : Storage) (id amount : Nat) :
    read (topUp s id amount) id = (read s id).topUp amount := by
  simp [topUp, read, Book.topUp, put]

theorem topUp_frame (s : Storage) (id amount : Nat) :
    (topUp s id amount).target id = s.target id ∧
    scaledUnits (topUp s id amount) id = scaledUnits s id ∧
    (topUp s id amount).carry id = s.carry id ∧
    requiredCash (topUp s id amount) id = requiredCash s id :=
  ⟨rfl, rfl, rfl, rfl⟩

theorem repair_exact (s : Storage) (id : Nat) (under : runoff s id) :
    (repair s id).cash id = requiredCash s id ∧ cashFunded (repair s id) id := by
  have cash : (repair s id).cash id = requiredCash s id := by
    simpa [repair, topUp, deficit, put, Nat.add_comm] using
      Nat.sub_add_cancel (Nat.le_of_lt under)
  exact ⟨cash, Nat.le_of_eq cash.symm⟩

theorem funded_child (s : Storage) (id parent auction : Nat)
    (fresh : UntouchedCarry s) (live : 0 < scaledUnits s id)
    (funded : cashFunded s id) :
    let child := initializeChild s id parent auction
    let childId := s.lastId + 1
    child.target childId = ⟨s.cash id * scale, scaledUnits s id⟩ ∧
    scaledUnits child childId = scaledUnits s id ∧
    requiredCash child childId = s.cash id := by
  have writes := child_writes s id parent auction fresh
  have ratio : (read s id).childTarget = ⟨s.cash id * scale, scaledUnits s id⟩ :=
    ite_eq_left ⟨Nat.ne_of_gt live, funded⟩
  exact ⟨(congrArg Book.target writes).trans ratio, congrArg Book.units writes,
    (congrArg Book.requiredCash writes).trans (snapshot_threshold (b := read s id) live funded)⟩

theorem runoff_child (s : Storage) (id parent auction : Nat)
    (fresh : UntouchedCarry s) (valid : (read s id).valid) (under : runoff s id) :
    let child := initializeChild s id parent auction
    let childId := s.lastId + 1
    child.target childId = s.target id ∧
    scaledUnits child childId = scaledUnits s id ∧
    requiredCash child childId = requiredCash s id := by
  have writes := child_writes s id parent auction fresh
  obtain ⟨_, threshold, ratio, units⟩ := runoff_fork valid under (parent + auction)
  exact ⟨(congrArg Book.target writes).trans ratio, (congrArg Book.units writes).trans units,
    (congrArg Book.requiredCash writes).trans threshold⟩

structure Cursor where
  store : Storage
  id : Nat

def Cursor.book (c : Cursor) := read c.store c.id

def Cursor.child (c : Cursor) (parent auction : Nat) : Cursor :=
  ⟨initializeChild c.store c.id parent auction, c.store.lastId + 1⟩

def Cursor.donate (c : Cursor) (amount : Nat) : Cursor :=
  ⟨topUp c.store c.id amount, c.id⟩

def Cursor.repair (c : Cursor) : Cursor := ⟨ChildFunding.repair c.store c.id, c.id⟩

-- Operations at the tracked boundary of successful calls. A fork starts
-- from the sealed source. Frames include only checkpoints without liability
-- changes. The authority-only donation case is restricted to the deficit.
inductive Action : Cursor → Cursor → Prop where
  | frame (c : Cursor) : Action c c
  | child (c : Cursor) (parent auction : Nat)
      (cap : parent + auction ≤ requiredForkCash c.store c.id) :
      Action c (c.child parent auction)
  | donate (c : Cursor) (amount : Nat)
      (cap : c.store.cash c.id + amount ≤ requiredCash c.store c.id) :
      Action c (c.donate amount)
  | repair (c : Cursor) (maximum : Nat) (under : runoff c.store c.id)
      (cap : deficit c.store c.id ≤ maximum) : Action c c.repair

theorem action_projects {c next : Cursor} (fresh : UntouchedCarry c.store)
    (op : Action c next) : UntouchedCarry next.store ∧ Step c.book next.book := by
  cases op with
  | frame => exact ⟨fresh, .frame _⟩
  | child parent auction cap =>
    refine ⟨?_, ?_⟩
    · intro id hi
      apply fresh id
      change c.store.lastId + 1 < id at hi
      omega
    · change Step c.book (read (initializeChild c.store c.id parent auction) (c.store.lastId + 1))
      rw [child_writes _ _ _ _ fresh]
      exact .fork _ cap
  | donate amount cap =>
    refine ⟨fresh, ?_⟩
    change Step c.book (read (topUp c.store c.id amount) c.id)
    rw [topUp_writes]
    exact .topUp _ cap
  | repair maximum under cap =>
    refine ⟨fresh, ?_⟩
    change Step c.book (read (topUp c.store c.id (deficit c.store c.id)) c.id)
    rw [topUp_writes]
    have exactCash := (repair_exact c.store c.id under).1
    simp only [repair, topUp, put] at exactCash
    exact .topUp _ (Nat.le_of_eq exactCash)

inductive Execution : Cursor → List Cursor → Prop where
  | stop (c : Cursor) : Execution c []
  | next {c d : Cursor} {rest : List Cursor} :
      Action c d → Execution d rest → Execution c (d :: rest)

def Reads (units target : Nat) (c : Cursor) : Prop :=
  scaledUnits c.store c.id = units ∧
  c.store.carry c.id = 0 ∧
  requiredCash c.store c.id = target ∧
  requiredForkCash c.store c.id = target ∧
  c.store.cash c.id ≤ target ∧
  (cashFunded c.store c.id ↔ c.store.cash c.id = target) ∧
  (runoff c.store c.id ↔ c.store.cash c.id < target) ∧
  (0 < target → c.store.cash c.id = target - 1 → runoff c.store c.id)

theorem every_prefix {c : Cursor} {rest : List Cursor} {units target : Nat}
    (live : 0 < units) (fresh : UntouchedCarry c.store) (start : AtTarget units target c.book)
    (trace : Execution c rest) : ∀ cursor ∈ c :: rest, Reads units target cursor := by
  induction trace with
  | stop c =>
    intro cursor member
    have eq : cursor = c := by simpa using member
    subst cursor
    exact ⟨start.1, start.2.1, start.2.2.1, fork_read_at_target live start,
      start.2.2.2, (threshold start).1, (threshold start).2, one_below start⟩
  | next op _ ih =>
    intro cursor member
    obtain rfl | later := List.mem_cons.mp member
    · exact ⟨start.1, start.2.1, start.2.2.1, fork_read_at_target live start,
        start.2.2.2, (threshold start).1, (threshold start).2, one_below start⟩
    · obtain ⟨freshNext, step⟩ := action_projects fresh op
      exact ih freshNext (preserves live start step) cursor later

theorem inherited_prefixes {c : Cursor} {rest : List Cursor}
    (fresh : UntouchedCarry c.store) (reach : Reachable c.book)
    (live : 0 < scaledUnits c.store c.id) (under : runoff c.store c.id)
    (trace : Execution c rest) :
    ∀ cursor ∈ c :: rest, Reads (scaledUnits c.store c.id) (requiredCash c.store c.id) cursor :=
  every_prefix live fresh
    ⟨rfl, runoff_carry_zero (reachable_valid reach) under, rfl, Nat.le_of_lt under⟩ trace

theorem snapshot_prefixes {c : Cursor} {rest : List Cursor} {parent auction : Nat}
    (fresh : UntouchedCarry c.store) (live : 0 < scaledUnits c.store c.id)
    (funded : cashFunded c.store c.id) (cap : parent + auction ≤ requiredForkCash c.store c.id)
    (trace : Execution (c.child parent auction) rest) :
    ∀ cursor ∈ c.child parent auction :: rest, Reads (scaledUnits c.store c.id) (c.store.cash c.id) cursor := by
  have freshChild := (action_projects fresh (.child c parent auction cap)).1
  have bound : parent + auction ≤ c.store.cash c.id := by
    have readEq : requiredForkCash c.store c.id = c.store.cash c.id :=
      snapshot_threshold (b := c.book) live funded
    exact readEq ▸ cap
  apply every_prefix live freshChild _ trace
  change AtTarget _ _ (read (initializeChild c.store c.id parent auction) (c.store.lastId + 1))
  rw [child_writes _ _ _ _ fresh]
  exact snapshot_start (b := c.book) live funded bound

#print axioms untouched_allocated_write
#print axioms child_writes
#print axioms topUp_frame
#print axioms repair_exact
#print axioms funded_child
#print axioms runoff_child
#print axioms inherited_prefixes
#print axioms snapshot_prefixes

end ChildFunding
