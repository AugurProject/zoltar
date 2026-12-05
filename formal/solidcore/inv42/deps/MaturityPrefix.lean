import MaturityLeaf

namespace MaturityPrefix

open MaturityLeaf
open SolidCore.Solidity

-- Check the matched, nonterminal arm, including the guard that bypasses it.
def hasBranchPrefix : Stmt → Bool
  | .block [.whileLoop (.binary .ne (.ident "root") (.literal (.number "0")))
      (.block [
        .varDecl _ (some (.index (.member (.ident "self") "nodes")
          (.call (.typeName (.uint 48)) [.positional (.ident "root")]))),
        .varDecl _ (some (.member (.ident "node") "path")),
        .varDecl _ (some (.call (.ident "_key") [.positional (.ident "path")])),
        .varDecl _ (some (.call (.ident "_level") [.positional (.ident "path")])),
        .ifElse (.binary .boolOr (.binary .eq (.ident "level") (.literal (.number "0")))
          (.binary .ne
            (.binary .shr (.ident "cutoff") (.binary .mul (.literal (.number "2")) (.ident "level")))
            (.binary .shr (.ident "key") (.binary .mul (.literal (.number "2")) (.ident "level")))))
          _ none,
        .varDecl _ (some (.call (.ident "_digit")
          [.positional (.ident "cutoff"), .positional (.ident "level")])),
        .forLoop (some (.varDecl _ (some (.literal (.number "0")))))
          (some (.binary .lt (.ident "earlier") (.ident "digit")))
          (some (.unary .preIncrement (.ident "earlier")))
          (.block [
            .varDecl _ (some (.index (.member (.ident "self") "nodes")
              (.call (.ident "_child") [.positional (.ident "path"), .positional (.ident "earlier")]))),
            .unchecked (.block [
              .expr (.assign (.ident "units") .addAssign (.member (.ident "sibling") "units")),
              .expr (.assign (.ident "correction") .addAssign (.member (.ident "sibling") "correction"))])]),
        .expr (.assign (.ident "root") .assign
          (.call (.ident "_child") [.positional (.ident "path"), .positional (.ident "digit")]))])] => true
  | _ => false

theorem importedBranchPrefix : hasBranchPrefix Imported.prefixBody = true := rfl

theorem plus_assoc (a b c : Amounts) : (a.plus b).plus c = a.plus (b.plus c) := by
  cases a; cases b; cases c
  simp [Amounts.plus, BitVec.add_assoc]

theorem plus_comm (a b : Amounts) : a.plus b = b.plus a := by
  cases a; cases b
  simp [Amounts.plus, BitVec.add_comm]

private theorem move_delta (a b delta : Amounts) :
    (a.plus delta).plus b = (a.plus b).plus delta := by
  rw [plus_assoc, plus_comm delta b, ← plus_assoc]

def earlier (cache : Nat → Amounts) (acc : Amounts) : Nat → Amounts
  | 0 => acc
  | digit + 1 => (earlier cache acc digit).plus (cache digit)

theorem earlier_replace (old next : Nat → Amounts) (acc delta : Amounts)
    (changed digit : Nat)
    (siblings : ∀ i, i < digit → i ≠ changed → next i = old i)
    (cacheDelta : next changed = (old changed).plus delta) :
    earlier next acc digit =
      (earlier old acc digit).plus (if changed < digit then delta else zero) := by
  induction digit with
  | zero => simp [earlier]
  | succ digit ih =>
    have prefixFrame : ∀ i, i < digit → i ≠ changed → next i = old i :=
      fun i below => siblings i (by omega)
    specialize ih prefixFrame
    by_cases atChanged : digit = changed
    · subst digit
      simp [earlier, ih, cacheDelta, plus_assoc]
    · have range : changed < digit + 1 ↔ changed < digit := by omega
      rw [earlier, earlier, ih, siblings digit (by omega) atChanged, if_congr range rfl rfl, move_delta]

