import Inv16Ancestor

set_option warningAsError true

namespace Inv16FreshRoot

private theorem representsFrame {s t : Store} {id : Nat} {tree : Tree}
    (keep : FreshExtension s t) (rep : Represents s id tree) : Represents t id tree := by
  induction rep with
  | empty => exact .empty
  | leaf nz read => exact .leaf nz (keep _ _ read)
  | branch nz bit read _ _ left right => exact .branch nz bit (keep _ _ read) left right

private theorem lookupFrame {s t : Store} {id : Nat} {tree : Tree}
    (keep : FreshExtension s t) (rep : Represents s id tree) (q : Nat)
    {fuel extra : Nat} (enough : tree.height ≤ fuel) :
    lookup t q (fuel + extra) id = lookup s q fuel id ∧
      (¬ ReachableKey s id q → lookup s q fuel id = some 0) := by
  induction rep generalizing fuel with
  | empty =>
      have zero (n : Nat) : lookup t q n 0 = some 0 := by cases n <;> rfl
      cases fuel <;> exact ⟨zero _, fun _ => rfl⟩
  | leaf nz read =>
      cases fuel with
      | zero => simp [Tree.height] at enough
      | succ fuel =>
          refine ⟨by simp [Nat.succ_add, lookup, nz, read, keep _ _ read], ?_⟩
          intro absent
          have ne : _ ≠ q := fun eq => absent (eq ▸ ReachableKey.leaf nz read)
          simp [lookup, nz, read, ne]
  | @branch id first bit l r lt rt nz _ read _ _ ihl ihr =>
      cases fuel with
      | zero => simp [Tree.height] at enough
      | succ fuel =>
          have bound : max lt.height rt.height ≤ fuel := Nat.le_of_succ_le_succ enough
          cases side : q.testBit (bit - 1) with
          | false =>
              have ih := ihl (Nat.le_trans (Nat.le_max_left _ _) bound)
              exact ⟨by simpa [Nat.succ_add, lookup, nz, read, keep _ _ read, side] using ih.1,
                fun absent => by
                  simpa [lookup, nz, read, side] using
                    ih.2 (fun present => absent (.left nz read present))⟩
          | true =>
              have ih := ihr (Nat.le_trans (Nat.le_max_right _ _) bound)
              exact ⟨by simpa [Nat.succ_add, lookup, nz, read, keep _ _ read, side] using ih.1,
                fun absent => by
                  simpa [lookup, nz, read, side] using
                    ih.2 (fun present => absent (.right nz read present))⟩

-- A checked allocation preserves the raw rows as well as their decoded reads.
def RowsExtend (s t : DecodedStore) : Prop :=
  s.lastId ≤ t.lastId ∧ ∀ id, 0 < id → id ≤ s.lastId → t.nodes id = s.nodes id

private theorem RowsExtend.frame {s t : DecodedStore} (ext : RowsExtend s t) :
    FreshExtension (allocatedPrefix s) (allocatedPrefix t) := by
  intro id node read
  by_cases live : 0 < id ∧ id ≤ s.lastId
  · have retained := And.intro live.1 (Nat.le_trans live.2 ext.1)
    simpa [allocatedPrefix, retained, ext.2 id live.1 live.2] using
      (show some (s.nodes id).decode = some node from by simpa [allocatedPrefix, live] using read)
  · simp [allocatedPrefix, live] at read

private theorem RowsExtend.thenExtend {s t u : DecodedStore}
    (st : RowsExtend s t) (tu : RowsExtend t u) : RowsExtend s u :=
  ⟨Nat.le_trans st.1 tu.1, fun id pos live =>
    (tu.2 id pos (Nat.le_trans live st.1)).trans (st.2 id pos live)⟩

private theorem rowsRefl (s : DecodedStore) : RowsExtend s s :=
  ⟨Nat.le_refl _, fun _ _ _ => rfl⟩

private theorem allocatedRead {s : DecodedStore} {id : Nat} {node : Node}
    (read : allocatedPrefix s id = some node) :
    0 < id ∧ id ≤ s.lastId ∧ (s.nodes id).decode = node := by
  by_cases live : 0 < id ∧ id ≤ s.lastId
  · exact ⟨live.1, live.2, by simpa [allocatedPrefix, live] using read⟩
  · simp [allocatedPrefix, live] at read

