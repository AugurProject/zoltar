import Inv43.GeneratedSplit
import Inv43.MemoryBoundary

open SolidCore.Solidity SolidCore.Solidity.Source
namespace Inv43Iteration

@[match_pattern] def clean (e : Source.Expr) : Source.Expr := .castOp .uintCleanup 256 e
@[match_pattern] def counter := "#copy_index"
@[match_pattern] def ix : Source.Expr := .var counter

inductive Side where
  | first
  | second

@[match_pattern] def Side.dest : Side → String
  | .first => "first"
  | .second => "second"

@[match_pattern] def Side.index : Side → Source.Expr
  | .first => ix
  | .second => clean (clean (.binary .add (clean (.var "firstLength")) (clean ix)))

@[match_pattern] def guard (s : Side) : Source.Expr := .binary .lt (clean ix) (clean (.length (.var s.dest)))
@[match_pattern] def store (s : Side) : Source.Stmt :=
  .assign (.index (.var s.dest) ix) (.index (.var "creationCode") s.index)
@[match_pattern] def advance : Source.Stmt :=
  .assign (.var counter) (clean (clean (.binary .add (clean ix) (.word 1))))
@[match_pattern] def body (s : Side) : Source.Stmt := .block [store s, advance]

def extractedLoops : Option (Source.Stmt × Source.Stmt) := do
  let c ← (TypeCheck.CheckedInput.contract Inv43Copy.Generated.importedSourceUnit "Split").toOption
  let f ← c.core.functions.find? (fun f => f.name == "split")
  match f.body with
  | .block [_, _, _, .block [_, _, _, _, .block [.block [_, a], .block [_, b]], _]] => some (a,b)
  | _ => none

abbrev R := Shared.wordModulus

private theorem cleanup (c : Bool) (n : Nat) (h : n < R) :
    uintCleanup? c 256 (.word n) = .ok (.word n) := by
  have hn : Shared.norm n = n := Nat.mod_eq_of_lt h
  simp [uintCleanup?, uintCast?, Value.forceAbiLazy, Value.asStorageWord?, Bind.bind,
    Except.bind, hn]
  change (if c = true ∧ R ≤ n then _ else Except.ok (Value.word (n % R))) = _
  simp [Nat.not_le.mpr h, Nat.mod_eq_of_lt h]

private theorem ltWord (i n : Nat) (h : i < n) (hn : n < R) :
    Shared.ltWord i n = 1 := by
  have hi : i < R := Nat.lt_trans h hn
  have val (a : Nat) (ha : a < R) : (Shared.toEvmWord a).val.val = a := by
    change (a % R) % R = a
    simp [Nat.mod_eq_of_lt ha]
  unfold Shared.ltWord Shared.liftEvmBinary EvmYul.UInt256.lt
  have hw : Shared.toEvmWord i < Shared.toEvmWord n := by
    change (Shared.toEvmWord i).val.val < (Shared.toEvmWord n).val.val
    rwa [val i hi, val n hn]
  rw [show decide (Shared.toEvmWord i < Shared.toEvmWord n) = true from decide_eq_true hw]
  rfl

private theorem bindOk {α β : Type} (x : α) (k : α → SolI β) :
    (pure x >>= k) = k x := rfl
private theorem liftOk {α : Type} (x : α) :
    (liftM (.ok x : Except RevertData α) : SolI α) = pure x := rfl
private theorem caughtOk {α : Type} (x : α) :
    (pure x : SolI α).caught = pure (.ok x) := rfl

private theorem evalVar (k : Nat) (c : Context) (r : Runtime) (name : String)
    (raw value : Value) (h : r.lookupLocal? name = some raw)
    (storage : r.lookupStorageBase? name = none)
    (deref : r.derefMemoryValue raw = .ok value) :
    (.var name : Source.Expr).evalFuel (k+1) c r = pure (value,r) := by
  rw [Source.Expr.evalFuel]
  simp only [storage, h, deref, liftOk, bindOk]

