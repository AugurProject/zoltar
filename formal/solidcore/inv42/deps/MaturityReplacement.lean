import MaturityCombined

/-! The reached recursive arm of SecurityPoolMaturityMap._add at 348eed4c77.
The continuation starts after the recursive return, using the saved path and
level and the returned uint48. Branch execution remains a BranchReturn witness. -/

namespace MaturityReplacement
open MaturityLeaf MaturityPrefix MaturityCollapse MaturityPath MaturityCombined
open SolidCore.Solidity

private def v := Expr.ident
private def n (s : String) := Expr.literal (.number s)
private def p := Arg.positional
private def call (name : String) (args : List Expr) := Expr.call (v name) (args.map p)
private def decl (name : String) (width : Nat) (value : Expr) : Stmt :=
  .varDecl [{ name := some name, ty := some (.uint width), location := none }] (some value)

private def replacement : Expr :=
  let max (w : Nat) := Expr.member (.typeName (.uint w)) "max"
  let cast (e : Expr) := Expr.call (.typeName (.uint 256)) [p e]
  .binary .bitOr
    (.binary .bitAnd (.binary .bitAnd (v "path") (max 192))
      (.unary .bitNot (.binary .shl (cast (max 48)) (v "shift"))))
    (.binary .shl (cast (v "updated")) (v "shift"))

private def bodyStmts : Stmt → List Stmt
  | .block stmts => stmts
  | _ => []

theorem imported_reached_suffix :
    (bodyStmts MaturityLeaf.Imported._addBody).drop 8 =
      [decl "digit" 256 (call "_digit" [v "key", v "level"]),
       decl "updated" 48 (call "_add"
         [v "self", call "_child" [v "path", v "digit"], v "key", v "units", v "correction"]),
       decl "shift" 256 (.binary .mul (n "48") (v "digit")),
       decl "replaced" 256 replacement,
       .returnValues (some (call "_branch" [v "self", v "level", v "replaced"]))] := rfl

theorem packed_slots (path : MaturityLeaf.Word) (updated : Id) (digit i : Nat)
    (digitValid : digit < 4) (slotValid : i < 4) :
    slotAt (replaceSlot path digit updated) i =
      if i = digit then updated else slotAt path i := by
  apply BitVec.eq_of_getLsbD_eq_iff.mpr
  intro bit bitValid
  by_cases same : i = digit
  · subst i
    rw [ite_eq_left rfl]
    have inWord : 48 * digit + bit < 256 := by omega
    have ge : ¬ 48 * digit + bit < 48 * digit := by omega
    have offset : 48 * digit + bit - 48 * digit = bit := by omega
    have bitWord : bit < 256 := by omega
    simp only [slotAt, replaceSlot, BitVec.getLsbD_setWidth, BitVec.getLsbD_ushiftRight,
      BitVec.getLsbD_or, BitVec.getLsbD_and, BitVec.getLsbD_not, BitVec.getLsbD_shiftLeft,
      BitVec.getLsbD_ofNat, Nat.testBit_two_pow_sub_one, offset]
    simp [inWord, ge, bitValid, bitWord]
  · rw [ite_eq_right same]
    have low : 48 * i + bit < 192 := by omega
    have inWord : 48 * i + bit < 256 := by omega
    simp only [slotAt, replaceSlot, BitVec.getLsbD_setWidth, BitVec.getLsbD_ushiftRight,
      BitVec.getLsbD_or, BitVec.getLsbD_and, BitVec.getLsbD_not, BitVec.getLsbD_shiftLeft,
      BitVec.getLsbD_ofNat, Nat.testBit_two_pow_sub_one]
    by_cases earlier : 48 * i + bit < 48 * digit
    · simp [low, inWord, earlier]
    · have outside : ¬ 48 * i + bit - 48 * digit < 48 := by omega
      have zeroBit : updated.getLsbD (48 * i + bit - 48 * digit) = false :=
        BitVec.getLsbD_of_ge _ _ (by omega)
      simp [low, inWord, earlier, outside, zeroBit]

-- Word operations used by the continuation after the uint48 recursive return.
private def evalWord (env : String → Option MaturityLeaf.Word) : Expr → Option MaturityLeaf.Word
  | .ident name => env name
  | .literal (.number "48") => some 48
  | .member (.typeName (.uint width)) "max" => some (BitVec.ofNat 256 (2^width - 1))
  | .call (.typeName (.uint 256)) [.positional e] => evalWord env e
  | .unary .bitNot e => (evalWord env e).map (fun x => ~~~x)
  | .binary op lhs rhs => do
    let x ← evalWord env lhs
    let y ← evalWord env rhs
    match op with
    | .bitOr => some (x ||| y)
    | .bitAnd => some (x &&& y)
    | .mul => some (x * y)
    | .shl => some (x <<< y.toNat)
    | _ => none
  | _ => none

/-- Decode the local assignments and tail call, stopping at the call boundary. -/
private def runTail (env : String → Option MaturityLeaf.Word) : List Stmt → Option (MaturityLeaf.Word × MaturityLeaf.Word)
  | .varDecl [{ name := some name, ty := some (.uint 256), location := none }] (some e) :: rest => do
    let value ← evalWord env e
    runTail (fun x => if x = name then some value else env x) rest
  | [.returnValues (some (.call (.ident "_branch")
      [.positional (.ident "self"), .positional level, .positional children]))] => do
    let l ← evalWord env level
    let c ← evalWord env children
    pure (l, c)
  | _ => none