private theorem allocation {s t : DecodedStore} {id : Nat} {row : StorageNode}
    (success : allocate s row = some (id, t)) :
    RowsExtend s t ∧ id ≠ 0 ∧ t.nodes id = row ∧ allocatedPrefix t id = some row.decode := by
  by_cases room : s.lastId + 1 < 2 ^ 64
  · simp [allocate, checkedIncrement, room] at success
    obtain ⟨rfl, rfl⟩ := success
    refine ⟨⟨Nat.le_succ _, ?_⟩, by omega, by simp, by simp [allocatedPrefix]⟩
    intro old _ live
    have ne : old ≠ s.lastId + 1 := by omega
    simp [ne]
  · simp [allocate, checkedIncrement, room] at success

private theorem joinAt {s t : DecodedStore} {l r id bit : Nat}
    (left : l ≠ 0) (right : r ≠ 0) (pos : 0 < bit) (width : bit < 2 ^ 16)
    (split : ((s.nodes l).key ^^^ (s.nodes r).key).log2 + 1 = bit)
    (success : joinUpdate s l r = some (id, t)) :
    RowsExtend s t ∧ id ≠ 0 ∧
      allocatedPrefix t id = some (.branch (s.nodes l).key bit l r) := by
  simp only [joinUpdate, ite_eq_right left, ite_eq_right right, split, Nat.mod_eq_of_lt width] at success
  obtain ⟨frame, nz, _, read⟩ := allocation success
  exact ⟨frame, nz, by simpa [StorageNode.decode, Nat.ne_of_gt pos] using read⟩

private theorem agreeAbove {a b : Nat} (ne : a ≠ b) :
    let i := (a ^^^ b).log2
    a.testBit i ≠ b.testBit i ∧ SharesPrefix (i + 1) a b := by
  have nz : a ^^^ b ≠ 0 := by
    intro zero
    apply ne
    apply Nat.eq_of_testBit_eq
    intro j
    have h := congrArg (fun n => Nat.testBit n j) zero
    simpa [Nat.testBit_xor] using h
  refine ⟨?_, ?_⟩
  · intro eq
    simpa [Nat.testBit_xor, eq] using Nat.testBit_log2 nz
  · intro i bound
    have zero := Nat.testBit_lt_two_pow ((Nat.log2_lt nz).1 (show (a ^^^ b).log2 < i from bound))
    rw [Nat.testBit_xor] at zero
    cases ha : a.testBit i <;> cases hb : b.testBit i <;> simp_all

private theorem orderAtSplit {a b : Nat} (lt : a < b) :
    let i := (a ^^^ b).log2
    a.testBit i = false ∧ b.testBit i = true := by
  let i := (a ^^^ b).log2
  obtain ⟨different, above⟩ := agreeAbove (Nat.ne_of_lt lt)
  have high : a / 2 ^ (i + 1) = b / 2 ^ (i + 1) := by
    apply Nat.eq_of_testBit_eq
    intro j
    rw [Nat.testBit_div_two_pow, Nat.testBit_div_two_pow]
    exact (above _ (by omega)).symm
  rw [Nat.pow_succ, ← Nat.div_div_eq_div_mul, ← Nat.div_div_eq_div_mul] at high
  change a.testBit i = false ∧ b.testBit i = true
  cases ha : a.testBit i <;> cases hb : b.testBit i
  · exact False.elim (different (ha.trans hb.symm))
  · simp
  · rw [Nat.testBit_eq_decide_div_mod_eq] at ha hb
    have odd := of_decide_eq_true ha
    have notOdd := of_decide_eq_false hb
    have le : a / 2 ^ i ≤ b / 2 ^ i := Nat.div_le_div_right (Nat.le_of_lt lt)
    omega
  · exact False.elim (different (ha.trans hb.symm))

-- The extra fuel at the splice is reconciled with a same-fuel comparison.
def Change (s t : DecodedStore) (old new key value : Nat) : Prop :=
  RowsExtend s t ∧ new ≠ 0 ∧
  ∃ tree, Represents (allocatedPrefix t) new tree ∧
    ∃ bound, ∀ fuel, bound ≤ fuel → tree.height ≤ fuel ∧
      ∀ q, lookup (allocatedPrefix t) q fuel new =
        if q = key then some value else lookup (allocatedPrefix s) q fuel old

