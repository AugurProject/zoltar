import Inv43.CopyBoundary

open SolidCore.Solidity SolidCore.Solidity.Source
namespace Inv43Copy

private theorem evmVal (n : Nat) (hn : n < R) : (Shared.toEvmWord n).val.val = n := by
  change (n % R) % R = n
  simp [Nat.mod_eq_of_lt hn]

theorem halfWord (checked : Bool) (n : Nat) (hn : n < R) :
    BinaryOp.applyWord checked .div n 2 = .ok (n / 2) := by
  rw [BinaryOp.applyWord, checkedDiv, ite_eq_right (by decide : Shared.norm 2 ≠ 0)]
  change Except.ok (((Shared.toEvmWord n).val.val / (Shared.toEvmWord 2).val.val) % R) = _
  rw [evmVal n hn, evmVal 2 (by decide), Nat.mod_eq_of_lt (by omega : n / 2 < R)]

theorem remainderWord (checked : Bool) (n : Nat) (hn : n < R) :
    BinaryOp.applyWord checked .sub n (n / 2) = .ok (n - n / 2) := by
  have hh : n / 2 < R := by omega
  rw [BinaryOp.applyWord, checkedSub]
  simp only [show Shared.norm n = n from Nat.mod_eq_of_lt hn,
    show Shared.norm (n / 2) = n / 2 from Nat.mod_eq_of_lt hh,
    show ¬ n < n / 2 by omega, decide_false, Bool.and_false, Bool.false_eq_true, ite_false]
  change Except.ok ((((R - (Shared.toEvmWord (n / 2)).val.val) +
    (Shared.toEvmWord n).val.val) % R) % R) = _
  rw [evmVal n hn, evmVal _ hh, show (R - n / 2) + n = (n - n / 2) + R by omega,
    Nat.add_mod_right, Nat.mod_eq_of_lt (by omega : n - n / 2 < R),
    Nat.mod_eq_of_lt (by omega : n - n / 2 < R)]

private theorem checkSize (c : Context) (n size : Nat) (small : n < R)
    (h : c.checkMemoryAllocation n = .ok size) : size = n := by
  unfold Context.checkMemoryAllocation at h
  rw [show Shared.norm n = n from Nat.mod_eq_of_lt small] at h
  dsimp only at h
  split at h
  · contradiction
  · split at h
    · split at h
      · exact (Except.ok.inj h).symm
      · contradiction
    · exact (Except.ok.inj h).symm

theorem allocation (fuel : Nat) (c : Context) (r next : Runtime) (len : Source.Expr)
    (n size : Nat) (small : n < R)
    (evalLength : len.evalFuel fuel c r = pure (.word n, next))
    (success : c.checkMemoryAllocation n = .ok size) :
    (Source.Expr.newBytes len).evalFuel (fuel+1) c r =
      pure (.bytes (List.replicate n 0), next) := by
  have hword : (Value.word n).expectWord = .ok n :=
    congrArg (Except.ok (ε := RevertData)) (Nat.mod_eq_of_lt small)
  have sizeEq := checkSize c n size small success
  subst size
  have bindOk {α β : Type} (x : α) (k : α → SolI β) : (pure x >>= k) = k x := rfl
  have liftOk (x : Nat) : (liftM (.ok x : Except RevertData Nat) : SolI Nat) = pure x := rfl
  rw [Source.Expr.evalFuel]
  simp only [evalLength, bindOk, hword, liftOk, success]

/-- At the allocation/copy boundary, the sliced payloads are derived from the
    byte-index primitives and successful allocation checks, with no output supplied. -/
