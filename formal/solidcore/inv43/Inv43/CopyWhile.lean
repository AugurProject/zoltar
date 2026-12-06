import Inv43.Iteration

open SolidCore.Solidity SolidCore.Solidity.Source Inv43Iteration

namespace Inv43While

private theorem bindPure {α β : Type} (x : α) (k : α → SolI β) :
    (pure x >>= k) = k x := rfl

private theorem liftOk {α : Type} (x : α) :
    (liftM (.ok x : Except RevertData α) : SolI α) = pure x := rfl

private theorem caughtPure {α : Type} (x : α) :
    (pure x : SolI α).caught = pure (.ok x) := rfl

private theorem lookupCounter (r : Runtime) (i : Nat) :
    (atCounter r i).lookupLocal? counter = some (.word i) := by
  simp [atCounter, Runtime.lookupLocal?, LocalEnv.lookup?, Frame.lookup?]

private theorem lookupDest (s : Side) (r : Runtime) (i : Nat) :
    (atCounter r i).lookupLocal? s.dest = r.lookupLocal? s.dest := by
  have different : counter ≠ s.dest := by cases s <;> decide
  simp [atCounter, Runtime.lookupLocal?, LocalEnv.lookup?, Frame.lookup?, different]

private theorem cleanLength (c : Bool) (n : Nat) (fits : n < R) :
    uintCleanup? c 256 (.word n) = .ok (.word n) := by
  have hn : Shared.norm n = n := Nat.mod_eq_of_lt fits
  simp [uintCleanup?, uintCast?, Value.forceAbiLazy, Value.asStorageWord?, Bind.bind,
    Except.bind, hn]
  change (if c = true ∧ R ≤ n then _ else Except.ok (Value.word (n % R))) = _
  simp [Nat.not_le.mpr fits, Nat.mod_eq_of_lt fits]

private theorem guardAtLength (s : Side) (c : Context) (r : Runtime) (dst : Nat)
    (bytes : List Source.Byte) (fits : bytes.length < R)
    (hi : r.lookupLocal? counter = some (.word bytes.length))
    (hd : r.lookupLocal? s.dest = some (.memoryRef dst))
    (loaded : r.loadMemory? dst = some (.bytes bytes)) :
    (guard s).eval c r = pure (.word 0, r) := by
  have noCounterStorage : r.lookupStorageBase? counter = none := by
    simp [Runtime.lookupStorageBase?, hi]
  have noDestStorage : r.lookupStorageBase? s.dest = none := by
    simp [Runtime.lookupStorageBase?, hd]
  have index : ix.evalFuel 5 c r = pure (.word bytes.length, r) := by
    rw [ix, Source.Expr.evalFuel]
    simp only [noCounterStorage, hi, Runtime.derefMemoryValue, liftOk, bindPure]
  have dest : (.var s.dest : Source.Expr).evalFuel 4 c r = pure (.bytes bytes, r) := by
    rw [Source.Expr.evalFuel]
    simp only [noDestStorage, hd, Runtime.derefMemoryValue, loaded, liftOk, bindPure]
  have len : (.length (.var s.dest) : Source.Expr).evalFuel 5 c r =
      pure (.word bytes.length, r) := by
    rw [Source.Expr.evalFuel]
    simp only [noDestStorage, dest, bindPure]
    rfl
  have cleanEval (e : Source.Expr) (he : e.evalFuel 5 c r = pure (.word bytes.length, r)) :
      (clean e).evalFuel 6 c r = pure (.word bytes.length, r) := by
    rw [clean, Source.Expr.evalFuel]
    simp only [he, bindPure, cleanLength c.checked _ fits, liftOk]
  have ltSelf : Shared.ltWord bytes.length bytes.length = 0 := by
    unfold Shared.ltWord Shared.liftEvmBinary EvmYul.UInt256.lt
    have irreflexive : ¬ Shared.toEvmWord bytes.length < Shared.toEvmWord bytes.length := by
      change ¬ (Shared.toEvmWord bytes.length).val.val < (Shared.toEvmWord bytes.length).val.val
      exact Nat.lt_irrefl _
    rw [show decide (Shared.toEvmWord bytes.length < Shared.toEvmWord bytes.length) =
      false from decide_eq_false irreflexive]
    rfl
  have cmp : Source.BinaryOp.apply c.checked .lt (.word bytes.length) (.word bytes.length) =
      .ok (.word 0) := by
    simp [Source.BinaryOp.apply, Value.forceAbiLazy, Bind.bind, Except.bind,
      Source.BinaryOp.applyWord, ltSelf, Functor.map, Except.map]
  change (guard s).evalFuel 7 c r = _
  rw [Inv43Iteration.guard, Source.Expr.evalFuel]
  all_goals first | simp only [cleanEval _ index, cleanEval _ len, cmp, bindPure, liftOk] | intro h; cases h