private theorem evalClean (k : Nat) (c : Context) (r : Runtime) (e : Source.Expr) (n : Nat)
    (h : n < R) (ev : e.evalFuel k c r = pure (.word n,r)) :
    (clean e).evalFuel (k+1) c r = pure (.word n,r) := by
  rw [clean, Source.Expr.evalFuel]
  simp only [ev, bindOk, cleanup c.checked n h, liftOk]

private theorem evalBin (k : Nat) (c : Context) (r : Runtime) (a b : Source.Expr)
    (op : Source.BinaryOp) (kind : op = .lt ∨ op = .add) (x y z : Nat)
    (ha : a.evalFuel k c r = pure (.word x,r))
    (hb : b.evalFuel k c r = pure (.word y,r))
    (hop : op.apply c.checked (.word x) (.word y) = .ok (.word z)) :
    (.binary op a b : Source.Expr).evalFuel (k+1) c r = pure (.word z,r) := by
  rcases kind with rfl | rfl <;>
    rw [Source.Expr.evalFuel] <;> first | simp only [ha, hb, hop, bindOk, liftOk] | (intro h; cases h)

private theorem addValue (c : Bool) (x y : Nat) (h : x+y < R) :
    Source.BinaryOp.apply c .add (.word x) (.word y) = .ok (.word (x+y)) := by
  simp [Source.BinaryOp.apply, Value.forceAbiLazy, Bind.bind, Except.bind,
    Inv43Copy.addIndex c x y h, Functor.map, Except.map]

private theorem ltValue (c : Bool) (x y : Nat) (h : x < y) (hy : y < R) :
    Source.BinaryOp.apply c .lt (.word x) (.word y) = .ok (.word 1) := by
  simp [Source.BinaryOp.apply, Value.forceAbiLazy, Bind.bind, Except.bind,
    Source.BinaryOp.applyWord, ltWord x y h hy, Functor.map, Except.map]

def expectedLoops : Source.Stmt × Source.Stmt :=
  (.whileLoop (guard .first) (body .first), .whileLoop (guard .second) (body .second))

private def certifyLoops (actual : Option (Source.Stmt × Source.Stmt)) :
    Option (PLift (actual = some expectedLoops)) :=
  match actual with
  | some (.whileLoop (guard .first) (body .first), .whileLoop (guard .second) (body .second)) =>
    some ⟨rfl⟩
  | _ => none

theorem exactGeneratedLoops : extractedLoops = some expectedLoops := by
  have found : (certifyLoops extractedLoops).isSome = true := by native_decide
  exact (Option.get _ found).down

private theorem storageNone (r : Runtime) (name : String) (v : Value)
    (h : r.lookupLocal? name = some v)
    (kind : (∃ i, v = .memoryRef i) ∨ (∃ n, v = .word n)) :
    r.lookupStorageBase? name = none := by
  rcases kind with ⟨_, rfl⟩ | ⟨_, rfl⟩ <;> simp [Runtime.lookupStorageBase?, h]

private theorem evalWordVar (k : Nat) (c : Context) (r : Runtime) (name : String)
    (n : Nat) (h : r.lookupLocal? name = some (.word n)) :
    (.var name : Source.Expr).evalFuel (k+1) c r = pure (.word n,r) :=
  evalVar k c r name _ _ h (storageNone r name _ h (Or.inr ⟨n,rfl⟩)) rfl

private theorem evalBytesVar (k : Nat) (c : Context) (r : Runtime) (name : String)
    (id : Nat) (bs : List Source.Byte) (h : r.lookupLocal? name = some (.memoryRef id))
    (loaded : r.loadMemory? id = some (.bytes bs)) :
    (.var name : Source.Expr).evalFuel (k+1) c r = pure (.bytes bs,r) :=
  evalVar k c r name _ _ h (storageNone r name _ h (Or.inl ⟨id,rfl⟩))
    (by simp [Runtime.derefMemoryValue, loaded])

