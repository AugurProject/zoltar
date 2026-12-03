import SolidCore.Solidity.Interpreter

namespace Inv12.RecoveryExecution

abbrev Word := BitVec 256
abbrev Storage := Word → Word

def store (s : Storage) (slot value : Word) : Storage :=
  fun key => if key = slot then value else s key

open SolidCore.Solidity.Source (keccakWord wordToBytesBE)

def hashWords (a b : Word) : Word :=
  BitVec.ofNat 256 (keccakWord (wordToBytesBE 32 a.toNat ++ wordToBytesBE 32 b.toNat))

/-- The non-gas CALL operands at the external boundary. Input is four
selector bytes followed by the two ABI words. Output size is zero. -/
structure Withdrawal where
  target : Word
  value : Word
  selector : Word
  source : Word
  amount : Word

inductive Result where
  | panic
  | next (storage : Storage) (withdrawal : Option Withdrawal)

end Inv12.RecoveryExecution
