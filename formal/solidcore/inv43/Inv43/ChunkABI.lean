import Inv43.SuffixTrace

open SolidCore.Solidity.Shared (norm)
open SolidCore.Solidity.Source EvmCompiler.Simulation
open Inv43Creation Inv43Creation.CheckedEntry

namespace Inv43ChunkABI

private theorem normList (xs : List Byte) (clean : ∀ b ∈ xs, b < 256) :
    xs.map normByte = xs := by
  induction xs with
  | nil => rfl
  | cons b rest ih =>
    simp only [List.map_cons]
    rw [show normByte b = b from Nat.mod_eq_of_lt (clean b (by simp))]
    rw [ih (fun x mem => clean x (by simp [mem]))]

private theorem wordLength (n v : Nat) : (wordToBytesBE n v).length = n := by
  induction n generalizing v with
  | zero => rfl
  | succ n ih => simp [wordToBytesBE, ih]

private theorem wordClean (n v : Nat) : (wordToBytesBE n v).map normByte = wordToBytesBE n v := by
  induction n generalizing v with
  | zero => rfl
  | succ n ih => simp [wordToBytesBE, ih, normByte, SolidCore.Solidity.Shared.Account.byte]

private theorem wordFold (n v : Nat) :
    (wordToBytesBE n v).foldl (fun acc b => acc * 256 + normByte b) 0 = v % 256 ^ n := by
  induction n generalizing v with
  | zero => exact (Nat.mod_one v).symm
  | succ n ih =>
    simp only [wordToBytesBE, List.foldl_append, List.foldl_cons, List.foldl_nil, ih]
    simp only [normByte, SolidCore.Solidity.Shared.Account.byte, Nat.mod_mod]
    rw [Nat.pow_succ', Nat.mod_mul]
    ac_rfl

private theorem readPrefix (prefixBytes rest : List Byte) :
    readBytes? (prefixBytes ++ rest) 0 prefixBytes.length = some (prefixBytes.map normByte) := by
  simp [readBytes?]

private theorem readWordPrefix (v : Nat) (rest : List Byte) (fit : v < 256 ^ 32) :
    readWord? (wordToBytesBE 32 v ++ rest) 0 = some v := by
  unfold readWord?
  rw [show wordBytes = (wordToBytesBE 32 v).length by rw [wordLength]; rfl, readPrefix, wordClean]
  simp only [bytesToWordBE, wordFold, norm,
    show SolidCore.Solidity.Shared.wordModulus = 256 ^ 32 by rfl, Nat.mod_eq_of_lt fit]

private theorem payloadClean (payload : List UInt8) :
    (payload.map UInt8.toNat).map normByte = payload.map UInt8.toNat := by
  apply normList
  intro b mem
  obtain ⟨x, _, rfl⟩ := List.mem_map.mp mem
  exact x.toNat_lt_size

private theorem encodedClean (payload : List UInt8) :
    (encodedPayload payload).map normByte = encodedPayload payload := by
  simp only [encodedPayload, abiPadRightWord, List.map_append, wordClean, payloadClean,
    List.map_replicate, show normByte 0 = 0 from rfl]

private theorem byteArrayListLoop (bs : ByteArray) (i : Nat) (rev : List UInt8) :
    ByteArray.toList.loop bs i rev = rev.reverse ++ bs.data.toList.drop i := by
  rw [ByteArray.toList.loop]
  split
  next inside =>
    have insideList : i < bs.data.toList.length := by simpa only [ByteArray.size, Array.length_toList] using inside
    rw [byteArrayListLoop bs (i + 1), List.drop_eq_getElem_cons insideList]
    have inArray : i < bs.data.size := inside
    cases bs with
    | mk data =>
      simp only [ByteArray.get!, getElem!_pos data i inArray, List.reverse_cons, List.append_assoc,
        List.singleton_append, Array.getElem_toList]
  next outside =>
    have pastEnd : bs.data.toList.length ≤ i := by simpa only [ByteArray.size, Array.length_toList] using Nat.le_of_not_gt outside
    simp only [List.drop_eq_nil_of_le pastEnd, List.append_nil]
termination_by bs.size - i
decreasing_by omega

private theorem byteArrayList (bs : ByteArray) : bs.toList = bs.data.toList := by
  simp [ByteArray.toList, byteArrayListLoop]

private theorem byteArrayRoundTrip (bs : List Byte) :
    byteArrayToBytes (bytesToByteArray bs) = bs.map normByte := by
  simp only [byteArrayToBytes, bytesToByteArray, byteArrayList, List.map_map,
    UInt8.toNat_ofNat', Function.comp_def]
  rfl

private theorem namedBoundary (c : Context) (payload : List UInt8) :
    decodeCreationInitCode? (chunkRequest c ((encodedPayload payload).map normByte)).initCode =
      some ("CreationCodeChunk", encodedPayload payload) := by
  let nameBytes := "CreationCodeChunk".toUTF8.toList.map UInt8.toNat
  have nameLength : nameBytes.length = 17 := by
    simpa only [nameBytes, List.length_map, byteArrayList, Array.length_toList] using
      (show "CreationCodeChunk".toUTF8.data.size = 17 from rfl)
  have cleanName : nameBytes.map normByte = nameBytes := payloadClean _
  have nameWordLength : (wordToBytesBE 32 17).length = 32 := wordLength _ _
  rw [encodedClean]
  change decodeCreationInitCode?
    (bytesToByteArray (wordToBytesBE 32 nameBytes.length ++ nameBytes ++ encodedPayload payload)) = _
  unfold decodeCreationInitCode?
  rw [byteArrayRoundTrip, nameLength]
  simp only [List.map_append, wordClean, cleanName, encodedClean, List.append_assoc]
  have nameHead := readPrefix (wordToBytesBE 32 17) (nameBytes ++ encodedPayload payload)
  rw [nameWordLength, wordClean] at nameHead
  simp only [nameHead]
  have decodedLength : bytesToWordBE (wordToBytesBE 32 17) = 17 := by decide
  rw [decodedLength]
  have nameField : readBytes? (wordToBytesBE 32 17 ++ (nameBytes ++ encodedPayload payload)) 32 17 =
      some nameBytes := by
    have readName := readPrefix nameBytes (encodedPayload payload)
    rw [nameLength, cleanName] at readName
    simpa only [readBytes?, List.drop_left' nameWordLength, List.drop_zero] using readName
  simp only [nameField]
  have nameRoundTrip : bytesToByteArray nameBytes = "CreationCodeChunk".toUTF8 := by
    simp only [nameBytes, byteArrayList, bytesToByteArray, List.map_map, Function.comp_def,
      UInt8.ofNat_toNat, List.map_id']
  have decodedName : String.fromUTF8? "CreationCodeChunk".toUTF8 = some "CreationCodeChunk" := by
    unfold String.fromUTF8?
    have valid : "CreationCodeChunk".toUTF8.IsValidUTF8 := "CreationCodeChunk".isValidUTF8
    rw [dite_eq_left valid]
    rfl
  simp only [nameRoundTrip, decodedName]
  have suffix : (wordToBytesBE 32 17 ++ (nameBytes ++ encodedPayload payload)).drop (32 + 17) =
      encodedPayload payload := by
    rw [← List.drop_drop, List.drop_left' nameWordLength, List.drop_left' nameLength]
  simp only [suffix]

private theorem decodePayload (payload : List UInt8)
    (allocationFits : 128 + (((payload.length + 31) / 32) * 32 + 32) ≤ 0xffffffffffffffff) :
    abiDecodeValuesWithCleanupsExcept? [.bytesCalldata] [.memoryEager .none]
      (encodedPayload payload) = .ok [bytesValue payload] := by
  have lengthFits : payload.length < 256 ^ 32 := by omega
  have head : readWord? (encodedPayload payload) 0 = some 32 := by
    simpa only [encodedPayload, List.append_assoc, wordBytes] using
      readWordPrefix 32 (wordToBytesBE 32 payload.length ++ abiPadRightWord (payload.map UInt8.toNat)) (by decide)
  have length : readWord? (encodedPayload payload) 32 = some payload.length := by
    let tail := wordToBytesBE 32 payload.length ++ abiPadRightWord (payload.map UInt8.toNat)
    have shift : readWord? (wordToBytesBE 32 32 ++ tail) 32 = readWord? tail 0 := by
      simp only [readWord?, readBytes?, List.drop_left' (wordLength 32 32), List.drop_zero]
    rw [show encodedPayload payload = wordToBytesBE 32 32 ++ tail by
      simp only [encodedPayload, List.append_assoc, wordBytes, tail]]
    rw [shift]
    exact readWordPrefix payload.length _ lengthFits
  have rawBytes : readBytes? (encodedPayload payload) 64 payload.length =
      some (payload.map UInt8.toNat) := by
    unfold encodedPayload
    simp only [wordBytes, List.append_assoc, readBytes?]
    rw [show 64 = 32 + 32 by decide, ← List.drop_drop,
      List.drop_left' (wordLength 32 32), List.drop_left' (wordLength 32 payload.length)]
    rw [abiPadRightWord, payloadClean]
    simpa only [readBytes?, List.drop_zero, payloadClean, List.length_map] using
      readPrefix (payload.map UInt8.toNat)
        (List.replicate (abiPaddingLength (payload.map UInt8.toNat).length) 0)
  have present : ¬ (encodedPayload payload).length < 32 := by
    simp [encodedPayload, wordLength, wordBytes]
  have alloc : abiCheckAllocationAt? 128 true payload.length = .ok () := by
    have length64 : payload.length ≤ 0xffffffffffffffff := by omega
    rw [abiCheckAllocationAt?, norm, show SolidCore.Solidity.Shared.wordModulus = 256 ^ 32 by rfl,
      Nat.mod_eq_of_lt lengthFits]
    simp only [wordBytes, ite_true, Nat.not_lt_of_ge length64, Nat.not_lt_of_ge allocationFits,
      ite_false]
  simp [abiDecodeValuesWithCleanupsExcept?, abiDecodeValuesWithCleanupsAtExcept?,
    Ty.listAbiHeadWords?, Ty.abiHeadWords?, Ty.isDynamicAbi, abiDecodeOpt,
    abiDecodeValuesWithCleanupsAux?, abiCheckTopLevelAllocationAt?,
    abiDecodeValueAt?, Ty.abiDecodeFuel, abiDecodeValueAtWithFuel?, abiCheckAllocation?,
    Bind.bind, Except.bind, Pure.pure, Except.pure, wordBytes, present, head, length, alloc,
    rawBytes, bytesValue, AbiCleanup.accepts]

/-- Recover the checked constructor's singleton typed argument from the
    request emitted for either reached store buffer. Bytes 0–31 encode the
    name length and bytes 32–48 carry the name. The ABI tuple starts at
    byte 49, where its offset is relative to that ABI tuple. -/
theorem recoverReachedChunkArgument (c : Context) (payload : List UInt8)
    (allocationFits : 128 + (((payload.length + 31) / 32) * 32 + 32) ≤ 0xffffffffffffffff) :
    let request := chunkRequest c ((encodedPayload payload).map normByte)
    decodeCreationInitCode? request.initCode = some ("CreationCodeChunk", encodedPayload payload) ∧
      (do
        let (_, args) ← decodeCreationInitCode? request.initCode
        (abiDecodeValuesWithCleanupsExcept?
          (constructor.params.map (·.ty)) constructor.paramAbiCleanups args).toOption)
      = some [bytesValue payload] := by
  dsimp only [constructor, List.map]
  simp only [namedBoundary, Bind.bind, Option.bind, decodePayload payload allocationFits,
    Except.toOption, and_self]

#print axioms recoverReachedChunkArgument

end Inv43ChunkABI