private theorem guardTrue (s : Side) (c : Context) (r : Runtime) (i dst : Nat)
    (before : List Source.Byte) (hi : i < before.length) (fits : before.length < R)
    (hix : r.lookupLocal? counter = some (.word i))
    (hd : r.lookupLocal? s.dest = some (.memoryRef dst))
    (loaded : r.loadMemory? dst = some (.bytes before)) :
    (guard s).eval c r = pure (.word 1,r) := by
  change (guard s).evalFuel 7 c r = _
  apply evalBin 6 c r _ _ .lt (Or.inl rfl) i before.length 1
  · exact evalClean 5 c r ix i (Nat.lt_trans hi fits) (evalWordVar 4 c r counter i hix)
  · apply evalClean 5 c r _ _ fits
    rw [Source.Expr.evalFuel]
    simp only [storageNone r s.dest _ hd (Or.inl ⟨dst,rfl⟩),
      evalBytesVar 3 c r s.dest dst before hd loaded, bindOk]
    rfl
  · exact ltValue c.checked i before.length hi fits

def Side.offset : Side → Nat → Nat
  | .first, _ => 0
  | .second, half => half

private theorem sourceIndex (s : Side) (k : Nat) (c : Context) (r : Runtime) (i half : Nat)
    (fits : s.offset half + i < R)
    (hix : r.lookupLocal? counter = some (.word i))
    (hh : r.lookupLocal? "firstLength" = some (.word half)) :
    s.index.evalFuel (k+5) c r = pure (.word (s.offset half + i),r) := by
  cases s with
  | first => simpa only [Side.index, ix, Side.offset, Nat.zero_add] using evalWordVar (k+4) c r counter i hix
  | second =>
    change (clean (clean (.binary .add (clean (.var "firstLength")) (clean ix)))).evalFuel
      (k+5) c r = pure (.word (half+i),r)
    apply evalClean _ _ _ _ _ fits
    apply evalClean _ _ _ _ _ fits
    apply evalBin (k+2) c r _ _ .add (Or.inr rfl) half i (half+i)
    · exact evalClean (k+1) c r _ half (by change half+i < R at fits; omega)
        (evalWordVar k c r "firstLength" half hh)
    · exact evalClean (k+1) c r _ i (by change half+i < R at fits; omega)
        (evalWordVar k c r counter i hix)
    · exact addValue c.checked half i fits

private theorem rhsByte (s : Side) (c : Context) (r : Runtime) (src i half byte : Nat)
    (bs : List Source.Byte) (fits : s.offset half + i < R)
    (hs : r.lookupLocal? "creationCode" = some (.memoryRef src))
    (hi : r.lookupLocal? counter = some (.word i))
    (hh : r.lookupLocal? "firstLength" = some (.word half))
    (loaded : r.loadMemory? src = some (.bytes bs))
    (read : (Value.bytes bs).index? (s.offset half + i) = .ok (.word byte)) :
    (.index (.var "creationCode") s.index : Source.Expr).evalMemoryRefPreserving c r =
      pure (.word byte,r) := by
  have hw : (Value.word (s.offset half+i)).expectWord = .ok (s.offset half+i) :=
    congrArg Except.ok (Nat.mod_eq_of_lt fits)
  have he (k : Nat)
      (idx : s.index.evalFuel (k+1) c r = pure (.word (s.offset half+i),r)) :
      (.index (.var "creationCode") s.index : Source.Expr).memoryRefOrValueFuel (k+2) c r =
        pure (none, some (.word byte), r) := by
    rw [Source.Expr.memoryRefOrValueFuel]
    simp only [Source.Expr.hasStorageRoot, Source.Expr.hasStorageRefRoot,
      storageNone r _ _ hs (Or.inl ⟨src,rfl⟩), Option.isSome_none, Bool.or_self,
      Bool.false_eq_true, ite_false, evalBytesVar k c r _ src bs hs loaded, idx,
      bindOk, hw, Runtime.derefMemoryValue]
    simp only [Bind.bind, Except.bind, read]
    rfl
  unfold Source.Expr.evalMemoryRefPreserving Source.Expr.memoryRefOrValue
  cases s with
  | first =>
    change ((.index (.var "creationCode") Side.first.index : Source.Expr).memoryRefOrValueFuel 5 c r >>= _) = _
    have idx : Side.first.index.evalFuel 4 c r = pure (.word (Side.first.offset half+i),r) := by
      simpa only [Side.index, ix, Side.offset, Nat.zero_add] using evalWordVar 3 c r counter i hi
    rw [he 3 idx]
    rfl
  | second =>
    change ((.index (.var "creationCode") Side.second.index : Source.Expr).memoryRefOrValueFuel 10 c r >>= _) = _
    rw [he 8 (sourceIndex .second 4 c r i half fits hi hh)]
    rfl

