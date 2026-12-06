import MaturityCollapse
import MaturityMismatch

namespace MaturityPersistence

open MaturityLeaf MaturityPrefix MaturityCollapse SolidCore.Solidity

-- The two writes are outside any unchecked block and target the increment
-- result, with the path and both cached residues assigned to that single row.
private def ident := Expr.ident
private def number (s : String) := Expr.literal (.number s)
private def lastId := Expr.member (ident "self") "lastId"
private def row (id : Expr) := Expr.index (Expr.member (ident "self") "nodes") id
private def assign (lhs rhs : Expr) := Stmt.expr (.assign lhs .assign rhs)
private def shift (value : Expr) (bits : String) := Expr.binary .shl value (number bits)

private def branchWrite : Stmt :=
  let key := Expr.call (ident "_key")
    [.positional (.member (row (ident "first")) "path")]
  let path := Expr.binary .bitOr
    (.binary .bitOr (ident "children") (shift (ident "level") "192"))
    (shift (.call (.typeName (.uint 256)) [.positional key]) "200")
  assign (row (ident "id")) (.call (.typeName (.user ⟨["Node"]⟩))
    [.named "path" path, .named "units" (ident "units"),
      .named "correction" (ident "correction")])

theorem pinnedBranchWrite :
    ∃ preceding : List Stmt, MaturityBranch.Imported._branchBody = .block
      (preceding ++ [assign (ident "id") (.unary .preIncrement lastId), branchWrite]) := by
  refine ⟨match MaturityBranch.Imported._branchBody with
    | .block statements => statements.take 6
    | _ => [], ?_⟩
  rfl

private def writeNext (s : Store) (node : Node) : Store :=
  let id := s.lastId + 1
  ⟨id, fun i => if i = id then node else s.nodes i⟩

/-- Decoded branch outcome, sharing the existing store and node types. The
    scan drops zero IDs before taking the first key and summing cached pairs. -/
def branch (s : Store) (level packed : MaturityLeaf.Word) : Outcome :=
  let live := liveSlots (slotAt packed)
  if live.length < 2 then .returned s (live.headD 0)
  else if s.lastId = 281474976710655#48 then .lastIdOverflow
  else
    let first := live.headD 0
    let amounts := live.foldl (fun acc id => acc.plus (s.nodes id).amounts) zero
    let path := packed ||| (level <<< (192 : Nat)) |||
      ((s.nodes first).key.setWidth 256 <<< (200 : Nat))
    .returned (writeNext s ⟨path, amounts⟩) (s.lastId + 1)

structure Frame (old next : Store) : Prop where
  frontier : old.lastId ≤ next.lastId
  rows : ∀ id, id ≤ old.lastId → next.nodes id = old.nodes id

theorem Frame.refl (s : Store) : Frame s s :=
  ⟨BitVec.le_refl _, fun _ _ => rfl⟩

theorem Frame.trans {s mid next : Store} (a : Frame s mid) (b : Frame mid next) :
    Frame s next :=
  ⟨BitVec.le_trans a.frontier b.frontier, fun id le =>
    (b.rows id (BitVec.le_trans le a.frontier)).trans (a.rows id le)⟩

