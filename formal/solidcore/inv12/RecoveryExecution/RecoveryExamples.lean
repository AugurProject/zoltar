import RecoveryExecution

namespace Inv12.RecoveryExecution

-- A wraparound base exercises modular slot arithmetic. The packed word
-- includes both neighboring flags and a high byte unrelated to funding.
private def row : Word := 0xfffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffc
private def neighbors : Word := 0xa500000000000000000000000000000000000000000000000000000000010001

private def heap (assigned : Word) : Storage :=
  store (store (store (store (fun _ => 91) (row + 2) 12) (row + 4) assigned)
    (row + 5) 78) (row + 7) neighbors

theorem positiveBasket :
    ∃ staged, executeAt (heap 7) row 55 1234 = .next staged
      (some ⟨1234, 0, 0xd20e92db, 55, 5⟩) ∧
      staged (row + 7) = neighbors + 256 ∧ staged (row + 5) = 5 ∧ staged (row + 8) = 91 := by
  refine ⟨_, rfl, ?_, ?_, ?_⟩ <;> decide +kernel

theorem zeroBasket :
    ∃ staged, executeAt (heap 12) row 55 1234 = .next staged none ∧
      staged (row + 7) = neighbors + 256 ∧ staged (row + 5) = 0 := by
  refine ⟨_, rfl, ?_, ?_⟩ <;> decide +kernel

theorem fundedSkips :
    let funded := store (heap 7) (row + 7) (neighbors + 256)
    executeAt funded row 55 1234 = .next funded none := by
  rfl

theorem underflowPanics : executeAt (heap 13) row 55 1234 = .panic := by
  rfl

#print axioms positiveBasket
#print axioms zeroBasket
#print axioms fundedSkips
#print axioms underflowPanics

end Inv12.RecoveryExecution
