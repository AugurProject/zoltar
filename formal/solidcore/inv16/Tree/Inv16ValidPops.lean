import Inv16PathComposition
import Inv16AncestorSplit

set_option warningAsError true

namespace Inv16FreshRoot

-- As in the structural join model, each child fits through the
-- parent's split. Valid additionally records the routing polarity.
inductive ValidPatricia (s : Store) : Nat → Nat → Nat → Prop where
  | leaf {id k v} : id ≠ 0 → s id = some (.leaf k v) → k < 2 ^ 256 →
      ValidPatricia s id k 0
  | branch {id a b split l r lb rb} :
      id ≠ 0 → s id = some (.branch a (split + 1) l r) →
      ValidPatricia s l a lb → ValidPatricia s r b rb →
      lb ≤ split → rb ≤ split → a.testBit split = false → b.testBit split = true →
      SharesPrefix (split + 1) a b → split < 256 →
      ValidPatricia s id a (split + 1)

def ValidInput (s : DecodedStore) (id : Nat) : Prop :=
  id = 0 ∨ ∃ rep bit, ValidPatricia (allocatedPrefix s) id rep bit

private theorem validView {s id k bit} (h : ValidPatricia s id k bit) :
    id ≠ 0 ∧ k < 2 ^ 256 ∧ bit ≤ 256 ∧
      ∃ tree, Represents s id tree ∧ SubtreePrefix s id bit k := by
  induction h with
  | leaf nz read width =>
      refine ⟨nz, width, by omega, .leaf, .leaf nz read, ?_⟩
      intro q reach i _
      cases reach <;> simp_all
  | branch nz read _ _ lb rb _ _ agree width il ir =>
      obtain ⟨_, kw, _, lt, lr, lp⟩ := il
      obtain ⟨_, _, _, rt, rr, rp⟩ := ir
      refine ⟨nz, kw, by omega, .branch lt rt, .branch nz (by omega) read lr rr, ?_⟩
      intro q reach i hi
      cases reach with
      | leaf _ other => simp_all
      | left _ other child =>
          rw [read] at other
          cases other
          exact lp q child i (by omega)
      | right _ other child =>
          rw [read] at other
          cases other
          exact (rp q child i (by omega)).trans (agree i hi)

private theorem validFrame {s t id k bit} (f : FreshExtension s t)
    (h : ValidPatricia s id k bit) : ValidPatricia t id k bit := by
  induction h with
  | leaf nz rd width => exact .leaf nz (f _ _ rd) width
  | branch nz rd _ _ lb rb sideL sideR agree width il ir =>
      exact .branch nz (f _ _ rd) il ir lb rb sideL sideR agree width

private theorem rawRead {s id node} (h : allocatedPrefix s id = some node) :
    (0 < id ∧ id ≤ s.lastId) ∧ (s.nodes id).decode = node := by
  by_cases live : 0 < id ∧ id ≤ s.lastId
  · exact ⟨live, by simpa [allocatedPrefix, live] using h⟩
  · simp [allocatedPrefix, live] at h

private theorem rawBranch {s id a split l r}
    (h : allocatedPrefix s id = some (.branch a (split + 1) l r)) :
    (0 < id ∧ id ≤ s.lastId) ∧ (s.nodes id).key = a ∧
      (s.nodes id).bit = split + 1 ∧ (s.nodes id).left = l ∧ (s.nodes id).right = r := by
  obtain ⟨live, read⟩ := rawRead h
  by_cases zero : (s.nodes id).bit = 0
  · simp [StorageNode.decode, zero] at read
  · exact ⟨live, by simpa [StorageNode.decode, zero] using read⟩

private theorem rawValid {s id k bit} (h : ValidPatricia (allocatedPrefix s) id k bit) :
    (0 < id ∧ id ≤ s.lastId) ∧ (s.nodes id).key = k ∧ (s.nodes id).bit = bit := by
  cases h with
  | leaf _ rd _ =>
      obtain ⟨live, read⟩ := rawRead rd
      by_cases zero : (s.nodes id).bit = 0
      · exact ⟨live, (by simp [StorageNode.decode, zero] at read; exact read.1), zero⟩
      · simp [StorageNode.decode, zero] at read
  | branch _ rd _ _ _ _ _ _ _ _ =>
      obtain ⟨live, key, bit, _, _⟩ := rawBranch rd
      exact ⟨live, key, bit⟩