private theorem destinationIndex (s : Side) (c : Context) (r : Runtime) (dst i : Nat)
    (fits : i < R)
    (hd : r.lookupLocal? s.dest = some (.memoryRef dst))
    (hi : r.lookupLocal? counter = some (.word i)) :
    (.index (.var s.dest) ix : LValue).resolveWithRuntime c r =
      pure (.valueIndex (.memoryCell dst) i, r) := by
  change (.index (.var s.dest) ix : Source.Expr).resolveLValueFuel 4 c r = _
  have hw : (Value.word i).expectWord = .ok i :=
    congrArg Except.ok (Nat.mod_eq_of_lt fits)
  have base : (.var s.dest : Source.Expr).resolveLValueFuel 3 c r =
      pure (.local s.dest, r) := by
    rw [Source.Expr.resolveLValueFuel]
    simp only [storageNone r _ _ hd (Or.inl ⟨dst,rfl⟩), hd]
  rw [Source.Expr.resolveLValueFuel]
  simp only [base, bindOk, show ix = .var counter from rfl, evalWordVar 2 c r counter i hi,
    hw, liftOk, ResolvedLValue.readRaw, hd]

private theorem storeByte (s : Side) (fuel : Nat) (t : FunctionTable) (c : Context)
    (r : Runtime) (src dst i half byte : Nat) (bs before after : List Source.Byte)
    (fits : s.offset half + i < R) (ifits : i < R)
    (hs : r.lookupLocal? "creationCode" = some (.memoryRef src))
    (hd : r.lookupLocal? s.dest = some (.memoryRef dst))
    (hi : r.lookupLocal? counter = some (.word i))
    (hh : r.lookupLocal? "firstLength" = some (.word half))
    (source : r.loadMemory? src = some (.bytes bs))
    (target : r.loadMemory? dst = some (.bytes before))
    (read : (Value.bytes bs).index? (s.offset half + i) = .ok (.word byte))
    (write : (Value.bytes before).setIndex? i (.word byte) = .ok (.bytes after)) :
    (store s).eval (fuel+1) t c r = pure (.normal (Inv43Copy.overwrite r dst after)) := by
  have preserve : (.index (.var s.dest) ix : LValue).wantsMemoryRefRhs r = true := by
    simp [LValue.wantsMemoryRefRhs, LValue.toExpr, Source.Expr.hasStorageRoot,
      Source.Expr.hasStorageRefRoot, storageNone r _ _ hd (Or.inl ⟨dst,rfl⟩)]
  rw [store, Source.Stmt.eval]
  simp only [preserve, ite_true, Bool.false_eq_true, ite_false, rhsByte s c r src i half byte bs fits hs hi hh source read,
    destinationIndex s c r dst i ifits hd hi, caughtOk, bindOk,
    Inv43Copy.resolvedWrite c r dst i byte before after target write]

/-- The active loop scope contains the generated counter, above the ambient locals. -/
def atCounter (r : Runtime) (i : Nat) : Runtime :=
  { r with locals := [(counter, .word i)] :: r.locals }

