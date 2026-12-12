import PinnedMaturityBodies
import Init.Omega

namespace MaturityLeaf

open SolidCore.Solidity

-- Check the unchecked return and the two arguments independently in the imported body.
def hasSameKeyArm : Stmt → Bool
  | .block [
      .ifElse (.binary .eq (.ident "root") (.literal (.number "0"))) _ none,
      _, _, _, _, .varDecl _
        (some (.binary .bitXor (.ident "representative") (.ident "key"))),
      .ifElse (.binary .ne (.binary .shr (.ident "difference")
        (.binary .mul (.literal (.number "2")) (.ident "level")))
        (.literal (.number "0"))) _ none,
      .ifElse (.binary .eq (.ident "level") (.literal (.number "0")))
        (.block [.unchecked (.block [.returnValues (some (.call (.ident "_leaf")
          [.positional (.ident "self"), .positional (.ident "key"),
           .positional (.binary .add (.member (.ident "node") "units") (.ident "units")),
           .positional (.binary .add (.member (.ident "node") "correction")
             (.ident "correction"))]))])]) none, _, _, _, _, _] => true
  | _ => false

theorem importedSameKeyArm : hasSameKeyArm Imported._addBody = true := rfl

-- The decoder accepts exactly the allocation/zero-test program used below.
def hasLeafBody : Stmt → Bool
  | .block [
      .ifElse (.binary .boolAnd
        (.binary .eq (.ident "units") (.literal (.number "0")))
        (.binary .eq (.ident "correction") (.literal (.number "0"))))
        (.returnValues (some (.literal (.number "0")))) none,
      .expr (.assign (.ident "id") .assign
        (.unary .preIncrement (.member (.ident "self") "lastId"))),
      .expr (.assign (.index (.member (.ident "self") "nodes") (.ident "id")) .assign
        (.call (.typeName (.user ⟨["Node"]⟩))
          [.named "path" (.binary .shl
            (.call (.typeName (.uint 256)) [.positional (.ident "key")])
            (.literal (.number "200"))),
           .named "units" (.ident "units"), .named "correction" (.ident "correction")]))] => true
  | _ => false

theorem importedLeafBody : hasLeafBody Imported._leafBody = true := rfl

def hasTerminalPrefix : Stmt → Bool
  | .block [.whileLoop (.binary .ne (.ident "root") (.literal (.number "0")))
      (.block [_, _, _, _,
        .ifElse (.binary .boolOr
          (.binary .eq (.ident "level") (.literal (.number "0"))) _)
          (.block [
            .ifElse (.binary .le (.ident "key") (.ident "cutoff"))
              (.block [.unchecked (.block [
                .expr (.assign (.ident "units") .addAssign (.member (.ident "node") "units")),
                .expr (.assign (.ident "correction") .addAssign
                  (.member (.ident "node") "correction"))])]) none, .break]) none,
        _, _, _])] => true
  | _ => false

theorem importedTerminalPrefix : hasTerminalPrefix Imported.prefixBody = true := rfl

abbrev Id := BitVec 48
abbrev Key := BitVec 48
abbrev Word := BitVec 256

structure Amounts where
  units : Word
  correction : Word
deriving DecidableEq

def zero : Amounts := ⟨0, 0⟩

def Amounts.plus (x y : Amounts) : Amounts :=
  ⟨x.units + y.units, x.correction + y.correction⟩

def Amounts.negate (x : Amounts) : Amounts := ⟨-x.units, -x.correction⟩

structure Node where
  path : Word
  amounts : Amounts

def Node.key (n : Node) : Key := n.path.extractLsb' 200 48

def Node.level (n : Node) : BitVec 8 := n.path.extractLsb' 192 8

structure Store where
  lastId : Id
  nodes : Id → Node

def packLeaf (key : Key) (amounts : Amounts) : Node :=
  ⟨key.setWidth 256 <<< (200 : Nat), amounts⟩

@[simp] theorem packLeaf_key (key : Key) (amounts : Amounts) :
    (packLeaf key amounts).key = key := by
  unfold packLeaf Node.key
  apply BitVec.toNat_inj.mp
  rw [BitVec.extractLsb'_toNat, BitVec.toNat_shiftLeft,
    BitVec.toNat_setWidth_of_le (by decide), Nat.shiftLeft_eq, Nat.shiftRight_eq_div_pow]
  have bounded := key.isLt
  omega

