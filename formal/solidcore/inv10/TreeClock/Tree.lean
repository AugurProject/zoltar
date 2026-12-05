import Lean

namespace Inv10.TreeClock

structure Key where
  price : Nat
  id : Nat
  deriving DecidableEq, Repr

inductive Tree where
  | leaf (key : Key) (epoch : Nat)
  | branch (epoch : Nat) (left right : Tree)
  deriving Repr

abbrev Row := Key × Nat

def rows (carry : Nat) : Tree → List Row
  | .leaf key epoch => [(key, max carry epoch)]
  | .branch epoch left right =>
    rows (max carry epoch) left ++ rows (max carry epoch) right

def tagged (epoch : Nat) : Tree → Tree
  | .leaf key old => .leaf key (max epoch old)
  | .branch old left right => .branch (max epoch old) left right

theorem rows_tagged (carry epoch : Nat) (tree : Tree) :
    rows carry (tagged epoch tree) = rows (max carry epoch) tree := by
  cases tree <;> simp [rows, tagged, Nat.max_assoc]

def rotateLeft : Tree → Tree
  | .branch stamp a (.branch pivot b c) =>
    .branch 0 (.branch 0 (tagged stamp a) (tagged (max stamp pivot) b))
      (tagged (max stamp pivot) c)
  | tree => tree

def rotateRight : Tree → Tree
  | .branch stamp (.branch pivot a b) c =>
    .branch 0 (tagged (max stamp pivot) a)
      (.branch 0 (tagged (max stamp pivot) b) (tagged stamp c))
  | tree => tree

theorem rows_rotateLeft (carry : Nat) (tree : Tree) :
    rows carry (rotateLeft tree) = rows carry tree := by
  cases tree with
  | leaf => rfl
  | branch stamp a right =>
    cases right <;> simp [rotateLeft, rows, rows_tagged, Nat.max_assoc, List.append_assoc]

theorem rows_rotateRight (carry : Nat) (tree : Tree) :
    rows carry (rotateRight tree) = rows carry tree := by
  cases tree with
  | leaf => rfl
  | branch stamp left c =>
    cases left <;> simp [rotateRight, rows, rows_tagged, Nat.max_assoc, List.append_assoc]

def height : Tree → Nat
  | .leaf .. => 0
  | .branch _ left right => max (height left) (height right) + 1

def balance : Tree → Tree
  | .branch stamp (.branch pivot a b) right =>
    if height (.branch pivot a b) > height right + 1 then
      rotateRight (.branch stamp
        (if height b > height a then rotateLeft (.branch pivot a b) else .branch pivot a b) right)
    else match right with
      | .branch _ c d =>
        if height right > height (.branch pivot a b) + 1 then
          rotateLeft (.branch stamp (.branch pivot a b)
            (if height c > height d then rotateRight right else right))
        else .branch stamp (.branch pivot a b) right
      | .leaf .. => .branch stamp (.branch pivot a b) right
  | .branch stamp left (.branch pivot c d) =>
    if height (.branch pivot c d) > height left + 1 then
      rotateLeft (.branch stamp left
        (if height c > height d then rotateRight (.branch pivot c d) else .branch pivot c d))
    else .branch stamp left (.branch pivot c d)
  | tree => tree

theorem rows_balance (carry : Nat) (tree : Tree) :
    rows carry (balance tree) = rows carry tree := by
  cases tree with
  | leaf => rfl
  | branch stamp left right =>
    cases left <;> cases right <;>
      simp only [balance] <;> repeat' (first | split | simp only [rows_rotateLeft, rows_rotateRight, rows])

def before (a b : Key) : Bool :=
  a.price < b.price || (a.price == b.price && a.id < b.id)

def firstKey : Tree → Key
  | .leaf key _ => key
  | .branch _ left _ => firstKey left

@[simp] theorem firstKey_tagged (epoch : Nat) (tree : Tree) :
    firstKey (tagged epoch tree) = firstKey tree := by
  cases tree <;> rfl

-- Each descent pushes the visited branch. Rebuilding the spine repairs
-- exactly the ancestors above the newly allocated zero-tag branch.
def insertAt (key : Key) (epoch carry : Nat) : Tree → Tree
  | .leaf old stamp =>
    let new := Tree.leaf key epoch
    let current := Tree.leaf old (max carry stamp)
    if before key old then .branch 0 new current else .branch 0 current new
  | .branch stamp left right =>
    let carry := max carry stamp
    balance (if before key (firstKey right) then
      .branch 0 (insertAt key epoch carry left) (tagged carry right)
    else .branch 0 (tagged carry left) (insertAt key epoch carry right))

theorem mem_insertAt (key : Key) (epoch carry : Nat) (tree : Tree) (row : Row) :
    row ∈ rows 0 (insertAt key epoch carry tree) ↔ row = (key, epoch) ∨ row ∈ rows carry tree := by
  induction tree generalizing carry with
  | leaf old stamp =>
    simp only [insertAt]
    split <;> simp [rows, or_comm]
  | branch stamp left right ihL ihR =>
    simp only [insertAt, rows_balance]
    split <;>
      simp [rows, rows_tagged, ihL, ihR, or_left_comm, or_assoc]