def insertAtStop (s : DecodedStore) (old key value : Nat) :
    Option (Nat × DecodedStore) := do
  let (fresh, middle) ← leafUpdate s key value
  if old = 0 ∨ (s.nodes old).key = key then
    return (fresh, middle)
  else if key < (s.nodes old).key then
    joinUpdate middle fresh old
  else
    joinUpdate middle old fresh

def stopsHere (s : DecodedStore) (key id : Nat) : Prop :=
  id = 0 ∨ (s.nodes id).bit = 0 ∨
    ((s.nodes id).key ^^^ key ≠ 0 ∧ (s.nodes id).bit ≤ ((s.nodes id).key ^^^ key).log2)

inductive StopConditions (s : DecodedStore) (key : Nat) : Nat → Prop where
  | empty : StopConditions s key 0
  | replace {old value : Nat} :
      allocatedPrefix s old = some (.leaf key value) → StopConditions s key old
  | splice {old : Nat} {tree : Tree} :
      old ≠ 0 → old ≤ s.lastId → Represents (allocatedPrefix s) old tree →
      SubtreePrefix (allocatedPrefix s) old (s.nodes old).bit (s.nodes old).key →
      (s.nodes old).key ≠ key →
      ((s.nodes old).key ^^^ key).log2 + 1 < 2 ^ 16 →
      StopConditions s key old

private theorem lookupSplice {s t : DecodedStore} {old fresh root rep key value bit : Nat}
    {tree : Tree} (frame : RowsExtend s t) (oldRep : Represents (allocatedPrefix s) old tree)
    (prefixOk : SubtreePrefix (allocatedPrefix s) old (bit - 1) rep)
    (distinctSide : rep.testBit (bit - 1) ≠ key.testBit (bit - 1))
    (freshNZ : fresh ≠ 0) (rootNZ : root ≠ 0)
    (freshRead : allocatedPrefix t fresh = some (.leaf key value))
    (rootRead : allocatedPrefix t root =
      some (ancestorNode (if key.testBit (bit - 1) then rep else key) bit key fresh old))
    {fuel : Nat} (oldBound : tree.height ≤ fuel) (leafBound : 1 ≤ fuel) (q : Nat) :
    lookup (allocatedPrefix t) q (fuel + 1) root =
      if q = key then some value else lookup (allocatedPrefix s) q (fuel + 1) old := by
  have stable := lookupFrame (rowsRefl s).frame oldRep q (extra := 1) oldBound
  have kept := lookupFrame frame.frame oldRep q (extra := 0) oldBound
  rw [stable.1]
  have leafLookup : lookup (allocatedPrefix t) q fuel fresh =
      if q = key then some value else some 0 := by
    cases fuel with
    | zero => simp at leafBound
    | succ n =>
        by_cases eq : q = key
        · simp [lookup, freshNZ, freshRead, eq]
        · simp [lookup, freshNZ, freshRead, eq, Ne.symm eq]
  by_cases side : q.testBit (bit - 1) = key.testBit (bit - 1)
  · have miss := stable.2 (fun present =>
      distinctSide ((prefixOk q present _ (Nat.le_refl _)).symm.trans side))
    rw [miss]
    cases h : key.testBit (bit - 1) <;>
      simpa [lookup, rootNZ, rootRead, ancestorNode, h, side] using leafLookup
  · have ne : q ≠ key := fun eq => side (eq ▸ rfl)
    rw [ite_eq_right ne]
    cases h : key.testBit (bit - 1) <;> cases j : q.testBit (bit - 1) <;>
      simp_all [lookup, ancestorNode]