private theorem evalWhileAtLength (s : Side) (fuel : Nat) (t : FunctionTable) (c : Context)
    (r : Runtime) (h : (guard s).eval c r = pure (.word 0, r)) :
    Source.Stmt.evalWhile (fuel + 1) t c r (guard s) (body s) = pure (.normal r) := by
  rw [Source.Stmt.evalWhile.eq_def]
  simp only [h, caughtPure, bindPure, show (Value.word 0).expectWord = .ok 0 from rfl,
    show wordTruthy 0 = false from rfl, Bool.false_eq_true, ite_false]

/-- Positive steps preserve this prefix invariant while reducing the remaining
    count and the interpreter's actual while fuel by one. -/
private theorem evalWhileCopy (s : Side) (remaining extra : Nat) (t : FunctionTable)
    (c : Context) (src dst half : Nat) (bs : List Source.Byte)
    (disjoint : src ≠ dst) (sourceFits : bs.length < R)
    (sourceBytes : ∀ b ∈ bs, b < 256)
    (r : Runtime) (i : Nat) (before : List Source.Byte)
    (count : i + remaining = before.length) (lengthFits : before.length < R)
    (range : ∀ j, j < before.length → s.offset half + j < bs.length)
    (targetBytes : ∀ b ∈ before, b < 256)
    (prefixCopied : ∀ j, j < i → before[j]? = bs[s.offset half + j]?)
    (hs : r.lookupLocal? "creationCode" = some (.memoryRef src))
    (hd : r.lookupLocal? s.dest = some (.memoryRef dst))
    (hh : r.lookupLocal? "firstLength" = some (.word half))
    (source : r.loadMemory? src = some (.bytes bs))
    (target : r.loadMemory? dst = some (.bytes before)) :
    ∃ ambient : Runtime,
      let final := atCounter ambient before.length
      Source.Stmt.evalWhile (remaining + extra + 2) t c (atCounter r i)
          (guard s) (body s) = pure (.normal final) ∧
      final.loadMemory? dst = some (.bytes ((bs.drop (s.offset half)).take before.length)) ∧
      (∀ cell, cell ≠ dst → final.loadMemory? cell = r.loadMemory? cell) ∧
      (guard s).eval c final = pure (.word 0, final) := by
  induction remaining generalizing r i before with
  | zero =>
    have done : i = before.length := by omega
    subst i
    have exactSlice : before = (bs.drop (s.offset half)).take before.length := by
      apply List.ext_getElem?
      intro j
      rw [List.getElem?_take]
      by_cases inside : j < before.length
      · rw [ite_eq_left inside, List.getElem?_drop, prefixCopied j inside]
      · rw [ite_eq_right inside, List.getElem?_eq_none (by omega)]
    have stop := guardAtLength s c (atCounter r before.length) dst before lengthFits
      (lookupCounter _ _) ((lookupDest _ _ _).trans hd) target
    refine ⟨r, ?_, ?_, ?_, stop⟩
    · simpa only [Nat.zero_add] using evalWhileAtLength s (extra + 1) t c _ stop
    · exact target.trans (congrArg (fun bytes => some (Value.bytes bytes)) exactSlice)
    · intros
      rfl
  | succ remaining ih =>
    have inside : i < before.length := by omega
    let byte := bs[s.offset half + i]'(range i inside)
    let after := before.set i byte
    let next := Inv43Copy.overwrite r dst after
    have sameLength : after.length = before.length := List.length_set
    have afterBytes : ∀ b ∈ after, b < 256 := by
      intro b member
      rcases List.mem_iff_getElem.mp member with ⟨j, inAfter, h⟩
      have read : after[j]? = some b := (List.getElem?_eq_getElem inAfter).trans (congrArg some h)
      by_cases same : i = j
      · subst j
        have eq := List.getElem?_set_self (a := byte) inside
        change after[i]? = some byte at eq
        have equal : byte = b := Option.some.inj (eq.symm.trans read)
        exact equal ▸ sourceBytes byte (List.getElem_mem ..)
      · have inBefore : j < before.length := by omega
        rw [show after[j]? = before[j]? from List.getElem?_set_ne same,
          List.getElem?_eq_getElem inBefore] at read
        have equal := Option.some.inj read
        exact equal ▸ targetBytes before[j] (List.getElem_mem ..)
    have afterPrefix : ∀ j, j < i + 1 → after[j]? = bs[s.offset half + j]? := by
      intro j hj
      by_cases same : i = j
      · subst j
        exact (List.getElem?_set_self inside).trans (List.getElem?_eq_getElem (range i inside)).symm
      · exact (List.getElem?_set_ne same).trans (prefixCopied j (by omega))
    obtain ⟨_, _, _, _, _, _, _, _, step⟩ :=
      positiveIteration s (remaining + extra) t c r src dst i half bs before
        inside lengthFits (range i inside) sourceFits sourceBytes targetBytes hs hd hh source target
    rw [exactGeneratedLoops] at step
    have select : s.select expectedLoops = .whileLoop (guard s) (body s) := by cases s <;> rfl
    change (s.select expectedLoops).eval (remaining + extra + 4) t c (atCounter r i) = _ at step
    rw [select, Source.Stmt.eval] at step
    obtain ⟨ambient, result, copied, framed, stop⟩ :=
      ih next (i + 1) after (by omega) (by rwa [sameLength])
        (by simpa only [sameLength] using range) afterBytes afterPrefix hs hd hh
        ((Inv43Copy.loadFramed r dst src after disjoint).trans source)
        (Inv43Copy.loadOverwritten r dst after)
    rw [sameLength] at result copied framed stop
    refine ⟨ambient, ?_, copied, ?_, stop⟩
    · change Source.Stmt.evalWhile (remaining + 1 + extra + 2) t c (atCounter r i)
          (guard s) (body s) = _
      rw [show remaining + 1 + extra + 2 = remaining + extra + 3 by omega]
      exact step.trans result
    · intro cell other
      exact (framed cell other).trans (Inv43Copy.loadFramed r dst cell after other)