def contents : Option Tree → List Row
  | none => []
  | some tree => rows 0 tree

def insert (row : Row) (root : Option Tree) : Tree :=
  match root with
  | none => .leaf row.1 row.2
  | some tree => insertAt row.1 row.2 0 tree

theorem mem_insert (new row : Row) (root : Option Tree) :
    row ∈ rows 0 (insert new root) ↔ row = new ∨ row ∈ contents root := by
  cases new with
  | mk key epoch =>
    cases root with
    | none => simp [insert, rows, contents]
    | some tree => exact mem_insertAt _ _ _ _ _

-- Keep the shape and internal tags while erasing each raw leaf tag.
def strip : Tree → Tree
  | .leaf key _ => .leaf key 0
  | .branch epoch left right => .branch epoch (strip left) (strip right)

def writeEpoch (id epoch : Nat) : Tree → Tree
  | .leaf key old => .leaf key (if key.id = id then epoch else old)
  | .branch stamp left right => .branch stamp (writeEpoch id epoch left) (writeEpoch id epoch right)

theorem strip_tagged (epoch : Nat) (tree : Tree) :
    strip (tagged epoch tree) = match strip tree with
      | .leaf key _ => .leaf key 0
      | .branch stamp left right => .branch (max epoch stamp) left right := by
  cases tree <;> rfl

theorem strip_rotateLeft (a b : Tree) (same : strip a = strip b) :
    strip (rotateLeft a) = strip (rotateLeft b) := by
  cases a with
  | leaf key stamp =>
    cases b <;> simp_all [strip, rotateLeft]
  | branch stamp left right =>
    cases b with
    | leaf => simp [strip] at same
    | branch other l r =>
      cases right <;> cases r <;> simp_all [strip, rotateLeft, strip_tagged]

theorem strip_rotateRight (a b : Tree) (same : strip a = strip b) :
    strip (rotateRight a) = strip (rotateRight b) := by
  cases a with
  | leaf key stamp =>
    cases b <;> simp_all [strip, rotateRight]
  | branch stamp left right =>
    cases b with
    | leaf => simp [strip] at same
    | branch other l r =>
      cases left <;> cases l <;> simp_all [strip, rotateRight, strip_tagged]

theorem height_strip (tree : Tree) : height (strip tree) = height tree := by
  induction tree <;> simp_all [strip, height]

theorem strip_balance (a b : Tree) (same : strip a = strip b) :
    strip (balance a) = strip (balance b) := by
  cases a with
  | leaf key stamp =>
    cases b <;> simp_all [strip, balance]
  | branch stamp left right =>
    cases b with
    | leaf => simp [strip] at same
    | branch other l r =>
      have hl := congrArg height (show strip left = strip l from (Tree.branch.inj same).2.1)
      have hr := congrArg height (show strip right = strip r from (Tree.branch.inj same).2.2)
      simp only [height_strip] at hl hr
      cases left <;> cases l <;> cases right <;> cases r <;>
        simp only [strip, Tree.branch.injEq, Tree.leaf.injEq, and_true,
          reduceCtorEq, false_and, and_false] at same <;> try contradiction
      all_goals
        simp only [balance]
        repeat' first
          | apply strip_rotateLeft
          | apply strip_rotateRight
          | split
          | simp_all only [strip, height, Tree.branch.injEq,
              true_and, and_true]
      all_goals grind [height_strip]

theorem strip_insertAt (key : Key) (x y carry : Nat) (tree : Tree) :
    strip (insertAt key x carry tree) = strip (insertAt key y carry tree) := by
  induction tree generalizing carry with
  | leaf old stamp =>
    simp only [insertAt]
    split <;> rfl
  | branch stamp left right ihL ihR =>
    simp only [insertAt]
    apply strip_balance
    split <;> simp [strip, ihL, ihR]