theorem insertAtStopChange {s t : DecodedStore} {old new key value : Nat}
    (stops : stopsHere s key old)
    (conditions : StopConditions s key old)
    (success : insertAtStop s old key value = some (new, t)) :
    Change s t old new key value := by
  cases h : leafUpdate s key value with
  | none => simp [insertAtStop, h] at success
  | some result =>
    obtain ⟨fresh, middle⟩ := result
    obtain ⟨ext, freshNZ, raw, read⟩ := allocation h
    have read : allocatedPrefix middle fresh = some (.leaf key value) := by
      simpa [StorageNode.decode] using read
    have leafRep := Represents.leaf freshNZ read
    have freshKey : (middle.nodes fresh).key = key := congrArg StorageNode.key raw
    have leafEquation {fuel : Nat} (bound : 1 ≤ fuel) (q : Nat) :
        lookup (allocatedPrefix middle) q fuel fresh =
          if q = key then some value else some 0 := by
      cases fuel with
      | zero => simp at bound
      | succ n =>
        by_cases eq : q = key
        · simp [lookup, freshNZ, read, eq]
        · simp [lookup, freshNZ, read, eq, Ne.symm eq]
    cases conditions with
    | empty =>
      simp [insertAtStop, h] at success
      obtain ⟨rfl, rfl⟩ := success
      refine ⟨ext, freshNZ, .leaf, leafRep, 1, fun fuel enough => ⟨enough, fun q => ?_⟩⟩
      cases fuel <;> simpa [lookup] using leafEquation enough q
    | replace oldRead =>
      obtain ⟨pos, _, decoded⟩ := allocatedRead oldRead
      have oldZero : (s.nodes old).bit = 0 := by
        by_cases nz : (s.nodes old).bit = 0
        · exact nz
        ·
          simp [StorageNode.decode, nz] at decoded
      have oldKey : (s.nodes old).key = key := by
        simp [StorageNode.decode, oldZero] at decoded
        exact decoded.1
      simp [insertAtStop, h, oldKey] at success
      obtain ⟨rfl, rfl⟩ := success
      refine ⟨ext, freshNZ, .leaf, leafRep, 1, fun fuel enough => ⟨enough, fun q => ?_⟩⟩
      cases fuel with
      | zero => simp at enough
      | succ n =>
        by_cases eq : q = key
        · simpa [eq] using leafEquation enough q
        · simpa [lookup, Nat.ne_of_gt pos, oldRead, eq, Ne.symm eq] using leafEquation enough q
    | @splice old tree oldNZ live oldRep oldPrefix ne width =>
      have stopped : (s.nodes old).bit ≤ ((s.nodes old).key ^^^ key).log2 := by
        rcases stops with zero | leaf | ⟨_, split⟩
        · exact False.elim (oldNZ zero)
        · simp [leaf]
        · exact split
      let rep := (s.nodes old).key
      let i := (rep ^^^ key).log2
      have oldKey : (middle.nodes old).key = rep :=
        congrArg StorageNode.key (ext.2 old (Nat.pos_of_ne_zero oldNZ) live)
      have separated : rep.testBit i ≠ key.testBit i := (agreeAbove ne).1
      have prefixAt : SubtreePrefix (allocatedPrefix s) old ((i + 1) - 1) rep :=
        fun q present k hk => oldPrefix q present k (Nat.le_trans stopped hk)
      simp only [insertAtStop, h, oldNZ, ne, or_self, ite_false] at success
      have finish (joined : RowsExtend middle t) (nz : new ≠ 0)
          (read : allocatedPrefix t new = some
            (ancestorNode (if key.testBit i then rep else key) (i + 1) key fresh old))
          (newTree : Tree) (newRep : Represents (allocatedPrefix t) new newTree) :
          Change s t old new key value := by
        have allRows := ext.thenExtend joined
        refine ⟨allRows, nz, newTree, newRep, max newTree.height (max tree.height 1 + 1),
          fun fuel bound => ⟨Nat.le_trans (Nat.le_max_left _ _) bound, fun q => ?_⟩⟩
        cases fuel with
        | zero => omega
        | succ n =>
          apply lookupSplice allRows oldRep prefixAt separated freshNZ nz (joined.frame _ _ ‹_›) read
          · omega
          · omega
      by_cases less : key < rep
      · have side : key.testBit i = false := by
          simpa [i, Nat.xor_comm] using (orderAtSplit less).1
        obtain ⟨joined, nz, node⟩ := joinAt (s := middle) (l := fresh) (r := old) freshNZ oldNZ (Nat.succ_pos i) width
          (by rw [freshKey, oldKey, Nat.xor_comm])
          (by simpa only [rep, ite_eq_left less] using! success)
        have branchRead : allocatedPrefix t new = some (.branch key (i + 1) fresh old) := by
          simpa only [freshKey] using node
        exact finish joined nz (by simpa [ancestorNode, side] using branchRead) _
          (.branch nz (Nat.succ_pos i) branchRead (representsFrame joined.frame leafRep)
            (representsFrame (ext.thenExtend joined).frame oldRep))
      · have side : key.testBit i = true := (orderAtSplit (by omega : rep < key)).2
        obtain ⟨joined, nz, node⟩ := joinAt (s := middle) (l := old) (r := fresh) oldNZ freshNZ (Nat.succ_pos i) width
          (by rw [oldKey, freshKey])
          (by simpa only [rep, ite_eq_right less] using! success)
        have branchRead : allocatedPrefix t new = some (.branch rep (i + 1) old fresh) := by
          simpa only [oldKey] using node
        exact finish joined nz (by simpa [ancestorNode, side] using branchRead) _
          (.branch nz (Nat.succ_pos i) branchRead
            (representsFrame (ext.thenExtend joined).frame oldRep)
            (representsFrame joined.frame leafRep))