private theorem extendFrame {s t} (h : RowsExtend s t) :
    FreshExtension (allocatedPrefix s) (allocatedPrefix t) := by
  intro id node rd
  obtain ⟨⟨positive, live⟩, decoded⟩ := rawRead rd
  simp [allocatedPrefix, positive, Nat.le_trans live h.1, h.2 id positive live, decoded]

private theorem extendTrans {s t u} (a : RowsExtend s t) (b : RowsExtend t u) : RowsExtend s u :=
  ⟨Nat.le_trans a.1 b.1, fun id pos live => (b.2 id pos (Nat.le_trans live a.1)).trans (a.2 id pos live)⟩

private theorem allocFacts {s t id row} (h : allocate s row = some (id, t)) :
    RowsExtend s t ∧ id ≠ 0 ∧ allocatedPrefix t id = some row.decode := by
  by_cases room : s.lastId + 1 < 2 ^ 64
  · simp [allocate, checkedIncrement, room] at h
    obtain ⟨rfl, rfl⟩ := h
    refine ⟨⟨Nat.le_succ _, ?_⟩, by omega, by simp [allocatedPrefix]⟩
    intro i _ live
    simp [show i ≠ s.lastId + 1 by omega]
  · simp [allocate, checkedIncrement, room] at h

private theorem xorPrefix (a b cutoff : Nat) :
    SharesPrefix cutoff a b ↔ a ^^^ b < 2 ^ cutoff := by
  constructor
  · intro sameBits
    by_cases zero : a ^^^ b = 0
    · simp [zero, Nat.two_pow_pos]
    apply (Nat.log2_lt zero).mp
    apply Nat.lt_of_not_ge
    intro ge
    have top := Nat.testBit_log2 zero
    rw [Nat.testBit_xor, sameBits _ ge] at top
    simp at top
  · intro lt i hi
    have hz := Nat.testBit_lt_two_pow (Nat.lt_of_lt_of_le lt (Nat.pow_le_pow_right (by decide) hi))
    rw [Nat.testBit_xor] at hz
    cases ha : a.testBit i <;> cases hb : b.testBit i <;> simp_all

private theorem splitExact {a b i : Nat} (agree : SharesPrefix (i + 1) a b)
    (diff : a.testBit i ≠ b.testBit i) : (a ^^^ b).log2 = i := by
  have high : (a ^^^ b).testBit i = true := by
    rw [Nat.testBit_xor]
    cases ha : a.testBit i <;> cases hb : b.testBit i <;> simp_all
  have nz : a ^^^ b ≠ 0 := by intro z; simp [z] at high
  have upper := (Nat.log2_lt nz).mpr ((xorPrefix a b (i + 1)).mp agree)
  have lower : i ≤ (a ^^^ b).log2 := by
    apply Nat.le_of_not_gt
    intro lt
    have low := Nat.testBit_lt_two_pow ((Nat.log2_lt nz).mp lt)
    simp_all
  omega

private theorem numericSides {a b i : Nat} (lt : a < b)
    (agree : SharesPrefix (i + 1) a b)
    (diff : a.testBit i ≠ b.testBit i) :
    a.testBit i = false ∧ b.testBit i = true := by
  have top : a / 2 ^ (i + 1) = b / 2 ^ (i + 1) := by
    apply Nat.eq_of_testBit_eq
    intro j
    simpa [Nat.testBit_div_two_pow] using (agree (j + (i + 1)) (by omega)).symm
  have order : a / 2 ^ i ≤ b / 2 ^ i := Nat.div_le_div_right (Nat.le_of_lt lt)
  rw [Nat.pow_succ, ← Nat.div_div_eq_div_mul, ← Nat.div_div_eq_div_mul] at top
  cases ha : a.testBit i <;> cases hb : b.testBit i <;> simp_all
  rw [Nat.testBit_eq_decide_div_mod_eq] at ha hb
  have odd := of_decide_eq_true ha
  have even := of_decide_eq_false hb
  omega