private theorem advanceCounter (fuel : Nat) (t : FunctionTable) (c : Context)
    (r : Runtime) (i : Nat) (fits : i+1 < R) :
    advance.eval (fuel+1) t c (atCounter r i).pushScope =
      pure (.normal (atCounter r (i+1)).pushScope) := by
  let rt := (atCounter r i).pushScope
  have hix : rt.lookupLocal? counter = some (.word i) := by
    simp [rt, Runtime.pushScope, atCounter, Runtime.lookupLocal?, LocalEnv.lookup?, Frame.lookup?]
  have noMem : rt.lookupMemoryRef? counter = none := by simp [Runtime.lookupMemoryRef?, hix]
  have noStorage : rt.lookupStorageBase? counter = none :=
    storageNone rt counter _ hix (Or.inr ⟨i,rfl⟩)
  have resolve : (LValue.var counter).resolveWithRuntime c rt = pure (.local counter, rt) := by
    change (.var counter : Source.Expr).resolveLValueFuel 2 c rt = _
    rw [Source.Expr.resolveLValueFuel]
    simp only [noStorage, hix]
  have write : (ResolvedLValue.local counter).write c rt (.word (i+1)) =
      .ok (atCounter r (i+1)).pushScope := by
    simp [ResolvedLValue.write, Runtime.assignLocal?, Runtime.lookupLocal?, LocalEnv.lookup?, Frame.lookup?, Value.coerceLike?, rt,
      atCounter, Runtime.pushScope, LocalEnv.assign?, Frame.assign?]
  have value : (clean (clean (.binary .add (clean ix) (.word 1)))).eval c rt =
      pure (.word (i+1), rt) := by
    change (clean (clean (.binary .add (clean ix) (.word 1)))).evalFuel 7 c rt = _
    apply evalClean _ _ _ _ _ fits
    apply evalClean _ _ _ _ _ fits
    apply evalBin 4 c rt _ _ .add (Or.inr rfl) i 1 (i+1)
    · exact evalClean 3 c rt ix i (by omega) (evalWordVar 2 c rt counter i hix)
    · rw [Source.Expr.evalFuel]
      rfl
    · exact addValue c.checked i 1 fits
  change advance.eval (fuel+1) t c rt = _
  rw [advance, Source.Stmt.eval]
  simp only [LValue.wantsMemoryRefRhs, noMem, Option.isSome_none, Bool.false_eq_true, ite_false,
    value, resolve, caughtOk, bindOk, write]

private theorem ambientLookup (r : Runtime) (i : Nat) (name : String) (different : counter ≠ name) :
    (atCounter r i).lookupLocal? name = r.lookupLocal? name := by
  simp [atCounter, Runtime.lookupLocal?, LocalEnv.lookup?, Frame.lookup?, different]

private theorem pushedLookup (r : Runtime) (name : String) :
    r.pushScope.lookupLocal? name = r.lookupLocal? name := rfl

private theorem counterLookup (r : Runtime) (i : Nat) :
    (atCounter r i).lookupLocal? counter = some (.word i) := by
  simp [atCounter, Runtime.lookupLocal?, LocalEnv.lookup?, Frame.lookup?]