-- Both loops use the same parent ID, encoded bit, and side test.
def selected (row : StorageNode) (key : Nat) : Nat :=
  if key.testBit (row.bit - 1) then row.right else row.left

def siblingOf (row : StorageNode) (key : Nat) : Nat :=
  if key.testBit (row.bit - 1) then row.left else row.right

-- The list is the populated prefix of Solidity's buffer, outermost first.
inductive Descent (s : DecodedStore) (key : Nat) :
    Nat → List Nat → Nat → Prop where
  | stop {id : Nat} : stopsHere s key id → Descent s key id [] id
  | push {parent stop : Nat} {tail : List Nat} :
      ¬ stopsHere s key parent →
      Descent s key (selected (s.nodes parent) key) tail stop →
      Descent s key parent (parent :: tail) stop

def popParent (key parent : Nat) (current : Nat × DecodedStore) :
    Option (Nat × DecodedStore) :=
  let row := current.2.nodes parent
  rebuildAncestor current.2 row.bit key current.1 (siblingOf row key)

-- The head is popped after every entry in the tail.
def rebuildPath (key : Nat) : List Nat → Nat × DecodedStore → Option (Nat × DecodedStore)
  | [], current => some current
  | parent :: tail, current => do
      let deeper ← rebuildPath key tail current
      popParent key parent deeper