private theorem joinValid {s t l r id a b i lb rb}
    (left : ValidPatricia (allocatedPrefix s) l a lb)
    (right : ValidPatricia (allocatedPrefix s) r b rb)
    (lh : lb ≤ i) (rh : rb ≤ i) (ls : a.testBit i = false) (rs : b.testBit i = true)
    (agree : SharesPrefix (i + 1) a b) (width : i < 256)
    (h : joinUpdate s l r = some (id,t)) :
    RowsExtend s t ∧ ValidPatricia (allocatedPrefix t) id a (i + 1) := by
  have split := splitExact agree (by simp [ls, rs])
  have lk := (rawValid left).2.1
  have rk := (rawValid right).2.1
  have fits : i + 1 < 2 ^ 16 := by omega
  simp only [joinUpdate, ite_eq_right (validView left).1, ite_eq_right (validView right).1,
    lk, rk, split, Nat.mod_eq_of_lt fits] at h
  obtain ⟨ext, nz, rd⟩ := allocFacts h
  exact ⟨ext, .branch nz (by simpa [StorageNode.decode] using rd)
    (validFrame (extendFrame ext) left) (validFrame (extendFrame ext) right)
    lh rh ls rs agree width⟩


private theorem seedLeaf {s t id key value} (kw : key < 2 ^ 256)
    (h : leafUpdate s key value = some (id,t)) :
    RowsExtend s t ∧ ValidPatricia (allocatedPrefix t) id key 0 := by
  obtain ⟨ext, nz, rd⟩ := allocFacts h
  exact ⟨ext, .leaf nz (by simpa [StorageNode.decode] using rd) kw⟩

private theorem seedOccupied {s t old new rep bit key value}
    (valid : ValidPatricia (allocatedPrefix s) old rep bit)
    (kw : key < 2 ^ 256) (stop : stopsHere s key old)
    (success : insertAtStop s old key value = some (new,t)) :
    StopConditions s key old ∧ RowsExtend s t ∧
    ∃ a b, ValidPatricia (allocatedPrefix t) new a b ∧ SharesPrefix b a key ∧
      ∀ cap, bit ≤ cap → SharesPrefix cap rep key → b ≤ cap := by
  obtain ⟨nz, rwid, _, tree, represented, pref⟩ := validView valid
  obtain ⟨live, rk, rb⟩ := rawValid valid
  cases h : leafUpdate s key value with
  | none => simp [insertAtStop, h] at success
  | some result =>
    obtain ⟨fresh, middle⟩ := result
    obtain ⟨ext, leaf⟩ := seedLeaf kw h
    by_cases same : rep = key
    · have oldLeaf : ∃ v, allocatedPrefix s old = some (.leaf key v) := by
        cases valid with
        | leaf _ rd _ => exact ⟨_, by simpa [same] using rd⟩
        | branch _ _ _ _ _ _ _ _ _ _ => simp [stopsHere, nz, rk, rb, same] at stop
      obtain ⟨v, rd⟩ := oldLeaf
      simp [insertAtStop, h, rk, same] at success
      obtain ⟨rfl,rfl⟩ := success
      exact ⟨.replace rd, ext, key, 0, leaf, fun _ _ => rfl, fun _ _ _ => Nat.zero_le _⟩
    · let i := (rep ^^^ key).log2
      have nzX : rep ^^^ key ≠ 0 := by
        intro z
        apply same
        apply Nat.eq_of_testBit_eq
        intro j
        have eq := congrArg (fun n => Nat.testBit n j) z
        change (rep ^^^ key).testBit j = (0 : Nat).testBit j at eq
        rw [Nat.testBit_xor] at eq
        cases ha : rep.testBit j <;> cases hb : key.testBit j <;> simp_all
      have width : i < 256 := (Nat.log2_lt nzX).mpr (Nat.xor_lt_two_pow rwid kw)
      have bitLe : bit ≤ i := by
        rcases stop with zero | zero | ⟨_, le⟩
        · exact False.elim (nz zero)
        · rw [rb] at zero
          omega
        · simpa [rk, rb, i] using le
      have agree : SharesPrefix (i + 1) rep key := (xorPrefix _ _ _).mpr
        ((Nat.log2_lt nzX).mp (Nat.lt_succ_self _))
      have sep : rep.testBit i ≠ key.testBit i := by
        intro equal
        have high := Nat.testBit_log2 nzX
        change (rep ^^^ key).testBit i = true at high
        simp [Nat.testBit_xor, equal] at high
      have bound (cap : Nat) (_ : bit ≤ cap) (fits : SharesPrefix cap rep key) : i + 1 ≤ cap :=
        (Nat.log2_lt nzX).mpr ((xorPrefix _ _ _).mp fits)
      have oldAfter := validFrame (extendFrame ext) valid
      have stopFacts : StopConditions s key old :=
        .splice nz live.2 represented (by simpa [rk, rb] using pref)
          (by simpa [rk] using same) (by rw [rk]; change i + 1 < 2 ^ 16; omega)
      simp only [insertAtStop, h, rk, nz, same, or_self, ite_false] at success
      by_cases less : key < rep
      · obtain ⟨ls, rs⟩ := numericSides less (fun j hj => (agree j hj).symm) (Ne.symm sep)
        obtain ⟨step, result⟩ := joinValid leaf oldAfter (Nat.zero_le i) bitLe ls rs
          (fun j hj => (agree j hj).symm) width (by simpa [less] using success)
        exact ⟨stopFacts, extendTrans ext step, key, i + 1, result, fun _ _ => rfl, bound⟩
      · obtain ⟨ls, rs⟩ := numericSides (by omega : rep < key) agree sep
        obtain ⟨step, result⟩ := joinValid oldAfter leaf bitLe (Nat.zero_le i) ls rs
          agree width (by simpa [less] using success)
        exact ⟨stopFacts, extendTrans ext step, rep, i + 1, result, agree, bound⟩