def oneLevel (cache equalPrefix : Nat → Amounts) (acc : Amounts) (digit : Nat) : Amounts :=
  (earlier cache acc digit).plus (equalPrefix digit)

-- The continuation is its inclusive prefix evaluated with zero input accumulator.
-- delta describes the whole selected child and partialDelta its contribution at cutoff.
theorem oneLevel_replace (oldCache nextCache oldPrefix nextPrefix : Nat → Amounts)
    (acc delta partialDelta : Amounts) (changed digit : Nat)
    (siblingCache : ∀ i, i < digit → i ≠ changed → nextCache i = oldCache i)
    (siblingPrefix : digit ≠ changed → nextPrefix digit = oldPrefix digit)
    (selectedCache : nextCache changed = (oldCache changed).plus delta)
    (selectedPrefix : digit = changed → nextPrefix digit = (oldPrefix digit).plus partialDelta) :
    oneLevel nextCache nextPrefix acc digit =
      (oneLevel oldCache oldPrefix acc digit).plus
        (if digit < changed then zero else if digit = changed then partialDelta else delta) := by
  unfold oneLevel
  rw [earlier_replace oldCache nextCache acc delta changed digit siblingCache selectedCache]
  rcases Nat.lt_trichotomy digit changed with before | equal | after
  · have ne : digit ≠ changed := by omega
    rw [siblingPrefix ne]
    simp [before, show ¬ changed < digit by omega]
  · subst digit
    rw [selectedPrefix rfl]
    simp [plus_assoc]
  · have ne : digit ≠ changed := by omega
    rw [siblingPrefix ne]
    simp [after, show ¬ digit < changed by omega, ne, move_delta]


def child (n : Node) (i : Nat) : Id := n.path.extractLsb' (48 * i) 48

def radixDigit (key : Key) (level : Nat) : Nat :=
  (key.toNat >>> (2 * (level - 1))) % 4

def high (key : Key) (level : Nat) : Nat := key.toNat >>> (2 * level)

theorem radixDigit_mask (key : Key) (level : Nat) :
    radixDigit key level = ((key.toNat >>> (2 * (level - 1))) &&& 3) := by
  exact (Nat.and_two_pow_sub_one_eq_mod _ 2).symm

