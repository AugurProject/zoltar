import Inv43.LoadSource
import Inv43.CarrierComposition

namespace CarrierLoad8614
open EvmYul

private theorem toNat (n : Nat) (h : n < UInt256.size) :
    (UInt256.ofNat n).toNat = n := UInt256.toNat_ofNat_of_lt h

private theorem addNat (a b : UInt256) (h : a.toNat + b.toNat < UInt256.size) :
    (a + b).toNat = a.toNat + b.toNat := by
  change (a.toNat + b.toNat) % UInt256.size = _
  exact Nat.mod_eq_of_lt h

private theorem subOne (a : UInt256) (h : 0 < a.toNat) :
    (a - UInt256.ofNat 1).toNat = a.toNat - 1 := by
  change ((UInt256.size - 1) + a.toNat) % UInt256.size = _
  have e : UInt256.size - 1 + a.toNat = (a.toNat - 1) + UInt256.size := by
    have := a.val.isLt
    change a.toNat < UInt256.size at this
    omega
  rw [e, Nat.add_mod_right, Nat.mod_eq_of_lt]
  exact Nat.lt_of_le_of_lt (Nat.sub_le ..) a.val.isLt

private theorem zeroesZero : ffi.ByteArray.zeroes 0 = ByteArray.empty := by
  apply ByteArray.ext_iff.mpr
  apply Array.ext'
  rfl

private theorem writeTail (runtime memory : ByteArray) (dst : Nat)
    (nonempty : 0 < runtime.size) (fits : dst + (runtime.size - 1) ≤ memory.size) :
    (runtime.write 1 memory dst (runtime.size - 1)).data.toList =
      memory.data.toList.take dst ++ runtime.data.toList.drop 1 ++
      memory.data.toList.drop (dst + (runtime.size - 1)) := by
  have prefixFits : dst ≤ memory.size := by omega
  by_cases zero : runtime.size - 1 = 0
  · have one : runtime.size = 1 := by omega
    have emptyTail : runtime.data.toList.drop 1 = [] := by
      apply List.drop_eq_nil_of_le
      simpa only [Array.length_toList, ByteArray.size_data] using one.le
    simp [ByteArray.write, zero, emptyTail, List.take_append_drop]
  have lt : 1 < runtime.size := by omega
  rw [ByteArray.write, ite_eq_right zero, ite_eq_right (Nat.not_le.mpr lt), Nat.min_self,
    Nat.min_eq_right fits]
  dsimp only
  rw [Nat.sub_self, Nat.sub_eq_zero_of_le prefixFits]
  change ((runtime ++ ffi.ByteArray.zeroes 0).copySlice 1
    (memory ++ ffi.ByteArray.zeroes 0) dst ((runtime.size - 1) + 0)).data.toList = _
  rw [zeroesZero, ByteArray.append_empty, ByteArray.append_empty, Nat.add_zero]
  simp [ByteArray.copySlice, Array.toList_extract, List.take_of_length_le,
    ← ByteArray.size_data]

/-- Code images are read through exactly the address conversion of EXTCODECOPY. -/
def codeImage (s : SharedState .EVM) (addr : UInt256) : ByteArray :=
  (s.toState.lookupAccount (AccountAddress.ofUInt256 addr)).option .empty State.accountCodeImage