theorem storeBoundary (c : Context) (r r₁ r₂ : Runtime) (fuel : Nat)
    (bs : List Source.Byte) (firstLen secondLen : Source.Expr)
    (bounded : bs.length ≤ 49150) (sane : ∀ b ∈ bs, b < 256)
    (readFirst : firstLen.evalFuel fuel c r = pure (.word (bs.length / 2), r₁))
    (readSecond : secondLen.evalFuel fuel c r₁ = pure (.word (bs.length - bs.length / 2), r₂))
    (size₁ size₂ : Nat)
    (firstOK : c.checkMemoryAllocation (bs.length / 2) = .ok size₁)
    (secondOK : c.checkMemoryAllocation (bs.length - bs.length / 2) = .ok size₂) :
    let k := bs.length / 2
    let m := bs.length - k
    BinaryOp.applyWord c.checked .div bs.length 2 = .ok k ∧
    BinaryOp.applyWord c.checked .sub bs.length k = .ok m ∧
    (Source.Expr.newBytes firstLen).evalFuel (fuel+1) c r =
      pure (.bytes (List.replicate k 0), r₁) ∧
    (Source.Expr.newBytes secondLen).evalFuel (fuel+1) c r₁ =
      pure (.bytes (List.replicate m 0), r₂) ∧
    copySteps (.bytes bs) 0 k 0 (.bytes (List.replicate k 0)) = .ok (.bytes (bs.take k)) ∧
    copySteps (.bytes bs) k m 0 (.bytes (List.replicate m 0)) = .ok (.bytes (bs.drop k)) ∧
    bs.take k ++ bs.drop k = bs := by
  dsimp only
  have upper : 49150 < R := by decide
  have fits : bs.length < R := by omega
  refine ⟨halfWord _ _ fits, remainderWord _ _ fits, allocation _ _ _ _ _ _ _ (by omega) readFirst firstOK,
    allocation _ _ _ _ _ _ _ (by omega) readSecond secondOK, ?_, ?_, List.take_append_drop _ _⟩
  · simpa [window] using copyFromAllocated bs 0 (bs.length/2) (by omega) fits sane
  · have full : (bs.drop (bs.length/2)).length = bs.length - bs.length/2 := List.length_drop ..
    simpa only [window, ← full, List.take_length] using
      copyFromAllocated bs (bs.length/2) (bs.length-bs.length/2) (by omega) fits sane

/-- Execute the allocation expressions and feed their returned values to the
    corresponding copy primitives, threading the interpreter runtime. -/
def allocateAndCopy (c : Context) (r : Runtime) (fuel : Nat)
    (bs : List Source.Byte) (firstLen secondLen : Source.Expr) :
    SolI (Value × Value × Runtime) := do
  let k ← BinaryOp.applyWord c.checked .div bs.length 2
  let m ← BinaryOp.applyWord c.checked .sub bs.length k
  let (first, r₁) ← (Source.Expr.newBytes firstLen).evalFuel (fuel+1) c r
  let (second, r₂) ← (Source.Expr.newBytes secondLen).evalFuel (fuel+1) c r₁
  let first' ← copySteps (.bytes bs) 0 k 0 first
  let second' ← copySteps (.bytes bs) k m 0 second
  pure (first', second', r₂)

theorem allocatedPayloads (c : Context) (r r₁ r₂ : Runtime) (fuel : Nat)
    (bs : List Source.Byte) (firstLen secondLen : Source.Expr)
    (bounded : bs.length ≤ 49150) (sane : ∀ b ∈ bs, b < 256)
    (readFirst : firstLen.evalFuel fuel c r = pure (.word (bs.length / 2), r₁))
    (readSecond : secondLen.evalFuel fuel c r₁ = pure (.word (bs.length - bs.length / 2), r₂))
    (size₁ size₂ : Nat)
    (firstOK : c.checkMemoryAllocation (bs.length / 2) = .ok size₁)
    (secondOK : c.checkMemoryAllocation (bs.length - bs.length / 2) = .ok size₂) :
    allocateAndCopy c r fuel bs firstLen secondLen =
      pure (.bytes (bs.take (bs.length/2)), .bytes (bs.drop (bs.length/2)), r₂) := by
  obtain ⟨half, rest, first, second, copyFirst, copySecond, _⟩ :=
    storeBoundary c r r₁ r₂ fuel bs firstLen secondLen bounded sane
      readFirst readSecond size₁ size₂ firstOK secondOK
  have bindOk {α β : Type} (x : α) (k : α → SolI β) : (pure x >>= k) = k x := rfl
  have liftOk {α : Type} (x : α) : (liftM (.ok x : Except RevertData α) : SolI α) = pure x := rfl
  simp only [allocateAndCopy, half, rest, first, second, copyFirst, copySecond, bindOk, liftOk]

theorem singleton (b : Source.Byte) (hb : b < 256) :
    copySteps (.bytes [b]) 0 0 0 (.bytes []) = .ok (.bytes []) ∧
    copySteps (.bytes [b]) 0 1 0 (.bytes [0]) = .ok (.bytes [b]) := by
  refine ⟨rfl, ?_⟩
  exact copyFromAllocated [b] 0 1 (by simp) (by change 1 < R; decide) (by simpa using hb)

end Inv43Copy
