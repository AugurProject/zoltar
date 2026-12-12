import SolidCore.Solidity.Checked
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Uni04

def childId (parent outcome : Nat) :=
  keccakWord (storageWordBytes parent++storageWordBytes outcome)%2^248

theorem childIdFits (parent outcome : Nat) : childId parent outcome<2^248 :=
  Nat.mod_lt _ (by decide)

theorem abiPair (parent outcome : Nat) :
    abiEncodeValues? [.uint256,.uint256] [.word parent,.word outcome]=
      some (storageWordBytes parent++storageWordBytes outcome) := by
  simp [abiEncodeValues?,Ty.listAbiHeadWords?,Ty.abiHeadWords?,Ty.isDynamicAbi,Ty.staticAbiHeadWords?,
    abiEncodeValuesAux?,abiEncodeStaticValue?,abiStaticBytes?,storageWordBytes]

theorem normalizeBE (size value : Nat) : (wordToBytesBE size value).map normByte=wordToBytesBE size value := by
  induction size generalizing value with
  | zero => rfl
  | succ n ih =>
    simp [wordToBytesBE,List.map_append,ih,normByte,Shared.Account.byte]

theorem normalizePair (parent outcome : Nat) :
    (storageWordBytes parent++storageWordBytes outcome).map normByte=
      storageWordBytes parent++storageWordBytes outcome := by
  change (wordToBytesBE 32 parent++wordToBytesBE 32 outcome).map normByte=_
  rw [List.map_append,normalizeBE,normalizeBE]
  rfl

end Uni04