/-- Run either imported copy loop from its zero counter in the active scope.
    Extra fuel is arbitrary. An empty destination requires no source index. -/
theorem generatedLoopCopy (s : Side) (extra : Nat) (t : FunctionTable) (c : Context)
    (r : Runtime) (src dst half : Nat) (bs before : List Source.Byte)
    (disjoint : src ≠ dst) (sourceFits : bs.length < R) (lengthFits : before.length < R)
    (range : ∀ j, j < before.length → s.offset half + j < bs.length)
    (sourceBytes : ∀ b ∈ bs, b < 256) (targetBytes : ∀ b ∈ before, b < 256)
    (hs : r.lookupLocal? "creationCode" = some (.memoryRef src))
    (hd : r.lookupLocal? s.dest = some (.memoryRef dst))
    (hh : r.lookupLocal? "firstLength" = some (.word half))
    (source : r.loadMemory? src = some (.bytes bs))
    (target : r.loadMemory? dst = some (.bytes before)) :
    ∃ final : Runtime,
      (match extractedLoops with
        | some loops => (s.select loops).eval (before.length + extra + 3) t c (atCounter r 0)
        | none => throw (SolidityFailure.revert RevertData.typeMismatch)) = pure (.normal final) ∧
      Source.Stmt.evalWhile (before.length + extra + 2) t c (atCounter r 0)
          (guard s) (body s) = pure (.normal final) ∧
      final.lookupLocal? counter = some (.word before.length) ∧
      final.loadMemory? dst = some (.bytes ((bs.drop (s.offset half)).take before.length)) ∧
      (∀ cell, cell ≠ dst → final.loadMemory? cell = r.loadMemory? cell) ∧
      (guard s).eval c final = pure (.word 0, final) := by
  obtain ⟨ambient, result, copied, framed, stop⟩ :=
    evalWhileCopy s before.length extra t c src dst half bs disjoint sourceFits sourceBytes
      r 0 before (Nat.zero_add _) lengthFits range targetBytes
      (fun _ h => (Nat.not_lt_zero _ h).elim) hs hd hh source target
  refine ⟨atCounter ambient before.length, ?_, result, lookupCounter _ _, copied, framed, stop⟩
  rw [exactGeneratedLoops]
  change (s.select expectedLoops).eval (before.length + extra + 3) t c (atCounter r 0) = _
  have select : s.select expectedLoops = .whileLoop (guard s) (body s) := by cases s <;> rfl
  rw [select, Source.Stmt.eval]
  exact result

/-- An empty allocated destination exits immediately with the same runtime.
    This case needs only the zero counter and the destination binding. -/
theorem emptyDestination (s : Side) (extra : Nat) (t : FunctionTable) (c : Context)
    (r : Runtime) (dst : Nat)
    (hd : r.lookupLocal? s.dest = some (.memoryRef dst))
    (target : r.loadMemory? dst = some (.bytes [])) :
    let entry := atCounter r 0
    (guard s).eval c entry = pure (.word 0, entry) ∧
    Source.Stmt.evalWhile (extra + 1) t c entry (guard s) (body s) = pure (.normal entry) := by
  have stop := guardAtLength s c (atCounter r 0) dst [] (by decide)
    (lookupCounter r 0) ((lookupDest s r 0).trans hd) target
  exact ⟨stop, evalWhileAtLength s extra t c _ stop⟩

end Inv43While