private theorem rebuildOne {s middle t : DecodedStore} {parent child rebuilt key value siblingKey : Nat}
    {siblingTree : Tree}
    (live : 0 < parent ∧ parent ≤ s.lastId)
    (positive : 0 < (s.nodes parent).bit)
    (width : (s.nodes parent).bit < 2 ^ 16)
    (siblingNZ : siblingOf (s.nodes parent) key ≠ 0)
    (siblingRep : Represents (allocatedPrefix s) (siblingOf (s.nodes parent) key) siblingTree)
    (prefixOk : SubtreePrefix (allocatedPrefix s) (siblingOf (s.nodes parent) key)
      ((s.nodes parent).bit - 1) siblingKey)
    (separated : siblingKey.testBit ((s.nodes parent).bit - 1) ≠
      key.testBit ((s.nodes parent).bit - 1))
    (changed : Change s middle (selected (s.nodes parent) key) child key value)
    (rowSplit : ((middle.nodes (siblingOf (s.nodes parent) key)).key ^^^
      (middle.nodes child).key).log2 + 1 = (s.nodes parent).bit)
    (success : popParent key parent (child, middle) = some (rebuilt, t)) :
    Change s t parent rebuilt key value := by
  obtain ⟨ext, childNZ, childTree, childRep, bound, update⟩ := changed
  let row := s.nodes parent
  let bit := row.bit
  let sib := siblingOf row key
  let old := selected row key
  have raw : middle.nodes parent = s.nodes parent := ext.2 parent live.1 live.2
  have oldRead : allocatedPrefix s parent = some (ancestorNode row.key bit key old sib) := by
    have nonzero : (s.nodes parent).bit ≠ 0 := Nat.ne_of_gt positive
    cases route : key.testBit ((s.nodes parent).bit - 1) <;>
      simp [allocatedPrefix, live, StorageNode.decode, nonzero, ancestorNode, old, sib,
        selected, siblingOf, bit, row, route]
  have joined :
      RowsExtend middle t ∧ rebuilt ≠ 0 ∧ ∃ first,
        allocatedPrefix t rebuilt = some (ancestorNode first bit key child sib) ∧
        ∃ tree, Represents (allocatedPrefix t) rebuilt tree := by
    cases route : key.testBit ((s.nodes parent).bit - 1)
    · have eq : joinUpdate middle child sib = some (rebuilt, t) := by
        simpa [popParent, raw, rebuildAncestor, route, sib, row] using success
      have split : ((middle.nodes child).key ^^^ (middle.nodes sib).key).log2 + 1 = bit := by
        rw [Nat.xor_comm]
        exact rowSplit
      obtain ⟨step, nz, read⟩ := joinAt childNZ siblingNZ positive width split eq
      exact ⟨step, nz, _, by simpa [ancestorNode, bit, row, route] using read, _,
        .branch nz positive read (representsFrame step.frame childRep)
          (representsFrame (ext.thenExtend step).frame siblingRep)⟩
    · have eq : joinUpdate middle sib child = some (rebuilt, t) := by
        simpa [popParent, raw, rebuildAncestor, route, sib, row] using success
      obtain ⟨step, nz, read⟩ := joinAt siblingNZ childNZ positive width rowSplit eq
      exact ⟨step, nz, _, by simpa [ancestorNode, bit, row, route] using read, _,
        .branch nz positive read (representsFrame (ext.thenExtend step).frame siblingRep)
          (representsFrame step.frame childRep)⟩
  obtain ⟨step, nz, first, read, tree, represented⟩ := joined
  have allRows := ext.thenExtend step
  refine ⟨allRows, nz, tree, represented, max tree.height (max siblingTree.height bound + 1),
    fun fuel enough => ⟨Nat.le_trans (Nat.le_max_left _ _) enough, ?_⟩⟩
  cases fuel with
  | zero => omega
  | succ fuel =>
    have child := update fuel (by omega)
    exact (lookupRebuiltAncestor allRows.frame (Nat.ne_of_gt live.1) oldRead siblingRep
      prefixOk separated (by omega)
      (fun q => (lookupFrame step.frame childRep q (extra := 0) child.1).1.trans (child.2 q))
      (Or.inl ⟨nz, read⟩)).1

-- Chronological interpretation of the pops, with the next pop at the head.
def runPops (key : Nat) : List Nat → Nat × DecodedStore → Option (Nat × DecodedStore)
  | [], current => some current
  | parent :: tail, current => do
      let next ← popParent key parent current
      runPops key tail next

private theorem runPopsAppend (key : Nat) (left right : List Nat)
    (current : Nat × DecodedStore) :
    runPops key (left ++ right) current =
      (runPops key left current).bind (runPops key right) := by
  induction left generalizing current with
  | nil => rfl
  | cons head tail ih =>
    cases h : popParent key head current with
    | none => simp [runPops, h]
    | some next => simp [runPops, h, ih]

theorem rebuildPath_is_reverse_descent_stack (key : Nat) (path : List Nat)
    (current : Nat × DecodedStore) :
    rebuildPath key path current = runPops key path.reverse current := by
  induction path with
  | nil => rfl
  | cons parent tail ih =>
    simp only [rebuildPath, List.reverse_cons, runPopsAppend, ← ih]
    cases rebuildPath key tail current <;> simp [runPops]

theorem pop_rereads_descended_parent {s middle : DecodedStore}
    {key parent child stop : Nat} {tail : List Nat}
    (descent : Descent s key parent (parent :: tail) stop)
    (live : 0 < parent ∧ parent ≤ s.lastId)
    (frame : RowsExtend s middle) :
    Descent s key (selected (s.nodes parent) key) tail stop ∧
    middle.nodes parent = s.nodes parent ∧
    popParent key parent (child, middle) =
      rebuildAncestor middle (s.nodes parent).bit key child (siblingOf (s.nodes parent) key) := by
  cases descent with
  | push _ deeper =>
    have raw := frame.2 parent live.1 live.2
    exact ⟨deeper, raw, by simp [popParent, raw]⟩