private theorem descentAbove {s key id rep i}
    (rk : (s.nodes id).key = rep) (rb : (s.nodes id).bit = i + 1)
    (go : ¬ stopsHere s key id) : SharesPrefix (i + 1) rep key := by
  apply (xorPrefix _ _ _).mpr
  by_cases z : rep ^^^ key = 0
  · simp [z, Nat.two_pow_pos]
  · apply (Nat.log2_lt z).mp
    apply Nat.lt_of_not_ge
    intro ge
    exact go (Or.inr (Or.inr (by simpa [rk, rb] using And.intro z ge)))

private theorem extendAtSplit {a key i}
    (above : SharesPrefix (i + 1) a key) (atBit : key.testBit i = a.testBit i) :
    SharesPrefix i a key := by
  intro j hj
  by_cases eq : j = i
  · simpa [eq] using atBit
  · exact above j (by omega)

-- At every tail result we retain the inserted key's prefix in the
-- rebuilt subtree. The cap is instantiated at the next parent's split.
private theorem occupiedPath {s seedStore root stop key value seedRoot rep bit}
    {path : List Nat}
    (descent : Descent s key root path stop)
    (valid : ValidPatricia (allocatedPrefix s) root rep bit)
    (kw : key < 2 ^ 256)
    (seed : insertAtStop s stop key value = some (seedRoot, seedStore)) :
    StopConditions s key stop ∧ RebuildConditions s key (seedRoot, seedStore) path ∧
    ∀ new t, rebuildPath key path (seedRoot, seedStore) = some (new,t) →
    RowsExtend s t ∧ ∃ a b, ValidPatricia (allocatedPrefix t) new a b ∧
      SharesPrefix b a key ∧ ∀ cap, bit ≤ cap → SharesPrefix cap rep key → b ≤ cap := by
  induction descent generalizing rep bit with
  | stop stopped =>
      obtain ⟨st, ext, result⟩ := seedOccupied valid kw stopped seed
      refine ⟨st, trivial, fun new t success => ?_⟩
      change some (seedRoot, seedStore) = some (new,t) at success
      cases success
      exact ⟨ext, result⟩
  | @push parent stop tail go deeper ih =>
      cases valid with
      | leaf _ rd kwOld =>
          have raw := rawValid (ValidPatricia.leaf ‹parent ≠ 0› rd kwOld)
          exact False.elim (go (Or.inr (Or.inl raw.2.2)))
      | @branch _ a b i l r lb rb nz rd left right lBound rBound ls rs agree width =>
          obtain ⟨live, rk, rawBit, rawL, rawR⟩ := rawBranch rd
          have above := descentAbove rk rawBit go
          have aboveRight : SharesPrefix (i + 1) b key :=
            fun j hj => (above j hj).trans (agree j hj).symm
          have bitIndex : (s.nodes parent).bit - 1 = i := by omega
          -- Stop and sibling obligations are unconditional. A split is
          -- required whenever the inner tail has produced a subtree, even
          -- if allocating this parent or a later parent fails.
          have conditions {sib sr sb : Nat}
              (sibEq : siblingOf (s.nodes parent) key = sib)
              (sibValid : ValidPatricia (allocatedPrefix s) sib sr sb)
              (sibBound : sb ≤ i) (opposite : sr.testBit i ≠ key.testBit i)
              (rest : RebuildConditions s key (seedRoot, seedStore) tail)
              (split : ∀ child middle, rebuildPath key tail (seedRoot, seedStore) =
                some (child,middle) →
                ((middle.nodes sib).key ^^^ (middle.nodes child).key).log2 = i) :
              RebuildConditions s key (seedRoot, seedStore) (parent :: tail) := by
            obtain ⟨sibNZ, _, _, tree, represented, pref⟩ := validView sibValid
            refine ⟨live, by omega, by simpa [sibEq] using sibNZ, ?_, ?_, rest⟩
            · rw [sibEq, bitIndex]
              exact ⟨tree, sr, represented,
                fun q reach j hj => pref q reach j (Nat.le_trans sibBound hj), opposite⟩
            · intro c m eq
              simp [sibEq, split c m eq, rawBit]
          have finish {sib sr sb cr cb child : Nat} {middle : DecodedStore}
              (sibValid : ValidPatricia (allocatedPrefix s) sib sr sb)
              (childValid : ValidPatricia (allocatedPrefix middle) child cr cb)
              (ext : RowsExtend s middle) (split : (sr ^^^ cr).log2 = i) :
              ((middle.nodes sib).key ^^^ (middle.nodes child).key).log2 = i := by
            rw [(rawValid (validFrame (extendFrame ext) sibValid)).2.1,
              (rawValid childValid).2.1]
            exact split
          cases route : key.testBit i with
          | false =>
              have sel : selected (s.nodes parent) key = l := by
                simp [selected, bitIndex, route, rawL]
              have sib : siblingOf (s.nodes parent) key = r := by
                simp [siblingOf, bitIndex, route, rawR]
              obtain ⟨st, rest, childResult⟩ := ih (by simpa [sel] using left) seed
              have localFacts child middle
                  (h : rebuildPath key tail (seedRoot, seedStore) = some (child,middle)) :
                  ((middle.nodes r).key ^^^ (middle.nodes child).key).log2 = i ∧
                  ∀ new t, popParent key parent (child,middle) = some (new,t) →
                    RowsExtend s t ∧ ∃ out, ValidPatricia (allocatedPrefix t) new out (i + 1) ∧
                      SharesPrefix (i + 1) out key := by
                obtain ⟨ext, cr, cb, cv, cp, cap⟩ := childResult child middle h
                have cbLe := cap i lBound (extendAtSplit above (route.trans ls.symm))
                have cs : cr.testBit i = false := (cp i cbLe).symm.trans route
                have shared : SharesPrefix (i + 1) cr b := fun j hj =>
                  (aboveRight j hj).symm.trans (cp j (by omega))
                refine ⟨finish right cv ext
                  (by rw [Nat.xor_comm]; exact splitExact shared (by simp [cs, rs])), ?_⟩
                intro new t pop
                have retained := ext.2 parent live.1 live.2
                have join : joinUpdate middle child r = some (new,t) := by
                  simpa [popParent, retained, rebuildAncestor, bitIndex, sib, route] using pop
                obtain ⟨step, rebuilt⟩ :=
                  joinValid cv (validFrame (extendFrame ext) right) cbLe rBound cs rs shared width join
                exact ⟨extendTrans ext step, cr, rebuilt, fun j hj => cp j (by omega)⟩
              refine ⟨st, conditions sib right rBound (by simp [rs, route]) rest
                (fun child middle h => (localFacts child middle h).1), ?_⟩
              intro new t success
              cases h : rebuildPath key tail (seedRoot, seedStore) with
              | none => simp [rebuildPath, h] at success
              | some pair =>
                  obtain ⟨child,middle⟩ := pair
                  obtain ⟨ext, out, rebuilt, pref⟩ :=
                    (localFacts child middle h).2 new t (by simpa [rebuildPath, h] using success)
                  exact ⟨ext, out, i + 1, rebuilt, pref, fun _ le _ => le⟩
          | true =>
              have sel : selected (s.nodes parent) key = r := by
                simp [selected, bitIndex, route, rawR]
              have sib : siblingOf (s.nodes parent) key = l := by
                simp [siblingOf, bitIndex, route, rawL]
              obtain ⟨st, rest, childResult⟩ := ih (by simpa [sel] using right) seed
              have localFacts child middle
                  (h : rebuildPath key tail (seedRoot, seedStore) = some (child,middle)) :
                  ((middle.nodes l).key ^^^ (middle.nodes child).key).log2 = i ∧
                  ∀ new t, popParent key parent (child,middle) = some (new,t) →
                    RowsExtend s t ∧ ∃ out, ValidPatricia (allocatedPrefix t) new out (i + 1) ∧
                      SharesPrefix (i + 1) out key := by
                obtain ⟨ext, cr, cb, cv, cp, cap⟩ := childResult child middle h
                have cbLe := cap i rBound (extendAtSplit aboveRight (route.trans rs.symm))
                have cs : cr.testBit i = true := (cp i cbLe).symm.trans route
                have shared : SharesPrefix (i + 1) rep cr := fun j hj =>
                  (cp j (by omega)).symm.trans (above j hj)
                refine ⟨finish left cv ext (splitExact shared (by simp [ls, cs])), ?_⟩
                intro new t pop
                have retained := ext.2 parent live.1 live.2
                have join : joinUpdate middle l child = some (new,t) := by
                  simpa [popParent, retained, rebuildAncestor, bitIndex, sib, route] using pop
                obtain ⟨step, rebuilt⟩ :=
                  joinValid (validFrame (extendFrame ext) left) cv lBound cbLe ls cs shared width join
                exact ⟨extendTrans ext step, rep, rebuilt, above⟩
              refine ⟨st, conditions sib left lBound (by simp [ls, route]) rest
                (fun child middle h => (localFacts child middle h).1), ?_⟩
              intro new t success
              cases h : rebuildPath key tail (seedRoot, seedStore) with
              | none => simp [rebuildPath, h] at success
              | some pair =>
                  obtain ⟨child,middle⟩ := pair
                  obtain ⟨ext, out, rebuilt, pref⟩ :=
                    (localFacts child middle h).2 new t (by simpa [rebuildPath, h] using success)
                  exact ⟨ext, out, i + 1, rebuilt, pref, fun _ le _ => le⟩