private theorem copyPreservesCode (s : SharedState .EVM) (addr dst start count other : UInt256) :
    codeImage (s.extCodeCopy' addr dst start count) other = codeImage s other := rfl

private theorem copyMemory (s : SharedState .EVM) (addr dst start count : UInt256) :
    (s.extCodeCopy' addr dst start count).memory =
      (codeImage s addr).write start.toNat s.memory dst.toNat count.toNat := rfl

private theorem codeSize (s : SharedState .EVM) (addr : UInt256) :
    (s.toState.extCodeSize addr).2 = UInt256.ofNat (codeImage s addr).size := by
  unfold State.extCodeSize codeImage
  dsimp only
  cases s.toState.lookupAccount (AccountAddress.ofUInt256 addr) <;> rfl

/-- Source-level successful allocation model. The supplied before comprises memory
    through the bytes header; only its extent matters to the returned data. -/
def load (s : SharedState .EVM) (first second base : UInt256) (before : List UInt8) :
    Option (List UInt8) :=
  let firstLength := (s.toState.extCodeSize first).2
  let secondLength := (s.toState.extCodeSize second).2
  let total := firstLength.toNat + secondLength.toNat
  let length := total - 2
  if total < UInt256.size ∧ 2 ≤ total ∧ before.length = base.toNat + 32 ∧
      base.toNat + 32 + length < UInt256.size then
    let allocated := { s with memory := (before ++ List.replicate length 0).toByteArray }
    let copied := copyBody allocated first second base firstLength secondLength
    some ((copied.memory.data.toList.drop (base.toNat + 32)).take length)
  else none

private theorem toListBytes (xs : List UInt8) : xs.toByteArray.data.toList = xs := by
  exact List.toList_data_toByteArray

private theorem takeLeft (xs ys : List UInt8) : (xs ++ ys).take xs.length = xs := by simp
private theorem dropLeft (xs ys : List UInt8) : (xs ++ ys).drop xs.length = ys := by simp

/-- With both STOP-prefixed code images at the supplied addresses, evaluating
    the two extracted EXTCODECOPY expressions reconstructs the payload. -/
theorem returnsPayload (s : SharedState .EVM) (first second base : UInt256)
    (before payload : List UInt8) (supported : payload.length ≤ 49_150)
    (room : base.toNat + 32 + payload.length < UInt256.size)
    (prefixSize : before.length = base.toNat + 32)
    (firstStored : codeImage s first = (0 :: payload.take (payload.length / 2)).toByteArray)
    (secondStored : codeImage s second = (0 :: payload.drop (payload.length / 2)).toByteArray) :
    load s first second base before = some payload := by
  let a := payload.take (payload.length / 2)
  let b := payload.drop (payload.length / 2)
  have ha : a.length = payload.length / 2 := by simp [a, Nat.div_le_self]
  have hb : b.length = payload.length - payload.length / 2 := by simp [b]
  obtain ⟨boundA, boundB, total, adjacent, finish⟩ :=
    CarrierComposition.loadLayout base.toNat payload.length supported
  rw [← hb] at boundB total finish
  rw [← ha] at boundA total adjacent finish
  have ab : a.length + b.length = payload.length := by omega
  have firstSize : (codeImage s first).size = a.length + 1 := by
    rw [firstStored, List.size_toByteArray, List.length_cons]
  have secondSize : (codeImage s second).size = b.length + 1 := by
    rw [secondStored, List.size_toByteArray, List.length_cons]
  have large : 65_536 < UInt256.size := by decide
  have sizeA := toNat (a.length + 1) (by omega)
  have sizeB := toNat (b.length + 1) (by omega)
  unfold load
  rw [codeSize, codeSize, firstSize, secondSize]
  dsimp only
  rw [sizeA, sizeB, ite_eq_left ⟨by omega, by omega, prefixSize, by rwa [total]⟩, total]
  unfold copyBody
  dsimp only
  rw [copyMemory, copyPreservesCode, copyMemory]
  -- Use the actual word operations from the emitted Yul, checking that none wraps.
  have n32 : (UInt256.ofNat 32).toNat = 32 := rfl
  have n31 : (UInt256.ofNat 31).toNat = 31 := rfl
  have n1 : (UInt256.ofNat 1).toNat = 1 := rfl
  have destA := addNat base (UInt256.ofNat 32) (by omega)
  have inner := addNat base (UInt256.ofNat 31) (by omega)
  have destB := addNat (base + UInt256.ofNat 31) (UInt256.ofNat (a.length + 1)) (by omega)
  have countA := subOne (UInt256.ofNat (a.length + 1)) (by omega)
  have countB := subOne (UInt256.ofNat (b.length + 1)) (by omega)
  simp only [destA, destB, inner, countA, countB, sizeA, sizeB, n1, n31, n32]
  rw [← prefixSize]
  have startB : base.toNat + 31 + (a.length + 1) = before.length + a.length := by omega
  rw [startB, Nat.add_sub_cancel, Nat.add_sub_cancel]
  let initial := (before ++ List.replicate payload.length 0).toByteArray
  have initialSize : initial.size = before.length + payload.length := by
    simp [initial, List.size_toByteArray]
  let copiedA := (codeImage s first).write 1 initial before.length a.length
  have tailA : (codeImage s first).data.toList.drop 1 = a := by
    rw [firstStored, toListBytes]
    rfl
  have tailB : (codeImage s second).data.toList.drop 1 = b := by
    rw [secondStored, toListBytes]
    rfl
  have resultA : copiedA.data.toList = before ++ a ++ List.replicate b.length 0 := by
    have result := writeTail (codeImage s first) initial before.length (by omega) (by omega)
    rw [firstSize, Nat.add_sub_cancel, tailA] at result
    have remaining : (before ++ List.replicate payload.length (0 : UInt8)).drop
        (before.length + a.length) = List.replicate b.length 0 := by
      rw [List.drop_append, List.drop_eq_nil_of_le (by omega), List.nil_append,
        Nat.add_sub_cancel_left, List.drop_replicate]
      congr 1
      omega
    simpa only [copiedA, initial, toListBytes, takeLeft, remaining] using result
  have copiedSize : copiedA.size = before.length + a.length + b.length := by
    have len := congrArg List.length resultA
    simpa only [Array.length_toList, ByteArray.size_data, List.length_append,
      List.length_replicate] using len
  have resultB := writeTail (codeImage s second) copiedA (before.length + a.length)
    (by omega) (by omega)
  rw [secondSize, Nat.add_sub_cancel, tailB, resultA] at resultB
  have front : (before ++ a ++ List.replicate b.length (0 : UInt8)).take
      (before.length + a.length) = before ++ a := by
    rw [← List.length_append, takeLeft]
  have back : (before ++ a ++ List.replicate b.length (0 : UInt8)).drop
      (before.length + a.length + b.length) = [] := by
    apply List.drop_eq_nil_of_le
    simp only [List.length_append, List.length_replicate]
    omega
  rw [front, back, List.append_nil] at resultB
  change some ((((codeImage s second).write 1 copiedA (before.length + a.length) b.length).data.toList.drop
    before.length).take payload.length) = some payload
  rw [resultB, List.append_assoc, dropLeft]
  have payloadEq : a ++ b = payload := by
    exact CarrierComposition.readBack payload (0 :: a) (0 :: b) rfl rfl
  rw [payloadEq, List.take_length]

end CarrierLoad8614