@[simp] theorem packLeaf_level (key : Key) (amounts : Amounts) :
    (packLeaf key amounts).level = 0#8 := by
  unfold packLeaf Node.level
  apply BitVec.toNat_inj.mp
  rw [BitVec.extractLsb'_toNat, BitVec.toNat_shiftLeft,
    BitVec.toNat_setWidth_of_le (by decide), Nat.shiftLeft_eq, Nat.shiftRight_eq_div_pow]
  have bounded := key.isLt
  have fits : key.toNat * 2 ^ 200 < 2 ^ 256 := by omega
  rw [Nat.mod_eq_of_lt fits]
  calc
    (key.toNat * 2 ^ 200 / 2 ^ 192) % 2 ^ 8 =
        (key.toNat * 2 ^ 8 * 2 ^ 192 / 2 ^ 192) % 2 ^ 8 := by
      rw [Nat.mul_assoc, ← Nat.pow_add]
    _ = (0#8).toNat := by rw [Nat.mul_div_cancel _ (by decide), Nat.mul_mod_left]; rfl

@[simp] theorem packLeaf_amounts (key : Key) (amounts : Amounts) :
    (packLeaf key amounts).amounts = amounts := rfl

@[simp] theorem plus_zero (x : Amounts) : x.plus zero = x := by
  cases x
  simp [Amounts.plus, zero]

def allocate (s : Store) (key : Key) (amounts : Amounts) : Store :=
  let id := s.lastId + 1
  ⟨id, fun i => if i = id then packLeaf key amounts else s.nodes i⟩

inductive Outcome where
  | returned (store : Store) (root : Id)
  | lastIdOverflow
  | outsideReachedArm

def leaf (s : Store) (key : Key) (amounts : Amounts) : Outcome :=
  if amounts = zero then .returned s 0
  else if s.lastId = 281474976710655#48 then .lastIdOverflow
  else let next := allocate s key amounts
       .returned next next.lastId

/-- Decoded semantics of one reached arm. Other _add arms are outside its domain. -/
def runReached (addBody leafBody : Stmt) (s : Store) (root : Id)
    (key : Key) (delta : Amounts) : Outcome :=
  let n := s.nodes root
  if hasSameKeyArm addBody && hasLeafBody leafBody then
    if root ≠ 0#48 ∧ n.level = 0#8 ∧ n.key = key then
      leaf s key (n.amounts.plus delta)
    else .outsideReachedArm
  else .outsideReachedArm

def update := runReached Imported._addBody Imported._leafBody

/-- Terminal inclusive prefix at a zero root or a level-zero node.
    The input accumulator accounts for any earlier contributions. -/
def terminalPrefix (s : Store) (root : Id) (cutoff : Key) (acc : Amounts) :
    Option Amounts :=
  if hasTerminalPrefix Imported.prefixBody then
    if root = 0#48 then some acc
    else let n := s.nodes root
         if n.level = 0#8 then
           some (if n.key ≤ cutoff then acc.plus n.amounts else acc)
         else none
  else none

private theorem nextId_gt (id : Id) (h : id ≠ 281474976710655#48) : id < id + 1 := by
  rw [BitVec.lt_def, BitVec.toNat_add]
  have bounded := id.isLt
  have notMax : id.toNat ≠ 281474976710655 := fun eq =>
    h (BitVec.toNat_inj.mp eq)
  change id.toNat < (id.toNat + 1) % 281474976710656
  omega

private theorem nextId_nonzero (id : Id) (h : id ≠ 281474976710655#48) : id + 1 ≠ 0#48 := by
  have greater := nextId_gt id h
  intro eq
  rw [eq] at greater
  exact Nat.not_lt_zero _ greater

/-- Reusable postcondition for the decoded store after a single terminal update. -/
structure LeafResult (s : Store) (root : Id) (key : Key) (delta : Amounts)
    (next : Store) (out : Id) : Prop where
  disappeared : out = 0#48 ↔
    (s.nodes root).amounts.units + delta.units = 0 ∧
    (s.nodes root).amounts.correction + delta.correction = 0
  noWriteOnDisappearance : out = 0#48 → next = s
  allocated : out ≠ 0#48 →
    out = s.lastId + 1 ∧ next.lastId = out ∧
    (next.nodes out).key = key ∧ (next.nodes out).level = 0#8 ∧
    (next.nodes out).amounts.units = (s.nodes root).amounts.units + delta.units ∧
    (next.nodes out).amounts.correction =
      (s.nodes root).amounts.correction + delta.correction
  preservesOldNodes : ∀ i, i ≤ s.lastId → next.nodes i = s.nodes i
  prefixBelow : ∀ cutoff acc, cutoff < key →
    terminalPrefix next out cutoff acc = terminalPrefix s root cutoff acc
  prefixAtOrAbove : ∀ cutoff acc, key ≤ cutoff →
    terminalPrefix next out cutoff acc = some (acc.plus ((s.nodes root).amounts.plus delta))

theorem sameDeadlineUpdate (s : Store) (root : Id) (key : Key) (delta : Amounts)
    (nonzero : root ≠ 0#48) (level : (s.nodes root).level = 0#8)
    (same : (s.nodes root).key = key)
    (room : s.lastId ≠ 281474976710655#48 ∨ (s.nodes root).amounts.plus delta = zero) :
    ∃ next out, update s root key delta = .returned next out ∧
      LeafResult s root key delta next out := by
  have reached : update s root key delta = leaf s key ((s.nodes root).amounts.plus delta) := by
    simp [update, runReached, importedSameKeyArm, importedLeafBody, nonzero, level, same]
  have zero_iff : (s.nodes root).amounts.plus delta = zero ↔
      (s.nodes root).amounts.units + delta.units = 0 ∧
      (s.nodes root).amounts.correction + delta.correction = 0 := by
    simp [Amounts.plus, zero, Amounts.mk.injEq]
  by_cases vanish : (s.nodes root).amounts.plus delta = zero
  · refine ⟨s, 0, by simp [reached, leaf, vanish], ?_⟩
    refine ⟨by simp [zero_iff.mp vanish], fun _ => rfl, by simp, fun _ _ => rfl, ?_, ?_⟩
    · intro cutoff acc below
      have excluded : ¬ key ≤ cutoff := by exact BitVec.not_le.mpr below
      simp [terminalPrefix, importedTerminalPrefix, nonzero, level, same, excluded]
    · intro cutoff acc _
      simp [terminalPrefix, importedTerminalPrefix, vanish]
  · have spare := room.resolve_right vanish
    let amount := (s.nodes root).amounts.plus delta
    let next := allocate s key amount
    let id := s.lastId + 1
    have nonzeroId : id ≠ 0#48 := nextId_nonzero _ spare
    have readback : next.nodes id = packLeaf key amount := by simp [next, allocate, id]
    refine ⟨next, id, by rw [reached, leaf, ite_eq_right vanish, ite_eq_right spare]; rfl, ?_⟩
    refine ⟨?_, fun empty => (nonzeroId empty).elim, ?_, ?_, ?_, ?_⟩
    · rw [← zero_iff]
      exact ⟨fun empty => (nonzeroId empty).elim, fun empty => (vanish empty).elim⟩
    · intro _
      refine ⟨rfl, rfl, ?_, ?_, ?_, ?_⟩
      all_goals rw [readback]
      · exact packLeaf_key _ _
      · exact packLeaf_level _ _
      · rfl
      · rfl
    · intro i old
      have distinct : i ≠ id := by
        intro hit
        subst i
        exact (BitVec.not_le.mpr (nextId_gt _ spare)) old
      change (if i = id then packLeaf key amount else s.nodes i) = s.nodes i
      exact ite_eq_right distinct
    · intro cutoff acc below
      have excluded : ¬ key ≤ cutoff := by exact BitVec.not_le.mpr below
      simp [terminalPrefix, importedTerminalPrefix, nonzero, level, same, nonzeroId, readback, excluded]
    · intro cutoff acc above
      simp [terminalPrefix, importedTerminalPrefix, nonzeroId, readback, above, amount]

theorem sameDeadlineSubtraction (s : Store) (root : Id) (key : Key) (remove : Amounts)
    (nonzero : root ≠ 0#48) (level : (s.nodes root).level = 0#8)
    (same : (s.nodes root).key = key)
    (room : s.lastId ≠ 281474976710655#48 ∨ (s.nodes root).amounts.plus remove.negate = zero) :
    ∃ next out, update s root key remove.negate = .returned next out ∧
      LeafResult s root key remove.negate next out ∧
      (out = 0#48 ↔ (s.nodes root).amounts.units - remove.units = 0 ∧
        (s.nodes root).amounts.correction - remove.correction = 0) ∧
      (out ≠ 0#48 → (next.nodes out).amounts =
        ⟨(s.nodes root).amounts.units - remove.units,
          (s.nodes root).amounts.correction - remove.correction⟩) := by
  obtain ⟨next, out, run, result⟩ := sameDeadlineUpdate s root key remove.negate nonzero level same room
  refine ⟨next, out, run, result, ?_, ?_⟩
  · simpa [Amounts.negate, BitVec.add_neg_eq_sub] using result.disappeared
  · intro nonempty
    obtain ⟨_, _, _, _, units, correction⟩ := result.allocated nonempty
    have components (x y : Amounts) (u : x.units = y.units)
        (c : x.correction = y.correction) : x = y := by
      cases x
      cases y
      exact (Amounts.mk.injEq ..).mpr ⟨u, c⟩
    apply components
    · simpa [Amounts.negate, BitVec.add_neg_eq_sub] using units
    · simpa [Amounts.negate, BitVec.add_neg_eq_sub] using correction

#print axioms sameDeadlineUpdate
#print axioms sameDeadlineSubtraction

end MaturityLeaf
