import SolidCore.Solidity.Checked

open SolidCore.Solidity SolidCore.Solidity.Source
namespace Inv43Copy

abbrev R := Shared.wordModulus

private theorem evmVal (n : Nat) (hn : n < R) : (Shared.toEvmWord n).val.val = n := by
  change (n % R) % R = n
  simp [Nat.mod_eq_of_lt hn]

theorem addIndex (checked : Bool) (a b : Nat) (fits : a + b < R) :
    BinaryOp.applyWord checked .add a b = .ok (a + b) := by
  have ha : a < R := by omega
  have hb : b < R := by omega
  rw [BinaryOp.applyWord, checkedAdd]
  simp only [show Shared.norm a = a from Nat.mod_eq_of_lt ha,
    show Shared.norm b = b from Nat.mod_eq_of_lt hb,
    show ¬ wordModulus ≤ a + b from Nat.not_le.mpr fits, decide_false, Bool.and_false, Bool.false_eq_true, ite_false]
  change Except.ok ((((Shared.toEvmWord a).val.val + (Shared.toEvmWord b).val.val) % R) % R) = _
  rw [evmVal a ha, evmVal b hb, Nat.mod_mod, Nat.mod_eq_of_lt fits]

/-- Value-level iteration of the checked lowering's source read and destination write. -/
def copySteps (source : Value) (offset : Nat) :
    Nat → Nat → Value → Except RevertData Value
  | 0, _, dest => .ok dest
  | n+1, i, dest => do
      let sourceIndex ← BinaryOp.applyWord true .add offset i
      let byte ← source.index? sourceIndex
      let dest' ← dest.setIndex? i byte
      let next ← BinaryOp.applyWord true .add i 1
      copySteps source offset n next dest'

private theorem normBytes (xs : List Source.Byte) (h : ∀ b ∈ xs, b < 256) :
    xs.map normByte = xs := by
  induction xs with
  | nil => rfl
  | cons a xs ih =>
    simp [show normByte a = a from Nat.mod_eq_of_lt (h a (by simp)),
      ih (fun b hb => h b (by simp [hb]))]

private theorem getAt {α : Type} (xs : List α) (i : Nat) (h : i < xs.length) :
    listGet? xs i = some xs[i] := by
  induction xs generalizing i with
  | nil => simp at h
  | cons a xs ih =>
    cases i with
    | zero => rfl
    | succ i => exact ih i (by simpa using h)

private theorem updateFront (front tail : List Source.Byte) (b : Source.Byte) :
    listUpdateAt? (front ++ 0 :: tail) front.length b = some (front ++ b :: tail) := by
  induction front with
  | nil => rfl
  | cons a xs ih => simp [listUpdateAt?, ih]

def window (bs : List Source.Byte) (offset count : Nat) := (bs.drop offset).take count

theorem copySteps_exact (bs : List Source.Byte) (offset count remaining i : Nat)
    (bounds : offset + count ≤ bs.length) (fits : bs.length < R)
    (sane : ∀ b ∈ bs, b < 256) (left : i + remaining = count) :
    copySteps (.bytes bs) offset remaining i
        (.bytes ((window bs offset i) ++ List.replicate remaining 0)) =
      .ok (.bytes (window bs offset count)) := by
  induction remaining generalizing i with
  | zero =>
    simp at left
    subst i
    simp [copySteps]
  | succ n ih =>
    have inside : offset+i < bs.length := by omega
    have dropInside : i < (bs.drop offset).length := by simp; omega
    have frontLen : (window bs offset i).length = i := by
      simp [window, Nat.min_eq_left (show i ≤ bs.length - offset by omega)]
    have byteMem : bs[offset+i] ∈ bs := List.getElem_mem ..
    have saneDest : ∀ b ∈ window bs offset i ++ List.replicate (n+1) 0, b < 256 := by
      intro b hb
      rcases List.mem_append.mp hb with hw | hz
      · exact sane b (List.mem_of_mem_drop (List.mem_of_mem_take hw))
      · rw [List.eq_of_mem_replicate hz]
        decide
    have read : (Value.bytes bs).index? (offset+i) = .ok (.word bs[offset+i]) := by
      simp only [Value.index?, normBytes bs sane,
        show Shared.norm (offset+i) = offset+i from Nat.mod_eq_of_lt (by omega : offset+i < R),
        getAt bs (offset+i) inside]
    have nextFront : window bs offset (i+1) = window bs offset i ++ [bs[offset+i]] := by
      simp only [window, List.take_succ_eq_append_getElem dropInside, List.getElem_drop]
    have write :
        (Value.bytes (window bs offset i ++ List.replicate (n+1) 0)).setIndex? i (.word bs[offset+i]) =
          .ok (.bytes (window bs offset (i+1) ++ List.replicate n 0)) := by
      have nb : normByte bs[offset+i] = bs[offset+i] := Nat.mod_eq_of_lt (sane _ byteMem)
      have wb : Shared.norm bs[offset+i] = bs[offset+i] :=
        Nat.mod_eq_of_lt (lt_trans (sane _ byteMem) (by decide : 256 < R))
      simp only [Value.setIndex?, Value.asWord?, wb, nb,
        show Shared.norm i = i from Nat.mod_eq_of_lt (by omega : i < R),
        List.replicate_succ, nextFront, List.append_assoc, List.singleton_append]
      have h := updateFront (window bs offset i) (List.replicate n 0) bs[offset+i]
      rw [frontLen] at h
      rw [show List.map normByte (window bs offset i ++ 0 :: List.replicate n 0) = _ from normBytes _ saneDest, h]
    simp only [copySteps, addIndex true offset i (by omega), addIndex true i 1 (by omega),
      read, write, Bind.bind, Except.bind]
    exact ih (i+1) (by omega)

theorem copyFromAllocated (bs : List Source.Byte) (offset count : Nat)
    (bounds : offset + count ≤ bs.length) (fits : bs.length < R)
    (sane : ∀ b ∈ bs, b < 256) :
    copySteps (.bytes bs) offset count 0 (.bytes (List.replicate count 0)) =
      .ok (.bytes (window bs offset count)) := by
  simpa [window] using copySteps_exact bs offset count count 0 bounds fits sane (by omega)

end Inv43Copy