private theorem bodyStep (s : Side) (fuel : Nat) (t : FunctionTable) (c : Context)
    (r : Runtime) (src dst i half byte : Nat) (bs before after : List Source.Byte)
    (fits : s.offset half + i < R) (nextFits : i+1 < R)
    (hs : r.lookupLocal? "creationCode" = some (.memoryRef src))
    (hd : r.lookupLocal? s.dest = some (.memoryRef dst))
    (hh : r.lookupLocal? "firstLength" = some (.word half))
    (source : r.loadMemory? src = some (.bytes bs))
    (target : r.loadMemory? dst = some (.bytes before))
    (read : (Value.bytes bs).index? (s.offset half + i) = .ok (.word byte))
    (write : (Value.bytes before).setIndex? i (.word byte) = .ok (.bytes after)) :
    (body s).eval (fuel+2) t c (atCounter r i) =
      pure (.normal (atCounter (Inv43Copy.overwrite r dst after) (i+1))) := by
  let rt := (atCounter r i).pushScope
  have ds : counter ≠ s.dest := by cases s <;> decide
  have copy := storeByte s fuel t c rt src dst i half byte bs before after fits (by omega)
    (by rw [pushedLookup, ambientLookup r i "creationCode" (by decide), hs])
    (by rw [pushedLookup, ambientLookup r i s.dest ds, hd])
    (by rw [pushedLookup, counterLookup])
    (by rw [pushedLookup, ambientLookup r i "firstLength" (by decide), hh])
    source target read write
  have increment := advanceCounter fuel t c (Inv43Copy.overwrite r dst after) i nextFits
  change (store s).eval (fuel+1) t c (atCounter r i).pushScope =
    pure (.normal (atCounter (Inv43Copy.overwrite r dst after) i).pushScope) at copy
  rw [body, Source.Stmt.eval]
  simp only [Source.Stmt.evalList, copy, increment, bindOk]
  rfl

def Side.select (s : Side) (pair : Source.Stmt × Source.Stmt) : Source.Stmt :=
  match s with
  | .first => pair.1
  | .second => pair.2

private theorem normalizedBytes (bs : List Source.Byte) (sane : ∀ b ∈ bs, b < 256) :
    bs.map normByte = bs := by
  induction bs with
  | nil => rfl
  | cons b tail ih =>
    simp [show normByte b = b from Nat.mod_eq_of_lt (sane b (by simp)),
      ih (fun x hx => sane x (List.mem_cons_of_mem _ hx))]

private theorem getAt {α : Type} (xs : List α) (j : Nat) (inside : j < xs.length) :
    listGet? xs j = some xs[j] := by
  induction xs generalizing j with
  | nil => simp at inside
  | cons a xs ih =>
    cases j with
    | zero => rfl
    | succ j => exact ih j (by simpa using inside)

private theorem updateAt {α : Type} (xs : List α) (j : Nat) (v : α) (inside : j < xs.length) :
    listUpdateAt? xs j v = some (xs.set j v) := by
  induction xs generalizing j with
  | nil => simp at inside
  | cons a xs ih =>
    cases j with
    | zero => rfl
    | succ j => simp [listUpdateAt?, ih j (by simpa using inside)]

/-- One successful iteration, with the original while computation retained at
    the smaller fuel and the counter advanced in the same scope. -/