theorem insert_written (key : Key) (old epoch : Nat) (root : Option Tree) :
    (key, epoch) ∈ rows 0 (writeEpoch key.id epoch (insert (key, old) root)) := by
  have written (tree : Tree) (carry ancestor : Nat)
      (member : (key, ancestor) ∈ rows carry (strip tree)) :
      (key, max ancestor epoch) ∈ rows carry (writeEpoch key.id epoch tree) := by
    induction tree generalizing carry with
    | leaf found stamp =>
      simp only [strip, rows, Nat.max_zero, List.mem_singleton, Prod.mk.injEq] at member
      rcases member with ⟨rfl, rfl⟩
      simp [writeEpoch, rows]
    | branch stamp left right ihL ihR =>
      simp only [strip, rows, List.mem_append] at member
      simp only [writeEpoch, rows, List.mem_append]
      exact member.imp (ihL _) (ihR _)
  have zeroBelow (tree : Tree) (carry : Nat)
      (member : (key, 0) ∈ rows carry tree) : (key, 0) ∈ rows carry (strip tree) := by
    induction tree generalizing carry with
    | leaf found stamp =>
      simp only [rows, List.mem_singleton, Prod.mk.injEq] at member
      obtain ⟨rfl, zero⟩ := member
      have zeroCarry : carry = 0 := by omega
      simp [strip, rows, zeroCarry]
    | branch stamp left right ihL ihR =>
      simp only [rows, List.mem_append] at member
      simp only [strip, rows, List.mem_append]
      exact member.imp (ihL _) (ihR _)
  have shape : strip (insert (key, old) root) = strip (insert (key, 0) root) := by
    cases root with
    | none => rfl
    | some tree => exact strip_insertAt _ _ _ _ _
  have member : (key, 0) ∈ rows 0 (insert (key, 0) root) :=
    (mem_insert _ _ _).mpr (Or.inl rfl)
  have ancestor : (key, 0) ∈ rows 0 (strip (insert (key, old) root)) := by
    rw [shape]
    exact zeroBelow _ _ member
  simpa using written _ _ _ ancestor

-- A direction identifies the current child, after every preceding edit.
-- The result carries the removed leaf's root-first touched stamp.
def remove (carry : Nat) (path : List Bool) (tree : Tree) :
    Option (Row × Option Tree) :=
  match path, tree with
  | [], .leaf key stamp => some ((key, max carry stamp), none)
  | false :: rest, .branch stamp left right => do
    let carry := max carry stamp
    let (row, next) ← remove carry rest left
    let sibling := tagged carry right
    pure (row, some (match next with
      | none => sibling
      | some kept => balance (.branch 0 kept sibling)))
  | true :: rest, .branch stamp left right => do
    let carry := max carry stamp
    let (row, next) ← remove carry rest right
    let sibling := tagged carry left
    pure (row, some (match next with
      | none => sibling
      | some kept => balance (.branch 0 sibling kept)))
  | _, _ => none

theorem mem_remove (carry : Nat) (path : List Bool) (tree : Tree)
    (removed row : Row) (next : Option Tree)
    (step : remove carry path tree = some (removed, next)) :
    row ∈ rows carry tree ↔ row = removed ∨ row ∈ contents next := by
  induction path generalizing carry tree next with
  | nil =>
    cases tree <;> simp [remove] at step
    obtain ⟨rfl, rfl⟩ := step
    simp [rows, contents]
  | cons dir path ih =>
    cases tree with
    | leaf => simp [remove] at step
    | branch stamp left right =>
      cases dir
      · cases h : remove (max carry stamp) path left with
        | none => simp [remove, h] at step
        | some result =>
          obtain ⟨found, kept⟩ := result
          simp [remove, h] at step
          obtain ⟨rfl, rfl⟩ := step
          cases kept <;>
            simp [contents, rows_balance, rows, rows_tagged, ih _ _ _ h, or_assoc]
      · cases h : remove (max carry stamp) path right with
        | none => simp [remove, h] at step
        | some result =>
          obtain ⟨found, kept⟩ := result
          simp [remove, h] at step
          obtain ⟨rfl, rfl⟩ := step
          cases kept <;>
            simp [contents, rows_balance, rows, rows_tagged, ih _ _ _ h, or_left_comm, or_comm]

def putBack (removed : Row) (newPrice : Nat) (keep : Bool) (root : Option Tree) :
    Option Tree :=
  if keep then some (insert (⟨newPrice, removed.1.id⟩, removed.2) root) else root

theorem survivor (tree : Tree) (path : List Bool) (removed receiver : Row)
    (rest : Option Tree) (newPrice : Nat) (keep : Bool)
    (step : remove 0 path tree = some (removed, rest))
    (distinct : receiver.1.id ≠ removed.1.id) :
    receiver ∈ contents (putBack removed newPrice keep rest) ↔ receiver ∈ rows 0 tree := by
  have original : receiver ≠ removed := fun eq => distinct (congrArg (fun r : Row => r.1.id) eq)
  have inserted : receiver ≠ (⟨newPrice, removed.1.id⟩, removed.2) := by
    intro eq
    have same := congrArg (fun r : Row => r.1.id) eq
    exact distinct same
  rw [mem_remove _ _ _ _ _ _ step]
  cases keep <;> simp [putBack, contents, mem_insert, original, inserted]

#print axioms strip_tagged
#print axioms strip_rotateLeft
#print axioms strip_rotateRight
#print axioms height_strip
#print axioms strip_balance
#print axioms strip_insertAt
#print axioms insert_written
#print axioms rows_tagged
#print axioms rows_rotateLeft
#print axioms rows_rotateRight
#print axioms rows_balance
#print axioms firstKey_tagged
#print axioms mem_insertAt
#print axioms mem_insert
#print axioms mem_remove
#print axioms survivor

end Inv10.TreeClock