theorem checkedNext_toNat (id : Id) (checked : id ≠ 281474976710655#48) :
    (id + 1#48).toNat = id.toNat + 1 := by
  have bounded := id.isLt
  have notMax : id.toNat ≠ 281474976710655 := fun eq =>
    checked (BitVec.toNat_inj.mp eq)
  rw [BitVec.toNat_add]
  change (id.toNat + 1) % 281474976710656 = id.toNat + 1
  omega

private theorem writeNext_frame (s : Store) (node : Node)
    (checked : s.lastId ≠ 281474976710655#48) : Frame s (writeNext s node) := by
  have fresh : s.lastId < s.lastId + 1#48 := by
    rw [BitVec.lt_def, checkedNext_toNat _ checked]
    omega
  refine ⟨BitVec.le_of_lt fresh, ?_⟩
  intro id bounded
  have distinct : id ≠ s.lastId + 1#48 := by
    intro eq
    rw [eq, BitVec.le_def, checkedNext_toNat _ checked] at bounded
    omega
  simp [writeNext, distinct]

theorem leaf_frame {s next : Store} {key : Key} {amounts : Amounts} {out : Id}
    (returned : leaf s key amounts = .returned next out) : Frame s next := by
  by_cases empty : amounts = zero
  · simp [leaf, empty] at returned
    obtain ⟨rfl, _⟩ := returned
    exact .refl s
  by_cases full : s.lastId = 281474976710655#48
  · simp [leaf, empty, full] at returned
  · simp [leaf, empty, full] at returned
    obtain ⟨rfl, _⟩ := returned
    exact writeNext_frame s (packLeaf key amounts) full

theorem branch_frame {s next : Store} {level packed : MaturityLeaf.Word} {out : Id}
    (returned : branch s level packed = .returned next out) : Frame s next := by
  by_cases collapse : (liveSlots (slotAt packed)).length < 2
  · simp [branch, collapse] at returned
    obtain ⟨rfl, _⟩ := returned
    exact .refl s
  by_cases full : s.lastId = 281474976710655#48
  · simp [branch, collapse, full] at returned
  · simp [branch, collapse, full] at returned
    obtain ⟨rfl, _⟩ := returned
    exact writeNext_frame _ _ full

/-- A finite sequence of successful decoded helper calls. Nonallocating
    returns are identity steps. Overflow provides no successful step. -/
inductive AllocationTrace : Store → Store → Prop where
  | nil (s : Store) : AllocationTrace s s
  | leaf {s mid next : Store} {key : Key} {amounts : Amounts} {out : Id} :
      MaturityLeaf.leaf s key amounts = .returned mid out →
      AllocationTrace mid next → AllocationTrace s next
  | branch {s mid next : Store} {level packed : MaturityLeaf.Word} {out : Id} :
      MaturityPersistence.branch s level packed = .returned mid out →
      AllocationTrace mid next → AllocationTrace s next

theorem AllocationTrace.frame {s next : Store} (trace : AllocationTrace s next) :
    Frame s next := by
  induction trace with
  | nil s => exact .refl s
  | leaf returned _ ih => exact (leaf_frame returned).trans ih
  | branch returned _ ih => exact (branch_frame returned).trans ih

/-- A finite representation is bounded by the current allocation frontier.
    Branches witness finiteness for all four slots, including absent children.
    No ordering or cached-sum invariant is needed for preservation. -/
inductive FiniteRoot (s : Store) : Nat → Id → Prop where
  | sentinel (depth : Nat) : FiniteRoot s (depth + 1) 0
  | leaf {depth : Nat} {id : Id} (live : id ≠ 0) (bounded : id ≤ s.lastId)
      (terminal : (s.nodes id).level = 0) : FiniteRoot s (depth + 1) id
  | branch {depth : Nat} {id : Id} (live : id ≠ 0) (bounded : id ≤ s.lastId)
      (nonterminal : (s.nodes id).level ≠ 0)
      (children : ∀ i, i < 4 → FiniteRoot s depth (child (s.nodes id) i)) :
      FiniteRoot s (depth + 1) id

theorem FiniteRoot.bounded {s : Store} {depth : Nat} {id : Id}
    (finite : FiniteRoot s depth id) : id ≤ s.lastId := by
  cases finite with
  | sentinel => exact Nat.zero_le _
  | leaf _ bounded _ => exact bounded
  | branch _ bounded _ _ => exact bounded

/-- Decoded prefix loop with its incoming modular accumulator. Fuel marks
    exhaustion only. A represented root supplies enough fuel at every cutoff. -/
def evalPrefix (s : Store) (cutoff : Key) : Nat → Id → Amounts → Option Amounts
  | 0, _, _ => none
  | depth + 1, id, acc =>
    if id = 0 then some acc
    else
      let node := s.nodes id
      let level := node.level.toNat
      if level = 0 ∨ high cutoff level ≠ high node.key level then
        some (if node.key ≤ cutoff then acc.plus node.amounts else acc)
      else
        let digit := radixDigit cutoff level
        evalPrefix s cutoff depth (child node digit) (earlier (cacheAt s id) acc digit)

/-- The existing shape recognizer checks the inclusive exit and the
    earlier-sibling loop in the pinned prefix body. -/
def pinnedPrefix (s : Store) (cutoff : Key) (depth : Nat) (id : Id) :
    Option Amounts :=
  if MaturityMismatch.hasMismatchArm MaturityLeaf.Imported.prefixBody then
    evalPrefix s cutoff depth id zero
  else none

private theorem earlier_congr (old next : Nat → Amounts) (acc : Amounts) (digit : Nat)
    (eq : ∀ i, i < digit → next i = old i) :
    earlier next acc digit = earlier old acc digit := by
  induction digit with
  | zero => rfl
  | succ digit ih =>
    simp only [earlier, eq digit (Nat.lt_succ_self _),
      ih (fun i lt => eq i (Nat.lt_trans lt (Nat.lt_succ_self _)))]

theorem Frame.prefix_preserved {s next : Store} (frame : Frame s next)
    {depth : Nat} {id : Id} (finite : FiniteRoot s depth id) :
    FiniteRoot next depth id ∧
      ∀ cutoff acc, ∃ result, evalPrefix s cutoff depth id acc = some result ∧
        evalPrefix next cutoff depth id acc = some result := by
  induction finite with
  | sentinel depth =>
    exact ⟨.sentinel depth, fun _ acc => ⟨acc, by simp [evalPrefix], by simp [evalPrefix]⟩⟩
  | @leaf depth id live bounded terminal =>
    have same := frame.rows id bounded
    refine ⟨.leaf live (BitVec.le_trans bounded frame.frontier) (same ▸ terminal), ?_⟩
    intro cutoff acc
    refine ⟨if (s.nodes id).key ≤ cutoff then acc.plus (s.nodes id).amounts else acc,
      ?_, ?_⟩
    · simp only [evalPrefix, ite_eq_right live, terminal]
      rfl
    · simp only [evalPrefix, ite_eq_right live, same, terminal]
      rfl
  | @branch depth id live bounded nonterminal children ih =>
    have same := frame.rows id bounded
    refine ⟨.branch live (BitVec.le_trans bounded frame.frontier) (same ▸ nonterminal)
      (fun i lt => by rw [same]; exact (ih i lt).1), ?_⟩
    intro cutoff acc
    let node := s.nodes id
    let level := node.level.toNat
    simp only [evalPrefix, ite_eq_right live, same]
    change ∃ result, (if level = 0 ∨ high cutoff level ≠ high node.key level then _ else _) =
      some result ∧ (if level = 0 ∨ high cutoff level ≠ high node.key level then _ else _) =
      some result
    split
    · exact ⟨_, rfl, rfl⟩
    · let digit := radixDigit cutoff level
      have valid : digit < 4 := radixDigit_lt cutoff level
      have caches : ∀ i, i < digit → cacheAt next id i = cacheAt s id i := by
        intro i lt
        unfold cacheAt
        rw [same, frame.rows _ (children i (Nat.lt_trans lt valid)).bounded]
      rw [earlier_congr _ _ _ _ caches]
      exact (ih digit valid).2 cutoff (earlier (cacheAt s id) acc digit)

/-- Every initially represented root retains both inclusive residues, for every
    uint48 cutoff, after any finite sequence of successful allocations. The
    sentinel row is unchanged even as a physical sibling read of slot zero. -/
theorem AllocationTrace.inclusive_prefix {s next : Store} (trace : AllocationTrace s next) :
    next.nodes 0 = s.nodes 0 ∧
    ∀ {depth id}, FiniteRoot s depth id → FiniteRoot next depth id ∧
      ∀ cutoff, ∃ result, pinnedPrefix s cutoff depth id = some result ∧
        pinnedPrefix next cutoff depth id = some result := by
  have frame := trace.frame
  refine ⟨frame.rows 0 (Nat.zero_le _), ?_⟩
  intro depth id finite
  obtain ⟨represented, same⟩ := frame.prefix_preserved finite
  refine ⟨represented, fun cutoff => ?_⟩
  simpa only [pinnedPrefix, MaturityMismatch.importedMismatchArm, ite_true]
    using same cutoff zero

theorem AllocationTrace.sentinel {s next : Store} (trace : AllocationTrace s next)
    (cutoff : Key) (depth : Nat) :
    next.nodes 0 = s.nodes 0 ∧ pinnedPrefix next cutoff (depth + 1) 0 = some zero := by
  exact ⟨trace.inclusive_prefix.1, by
    simp [pinnedPrefix, MaturityMismatch.importedMismatchArm, evalPrefix]⟩

#print axioms AllocationTrace.inclusive_prefix

end MaturityPersistence