theorem positiveIteration (s : Side) (fuel : Nat) (t : FunctionTable) (c : Context)
    (r : Runtime) (src dst i half : Nat) (bs before : List Source.Byte)
    (positive : i < before.length) (lengthFits : before.length < R)
    (inside : s.offset half + i < bs.length) (sourceFits : bs.length < R)
    (sourceBytes : ∀ b ∈ bs, b < 256) (targetBytes : ∀ b ∈ before, b < 256)
    (hs : r.lookupLocal? "creationCode" = some (.memoryRef src))
    (hd : r.lookupLocal? s.dest = some (.memoryRef dst))
    (hh : r.lookupLocal? "firstLength" = some (.word half))
    (source : r.loadMemory? src = some (.bytes bs))
    (target : r.loadMemory? dst = some (.bytes before)) :
    let byte := bs[s.offset half + i]
    let after := before.set i byte
    let entry := atCounter r i
    let mid := Inv43Copy.overwrite entry dst after
    let next := atCounter (Inv43Copy.overwrite r dst after) (i+1)
    (ResolvedLValue.valueIndex (.memoryCell src) (s.offset half+i)).read c entry =
      .ok (.word byte) ∧
    (ResolvedLValue.valueIndex (.memoryCell dst) i).write c entry (.word byte) = .ok mid ∧
    Inv43Copy.copyMemory c src dst (s.offset half) 1 i entry = .ok mid ∧
    next.lookupLocal? counter = some (.word (i+1)) ∧
    next.lookupLocal? "creationCode" = some (.memoryRef src) ∧
    next.lookupLocal? s.dest = some (.memoryRef dst) ∧
    next.loadMemory? dst = some (.bytes after) ∧
    (∀ cell, cell ≠ dst → next.loadMemory? cell = entry.loadMemory? cell) ∧
    (match extractedLoops with
      | some loops => (s.select loops).eval (fuel+4) t c entry
      | none => throw (SolidityFailure.revert RevertData.typeMismatch)) =
      Source.Stmt.evalWhile (fuel+2) t c next (guard s) (body s) := by
  let byte := bs[s.offset half + i]
  let after := before.set i byte
  have indexFits := Nat.lt_trans inside sourceFits
  have read : (Value.bytes bs).index? (s.offset half + i) = .ok (.word byte) := by
    simp only [Value.index?, normalizedBytes bs sourceBytes,
      show Shared.norm (s.offset half+i) = s.offset half+i from Nat.mod_eq_of_lt indexFits,
      getAt bs _ inside]
    rfl
  have byteFits : byte < 256 := sourceBytes _ (List.getElem_mem ..)
  have write : (Value.bytes before).setIndex? i (.word byte) = .ok (.bytes after) := by
    have wi : Shared.norm i = i := Nat.mod_eq_of_lt (Nat.lt_trans positive lengthFits)
    have wb : Shared.norm byte = byte := Nat.mod_eq_of_lt (lt_trans byteFits (by decide : 256 < R))
    simp only [Value.setIndex?, Value.asWord?, wi, wb, normalizedBytes before targetBytes,
      show normByte byte = byte from Nat.mod_eq_of_lt byteFits, updateAt before i byte positive]
    rfl
  dsimp only
  have nextFits : i+1 < R := by omega
  have srcRead := Inv43Copy.resolvedRead c (atCounter r i) src _ bs byte source read
  have dstWrite := Inv43Copy.resolvedWrite c (atCounter r i) dst i byte before after target write
  have different : counter ≠ s.dest := by cases s <;> decide
  refine ⟨srcRead, dstWrite, ?_, counterLookup _ _, ?_, ?_,
    Inv43Copy.loadOverwritten r dst after, (fun cell h => Inv43Copy.loadFramed r dst cell after h), ?_⟩
  · simp only [Inv43Copy.copyMemory, Inv43Copy.addIndex true _ _ indexFits, srcRead, dstWrite,
      Inv43Copy.addIndex true i 1 nextFits, Bind.bind, Except.bind]
    rfl
  · exact (ambientLookup _ _ _ (by decide)).trans hs
  · exact (ambientLookup _ _ _ different).trans hd
  · have select : s.select expectedLoops = .whileLoop (guard s) (body s) := by cases s <;> rfl
    have dest : (atCounter r i).lookupLocal? s.dest = some (.memoryRef dst) :=
      (ambientLookup r i s.dest (by cases s <;> decide)).trans hd
    have test := guardTrue s c (atCounter r i) i dst before positive lengthFits
      (counterLookup r i) dest target
    have step := bodyStep s fuel t c r src dst i half byte bs before after indexFits nextFits
      hs hd hh source target read write
    rw [exactGeneratedLoops]
    change (s.select expectedLoops).eval (fuel+4) t c (atCounter r i) = _
    rw [select, Source.Stmt.eval]
    change Source.Stmt.evalWhile (fuel+3) t c (atCounter r i) (guard s) (body s) = _
    conv_lhs => rw [Source.Stmt.evalWhile.eq_def]
    simp only [test, caughtOk, bindOk, show (Value.word 1).expectWord = .ok 1 from rfl,
      show wordTruthy 1 = true from rfl, ite_true, step]
    rfl

end Inv43Iteration