-- Every reached pop has the old split before it attempts allocation.
-- Successful completion also returns a valid tree for the next update.
theorem validInputDischargesReversePops {s seedStore root stop key value seedRoot}
    {path : List Nat}
    (valid : ValidInput s root) (kw : key < 2 ^ 256)
    (descent : Descent s key root path stop)
    (seed : insertAtStop s stop key value = some (seedRoot, seedStore)) :
    StopConditions s key stop ∧ RebuildConditions s key (seedRoot, seedStore) path ∧
    ∀ new t, runPops key path.reverse (seedRoot, seedStore) = some (new,t) →
      RowsExtend s t ∧ ∃ a b, ValidPatricia (allocatedPrefix t) new a b ∧ SharesPrefix b a key := by
  rcases valid with zero | ⟨rep, bit, tree⟩
  · subst root
    cases descent with
    | stop _ =>
        have h : leafUpdate s key value = some (seedRoot,seedStore) := by
          cases h : leafUpdate s key value with
          | none => simp [insertAtStop, h] at seed
          | some pair =>
              cases pair
              simpa [insertAtStop, h] using seed
        obtain ⟨ext, leaf⟩ := seedLeaf kw h
        refine ⟨.empty, trivial, fun new t success => ?_⟩
        change some (seedRoot, seedStore) = some (new,t) at success
        cases success
        exact ⟨ext, key, 0, leaf, fun _ _ => rfl⟩
    | push goes _ => exact False.elim (goes (Or.inl rfl))
  · obtain ⟨st, conditions, rebuiltResult⟩ := occupiedPath descent tree kw seed
    refine ⟨st, conditions, fun new t success => ?_⟩
    rw [← rebuildPath_is_reverse_descent_stack] at success
    obtain ⟨ext, a, b, rebuilt, pref, _⟩ := rebuiltResult new t success
    exact ⟨ext, a, b, rebuilt, pref⟩

theorem validInputReversePopsChange {s seedStore t root stop key value seedRoot new}
    {path : List Nat}
    (valid : ValidInput s root) (kw : key < 2 ^ 256)
    (descent : Descent s key root path stop)
    (seed : insertAtStop s stop key value = some (seedRoot, seedStore))
    (success : runPops key path.reverse (seedRoot, seedStore) = some (new,t)) :
    Change s t root new key value := by
  obtain ⟨st, conditions, _⟩ := validInputDischargesReversePops valid kw descent seed
  rw [← rebuildPath_is_reverse_descent_stack] at success
  exact descentRebuildChange descent st seed conditions success

#print axioms validInputDischargesReversePops
#print axioms validInputReversePopsChange

end Inv16FreshRoot