theorem child_shift_cast (n : Node) (i : Nat) :
    child n i = (n.path >>> (48 * i)).setWidth 48 := by
  apply BitVec.toNat_inj.mp
  rw [child, BitVec.extractLsb'_toNat, BitVec.toNat_setWidth, BitVec.toNat_ushiftRight]

theorem radixDigit_lt (key : Key) (level : Nat) : radixDigit key level < 4 :=
  Nat.mod_lt _ (by decide)

-- The child-zero case in the loop is a storage read, so this cache must
-- represent the empty subtree as zero at node ID zero.
def cacheAt (s : Store) (root : Id) (i : Nat) : Amounts :=
  (s.nodes (child (s.nodes root) i)).amounts

/-- Only the reached branch arm is modeled. 'continuation' supplies the
inclusive prefix from the equal child, measured with an empty accumulator. -/
def runBranch (body : Stmt) (s : Store) (root : Id) (cutoff : Key) (acc : Amounts)
    (continuation : Store → Id → Key → Amounts) : Option Amounts :=
  let n := s.nodes root
  let level := n.level.toNat
  if hasBranchPrefix body = true ∧ root ≠ 0#48 ∧ level ≠ 0 ∧
      high cutoff level = high n.key level then
    some (oneLevel (cacheAt s root) (fun i => continuation s (child n i) cutoff)
      acc (radixDigit cutoff level))
  else none

/-- The stores have the same slots and cached reads away from the selected
child. The continuation frame is required at the queried cutoff, since
equal child IDs alone do not imply equal reads deeper in the stores. -/
structure SiblingFrame (s next : Store) (root out : Id) (changed : Nat)
    (cutoff : Key) (continuation : Store → Id → Key → Amounts) : Prop where
  sameSlot : ∀ i, i < 4 → i ≠ changed →
    child (next.nodes out) i = child (s.nodes root) i
  sameCache : ∀ i, i < 4 → i ≠ changed →
    (next.nodes (child (s.nodes root) i)).amounts =
      (s.nodes (child (s.nodes root) i)).amounts
  sameContinuation : ∀ i, i < 4 → i ≠ changed →
    continuation next (child (s.nodes root) i) cutoff =
      continuation s (child (s.nodes root) i) cutoff

private theorem div_digit (key : Key) (level : Nat) (positive : 0 < level) :
    key.toNat / 2 ^ (2 * (level - 1)) / 4 = high key level := by
  rw [high, Nat.shiftRight_eq_div_pow, Nat.div_div_eq_div_mul]
  congr 1
  have split : 2 * level = 2 * (level - 1) + 2 := by omega
  rw [split, Nat.pow_add]

theorem key_lt_of_digit_lt (a b : Key) (level : Nat) (positive : 0 < level)
    (matched : high a level = high b level)
    (ordered : radixDigit a level < radixDigit b level) : a < b := by
  let p := 2 ^ (2 * (level - 1))
  have block : a.toNat / p / 4 = b.toNat / p / 4 :=
    (div_digit a level positive).trans (matched.trans (div_digit b level positive).symm)
  have ad := Nat.mod_add_div (a.toNat / p) 4
  have bd := Nat.mod_add_div (b.toNat / p) 4
  rw [radixDigit, radixDigit, Nat.shiftRight_eq_div_pow, Nat.shiftRight_eq_div_pow] at ordered
  change a.toNat / p % 4 < b.toNat / p % 4 at ordered
  have quot : a.toNat / p < b.toNat / p := by omega
  apply BitVec.lt_def.mpr
  by_contra!
  exact (Nat.not_le_of_lt quot) (Nat.div_le_div_right this)

/-- A point change at 'key' lifted through one reached radix branch. The
selected cache premise is the full-subtree delta; selectedPrefix is the
child's conditional inclusive-prefix result (e.g. from the leaf proof).
Both parent roots must reach the same level with the queried high prefix. -/
theorem branch_prefix_point (s next : Store) (root out : Id)
    (key cutoff : Key) (acc delta : Amounts)
    (continuation : Store → Id → Key → Amounts)
    (oldLive : root ≠ 0#48) (newLive : out ≠ 0#48)
    (positive : 0 < (s.nodes root).level.toNat)
    (sameLevel : (next.nodes out).level = (s.nodes root).level)
    (oldMatch : high cutoff (s.nodes root).level.toNat =
      high (s.nodes root).key (s.nodes root).level.toNat)
    (newMatch : high cutoff (s.nodes root).level.toNat =
      high (next.nodes out).key (s.nodes root).level.toNat)
    (keyMatch : high key (s.nodes root).level.toNat =
      high cutoff (s.nodes root).level.toNat)
    (frame : SiblingFrame s next root out (radixDigit key (s.nodes root).level.toNat)
      cutoff continuation)
    (selectedCache : let changed := radixDigit key (s.nodes root).level.toNat
      cacheAt next out changed = (cacheAt s root changed).plus delta)
    (selectedPrefix : let level := (s.nodes root).level.toNat
      let changed := radixDigit key level
      radixDigit cutoff level = changed →
      continuation next (child (next.nodes out) changed) cutoff =
        (continuation s (child (s.nodes root) changed) cutoff).plus
          (if key ≤ cutoff then delta else zero)) :
    runBranch Imported.prefixBody next out cutoff acc continuation =
      (runBranch Imported.prefixBody s root cutoff acc continuation).map
        (fun old => old.plus (if key ≤ cutoff then delta else zero)) := by
  let level := (s.nodes root).level.toNat
  let digit := radixDigit cutoff level
  let changed := radixDigit key level
  have lifted := oneLevel_replace (cacheAt s root) (cacheAt next out)
    (fun i => continuation s (child (s.nodes root) i) cutoff)
    (fun i => continuation next (child (next.nodes out) i) cutoff)
    acc delta (if key ≤ cutoff then delta else zero) changed digit
    (by
      intro i below ne
      have valid := Nat.lt_trans below (radixDigit_lt cutoff level)
      unfold cacheAt
      rw [frame.sameSlot i valid ne, frame.sameCache i valid ne])
    (by
      intro ne
      have valid := radixDigit_lt cutoff level
      dsimp only
      rw [frame.sameSlot digit valid ne, frame.sameContinuation digit valid ne])
    selectedCache
    (by intro equal; simpa only [equal] using selectedPrefix equal)
  have effect :
      (if digit < changed then zero else if digit = changed then
        (if key ≤ cutoff then delta else zero) else delta) =
        (if key ≤ cutoff then delta else zero) := by
    rcases Nat.lt_trichotomy digit changed with before | equal | after
    · have below := key_lt_of_digit_lt cutoff key level positive keyMatch.symm before
      simp [before, BitVec.not_le.mpr below]
    · simp [equal]
    · have included := BitVec.le_of_lt (key_lt_of_digit_lt key cutoff level positive keyMatch after)
      simp [show ¬ digit < changed by omega, show digit ≠ changed by omega, included]
  rw [effect] at lifted
  have nonzeroLevel : (s.nodes root).level.toNat ≠ 0 := by omega
  simpa [runBranch, importedBranchPrefix, oldLive, newLive, sameLevel, oldMatch, newMatch,
    nonzeroLevel, digit, level, oldMatch.symm.trans newMatch] using congrArg some lifted

/-- Child-level premises supplied by the cached same-deadline leaf result.
The Option equalities also certify that both terminal calls return a value. -/
theorem leaf_child_premises (s next : Store) (root out : Id) (key cutoff : Key)
    (delta : Amounts)
    (oldLive : root ≠ 0#48) (oldLevel : (s.nodes root).level = 0#8)
    (oldKey : (s.nodes root).key = key)
    (emptyCache : (next.nodes 0#48).amounts = zero)
    (result : LeafResult s root key delta next out) :
    (next.nodes out).amounts = (s.nodes root).amounts.plus delta ∧
    ∃ before after,
      terminalPrefix s root cutoff zero = some before ∧
      terminalPrefix next out cutoff zero = some after ∧
      after = before.plus (if key ≤ cutoff then delta else zero) := by
  have cache : (next.nodes out).amounts = (s.nodes root).amounts.plus delta := by
    by_cases vanished : out = 0#48
    · obtain ⟨units, correction⟩ := result.disappeared.mp vanished
      simp [vanished, emptyCache, Amounts.plus, units, correction, zero]
    · obtain ⟨_, _, _, _, units, correction⟩ := result.allocated vanished
      have components (a b : Amounts) (u : a.units = b.units)
          (c : a.correction = b.correction) : a = b := by
        cases a
        cases b
        exact (Amounts.mk.injEq ..).mpr ⟨u, c⟩
      exact components _ _ units correction
  refine ⟨cache, ?_⟩
  have oldPrefix :
      terminalPrefix s root cutoff zero =
        some (if key ≤ cutoff then (s.nodes root).amounts else zero) := by
    simp [terminalPrefix, importedTerminalPrefix, oldLive, oldLevel, oldKey, plus_comm zero]
  refine ⟨_, _, oldPrefix, ?_, rfl⟩
  by_cases included : key ≤ cutoff
  · simpa [included, plus_comm zero] using result.prefixAtOrAbove cutoff zero included
  · rw [result.prefixBelow cutoff zero (BitVec.not_le.mp included), oldPrefix]
    simp [included]

#print axioms importedBranchPrefix
#print axioms oneLevel_replace
#print axioms branch_prefix_point
#print axioms leaf_child_premises

end MaturityPrefix
