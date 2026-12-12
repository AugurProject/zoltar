import SolidCore.Solidity.Checked

namespace Inv54.QuoteWrapper

open SolidCore.Solidity SolidCore.Solidity.Source

def foldBytes (bytes : List Nat) (initial : Nat) : Nat :=
  bytes.foldl (fun acc byte => acc * 256 + Source.normByte byte) initial

@[simp] theorem wordToBytes_length (n value : Nat) :
    (ABI.wordToBytesBE n value).length = n := by
  induction n generalizing value with
  | zero => rfl
  | succ n ih => simp [ABI.wordToBytesBE, ih]

theorem normalize_wordToBytes (n value : Nat) :
    ABI.normalizeBytes (ABI.wordToBytesBE n value) = ABI.wordToBytesBE n value := by
  induction n generalizing value with
  | zero => rfl
  | succ n ih =>
    rw [ABI.wordToBytesBE]
    simp only [ABI.normalizeBytes, Shared.External.normalizeBytes, List.map_append,
      List.map_cons, List.map_nil]
    change ABI.normalizeBytes (ABI.wordToBytesBE n (value / 256)) ++
      [value % 256 % 256] = _
    rw [ih, Nat.mod_mod]
    rfl

theorem fold_wordToBytes (n value initial : Nat) (fits : value < 256 ^ n) :
    foldBytes (ABI.wordToBytesBE n value) initial = initial * 256 ^ n + value := by
  induction n generalizing value with
  | zero =>
    have : value = 0 := by simp at fits; omega
    simp [ABI.wordToBytesBE, foldBytes, this]
  | succ n ih =>
    have small : value / 256 < 256 ^ n := by
      rw [Nat.div_lt_iff_lt_mul (by decide : 0 < 256)]
      simpa [Nat.pow_succ] using fits
    simp only [ABI.wordToBytesBE, foldBytes, List.foldl_append, List.foldl_cons, List.foldl_nil]
    change foldBytes (ABI.wordToBytesBE n (value / 256)) initial * 256 +
      Source.normByte (Source.normByte value) = _
    rw [ih _ small, Nat.add_mul, Nat.pow_succ, Nat.mul_assoc]
    simp only [Source.normByte, Shared.Account.byte, Nat.mod_mod]
    have := Nat.mod_add_div value 256
    omega

theorem read_encoded_word (value : BitVec 256) :
    ABI.readWord? (ABI.encodeWord value.toNat) 0 = some value.toNat := by
  have clean : Shared.norm value.toNat = value.toNat := Nat.mod_eq_of_lt value.isLt
  have fits : value.toNat < 256 ^ 32 := value.isLt
  have take : (ABI.wordToBytesBE 32 value.toNat).take 32 = ABI.wordToBytesBE 32 value.toNat :=
    List.take_of_length_le (by rw [wordToBytes_length])
  simp [ABI.readWord?, ABI.readBytes?, ABI.encodeWord, ABI.wordBytes, clean,
    take, normalize_wordToBytes, ABI.bytesToWordBE]
  change Shared.norm (foldBytes (ABI.wordToBytesBE 32 value.toNat) 0) = _
  rw [fold_wordToBytes 32 _ _ fits, Nat.zero_mul, Nat.zero_add, clean]

theorem read_encoded_selector (value : Nat) (tail : ABI.Bytes) (fits : value < 256 ^ 4) :
    ABI.readSelector? (ABI.encodeSelector value ++ tail) = some value := by
  have clean : Shared.norm value = value :=
    Nat.mod_eq_of_lt (Nat.lt_trans fits (by decide : 256 ^ 4 < 2 ^ 256))
  have length : (ABI.encodeSelector value).length = 4 := wordToBytes_length _ _
  have take : (ABI.encodeSelector value ++ tail).take 4 = ABI.encodeSelector value := by
    rw [List.take_append_of_le_length (Nat.le_of_eq length.symm)]
    exact List.take_of_length_le (Nat.le_of_eq length)
  have size : 4 ≤ (ABI.encodeSelector value ++ tail).length := by simp [length]
  simp only [ABI.readSelector?, ABI.readBytes?, ABI.selectorBytes, List.drop_zero]
  rw [ite_eq_left size, take]
  simp only [ABI.encodeSelector, clean, normalize_wordToBytes, ABI.bytesToWordBE, Option.some.injEq]
  change Shared.norm (foldBytes (ABI.wordToBytesBE 4 value) 0) = _
  rw [fold_wordToBytes 4 _ _ fits, Nat.zero_mul, Nat.zero_add, clean]

private theorem selector_word_bound (bytes : List Nat) :
    Keccak.wordFromBytesBE bytes < 2 ^ (8 * bytes.length) := by
  induction bytes with
  | nil => decide
  | cons byte bytes ih =>
    let pow := 2 ^ (8 * bytes.length)
    have digit : byte % 256 ≤ 255 := by omega
    have mul := Nat.mul_le_mul_right pow digit
    have next : 2 ^ (8 * (byte :: bytes).length) = pow * 256 := by
      rw [List.length_cons, Nat.mul_succ, Nat.pow_add]
    rw [next]
    change byte % 256 * pow + Keccak.wordFromBytesBE bytes < pow * 256
    change Keccak.wordFromBytesBE bytes < pow at ih
    omega

theorem signature_selector_fits (signature : String) :
    ABI.selectorFromSignature signature < 256 ^ 4 := by
  let bytes := (Keccak.keccak256String signature).take 4
  have length : 8 * bytes.length ≤ 32 := by
    have h : bytes.length ≤ 4 := List.length_take_le ..
    omega
  have bounded := Nat.lt_of_lt_of_le (selector_word_bound bytes)
    (Nat.pow_le_pow_right (by decide : 0 < 2) length)
  change Keccak.wordFromBytesBE bytes % 2 ^ 256 < 256 ^ 4
  rw [Nat.mod_eq_of_lt (Nat.lt_trans bounded (by decide : 2 ^ 32 < 2 ^ 256))]
  exact bounded

theorem encode_uint_return (amount : Nat) :
    ABI.encodeValues? [.uint256] [Source.Value.word amount] = some (ABI.encodeWord amount) := by
  simp [ABI.encodeValues?, ABI.Ty.listAbiHeadWords?, ABI.Ty.abiHeadWords?,
    ABI.Ty.isDynamicAbi, ABI.Ty.staticAbiHeadWords?, ABI.encodeValuesAux?, ABI.encodeStaticValue?]

end Inv54.QuoteWrapper

#print axioms Inv54.QuoteWrapper.read_encoded_word
#print axioms Inv54.QuoteWrapper.read_encoded_selector
#print axioms Inv54.QuoteWrapper.signature_selector_fits
#print axioms Inv54.QuoteWrapper.encode_uint_return