private def afterReturn (path : MaturityLeaf.Word) (level : Nat) (key : Key) (updated : Id) :
    String → Option MaturityLeaf.Word
  | "path" => some path
  | "level" => some (BitVec.ofNat 256 level)
  | "digit" => some (BitVec.ofNat 256 (radixDigit key level))
  | "updated" => some (updated.setWidth 256)
  | _ => none

/-- Recover the branch arguments from the pinned continuation after the child returns. -/
def branchArguments (path : MaturityLeaf.Word) (level : Nat) (key : Key) (updated : Id) :
    Option (MaturityLeaf.Word × MaturityLeaf.Word) :=
  runTail (afterReturn path level key updated)
    ((bodyStmts MaturityLeaf.Imported._addBody).drop 10)

theorem branch_receives_exact_word (path : MaturityLeaf.Word) (level : Nat) (key : Key) (updated : Id) :
    branchArguments path level key updated =
    some (BitVec.ofNat 256 level, replaceSlot path (radixDigit key level) updated) := by
  have digitValid := radixDigit_lt key level
  have cases : radixDigit key level = 0 ∨ radixDigit key level = 1 ∨
      radixDigit key level = 2 ∨ radixDigit key level = 3 := by omega
  change runTail _ (((bodyStmts MaturityLeaf.Imported._addBody).drop 8).drop 2) = _
  rw [imported_reached_suffix]
  rcases cases with h | h | h | h <;>
    simp [runTail, decl, replacement, call, p, v, n, evalWord, afterReturn, replaceSlot, h]

/-- Supply the two packed-slot fields of the parent frame directly from the
word passed to _branch. Structural and store-stability premises are supplied
by the caller. -/
def parentFrame {q : Query} {key : Key} {s mid next : Store}
    {oldChild newChild root out : Id}
    (parent : Branch q s root)
    (keyBlock : high key (s.nodes root).level.toNat =
      high (s.nodes root).key (s.nodes root).level.toNat)
    (childLower : (s.nodes oldChild).level.toNat < (s.nodes root).level.toNat)
    (oldSelected : child (s.nodes root) (radixDigit key (s.nodes root).level.toNat) = oldChild)
    (sibling : ∀ i, i < 4 → i ≠ radixDigit key (s.nodes root).level.toNat →
      Stable q s next (child (s.nodes root) i))
    (selected : Stable q mid next newChild)
    (emptyCache : (next.nodes 0).amounts = zero)
    (emptyQuery : ∀ cutoff, q next 0 cutoff = zero)
    (rebuilt : Rebuild q s next root out
      (replaceSlot (s.nodes root).path (radixDigit key (s.nodes root).level.toNat) newChild)) :
    Frame q key s mid next oldChild newChild root out where
  packed := replaceSlot (s.nodes root).path (radixDigit key (s.nodes root).level.toNat) newChild
  parent := parent
  keyBlock := keyBlock
  childLower := childLower
  oldSelected := oldSelected
  newSelected := by
    have valid := radixDigit_lt key (s.nodes root).level.toNat
    simpa using packed_slots (s.nodes root).path newChild _ _ valid valid
  sameSlot := by
    intro i valid other
    rw [packed_slots _ _ _ _ (radixDigit_lt ..) valid, ite_eq_right other, slotAt_node]
  sibling := sibling
  selected := selected
  emptyCache := emptyCache
  emptyQuery := emptyQuery
  rebuilt := rebuilt

theorem parentReached {q : Query} {key : Key} {delta : Amounts} {s mid next : Store}
    {depth : Nat} {oldChild newChild root out : Id}
    (below : Reached q key delta s depth oldChild mid newChild)
    (parent : Branch q s root)
    (keyBlock : high key (s.nodes root).level.toNat =
      high (s.nodes root).key (s.nodes root).level.toNat)
    (childLower : (s.nodes oldChild).level.toNat < (s.nodes root).level.toNat)
    (oldSelected : child (s.nodes root) (radixDigit key (s.nodes root).level.toNat) = oldChild)
    (sibling : ∀ i, i < 4 → i ≠ radixDigit key (s.nodes root).level.toNat →
      Stable q s next (child (s.nodes root) i))
    (selected : Stable q mid next newChild)
    (emptyCache : (next.nodes 0).amounts = zero)
    (emptyQuery : ∀ cutoff, q next 0 cutoff = zero)
    (rebuilt : Rebuild q s next root out
      (replaceSlot (s.nodes root).path (radixDigit key (s.nodes root).level.toNat) newChild))
    (returned : BranchReturn mid (s.nodes root).level.toNat
      (replaceSlot (s.nodes root).path (radixDigit key (s.nodes root).level.toNat) newChild) next out) :
    Reached q key delta s (depth + 1) root next out :=
  .ancestor depth oldChild mid newChild root next out below
    (parentFrame parent keyBlock childLower oldSelected sibling selected emptyCache emptyQuery rebuilt)
    rfl returned

#print axioms imported_reached_suffix
#print axioms packed_slots
#print axioms branch_receives_exact_word
#print axioms parentReached

end MaturityReplacement