-- The local Patricia obligations are separate from control flow and success.
-- The split equation concerns the two representative rows actually read by _join.
def RebuildConditions (s : DecodedStore) (key : Nat) (seed : Nat × DecodedStore) :
    List Nat → Prop
  | [] => True
  | parent :: tail =>
    let row := s.nodes parent
    let sib := siblingOf row key
    (0 < parent ∧ parent ≤ s.lastId) ∧ row.bit < 2 ^ 16 ∧ sib ≠ 0 ∧
    (∃ tree siblingKey, Represents (allocatedPrefix s) sib tree ∧
      SubtreePrefix (allocatedPrefix s) sib (row.bit - 1) siblingKey ∧
      siblingKey.testBit (row.bit - 1) ≠ key.testBit (row.bit - 1)) ∧
    (∀ child middle, rebuildPath key tail seed = some (child, middle) →
      ((middle.nodes sib).key ^^^ (middle.nodes child).key).log2 + 1 = row.bit) ∧
    RebuildConditions s key seed tail

theorem descentRebuildChange {s seedStore t : DecodedStore}
    {root stop key value seedRoot new : Nat} {path : List Nat}
    (descent : Descent s key root path stop)
    (stopConditions : StopConditions s key stop)
    (seedSuccess : insertAtStop s stop key value = some (seedRoot, seedStore))
    (conditions : RebuildConditions s key (seedRoot, seedStore) path)
    (success : rebuildPath key path (seedRoot, seedStore) = some (new, t)) :
    Change s t root new key value := by
  induction descent generalizing new t with
  | stop stopped =>
    change some (seedRoot, seedStore) = some (new, t) at success
    cases success
    exact insertAtStopChange stopped stopConditions seedSuccess
  | @push parent _ tail goes deeper ih =>
    obtain ⟨live, width, sibNZ, ⟨tree, rep, represented, pref, separated⟩, split, rest⟩ :=
      conditions
    have positive : 0 < (s.nodes parent).bit := by
      exact Nat.pos_of_ne_zero (fun zero => goes (Or.inr (Or.inl zero)))
    cases h : rebuildPath key tail (seedRoot, seedStore) with
    | none => simp [rebuildPath, h] at success
    | some result =>
      obtain ⟨child, middle⟩ := result
      have childChange := ih stopConditions seedSuccess rest h
      exact rebuildOne live positive width sibNZ represented pref separated childChange
        (split child middle h) (by simpa [rebuildPath, h] using success)

-- This is the nonzero-value Solidity set path; the list bound connects it
-- to the fixed-size memory buffer. The theorem covers all queries at once.
theorem successfulInsertionPreservesPointLookups {s seedStore t : DecodedStore}
    {root stop key value seedRoot new : Nat} {path : List Nat}
    (_insert : value ≠ 0) (_fitsBuffer : path.length ≤ 256)
    (descent : Descent s key root path stop)
    (stopConditions : StopConditions s key stop)
    (seedSuccess : insertAtStop s stop key value = some (seedRoot, seedStore))
    (conditions : RebuildConditions s key (seedRoot, seedStore) path)
    (success : runPops key path.reverse (seedRoot, seedStore) = some (new, t)) :
    RowsExtend s t ∧ ∃ bound, ∀ fuel, bound ≤ fuel →
      lookup (allocatedPrefix t) key fuel new = some value ∧
      ∀ q, q ≠ key → lookup (allocatedPrefix t) q fuel new =
        lookup (allocatedPrefix s) q fuel root := by
  rw [← rebuildPath_is_reverse_descent_stack] at success
  obtain ⟨frame, _, _, _, bound, same⟩ :=
    descentRebuildChange descent stopConditions seedSuccess conditions success
  refine ⟨frame, bound, fun fuel enough => ⟨?_, ?_⟩⟩
  · simpa using (same fuel enough).2 key
  · intro q distinct
    simpa [distinct] using (same fuel enough).2 q

#print axioms pop_rereads_descended_parent
#print axioms rebuildPath_is_reverse_descent_stack
#print axioms successfulInsertionPreservesPointLookups

end Inv16FreshRoot
