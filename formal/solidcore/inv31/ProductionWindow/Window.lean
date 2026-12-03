import Std

namespace ProductionWindow

def prefixCost : Nat := 209
def emptySuffix : Nat := 2276
def dataSuffix : Nat := 2472

def words (n : Nat) := (n + 31) / 32
def memCost (w : Nat) := 3 * w + w * w / 512

-- The encoder's trailing MSTORE has already paid through base + 164 + n.
-- Its free pointer rounds the occupied ABI encoding to a whole word.
theorem encodedRegion (baseWords n : Nat) :
    32 * baseWords + 132 + 32 * words n ≤ 32 * baseWords + 164 + n ∧
    words (32 * baseWords + 132 + 32 * words n) ≤ words (32 * baseWords + 164 + n) := by
  unfold words
  omega

theorem callWindow (g limit access : Nat)
    (guard : g > limit + (limit + 62) / 63 + 100000) (cold : access ≤ 2600) :
    let available := g - prefixCost - access
    limit ≤ available - available / 64 ∧
    ∀ spent ≤ limit, g - (prefixCost + access + spent) ≥ (limit + 62) / 63 + 97192 ∧
      prefixCost + access + spent ≤ limit + 2809 := by
  dsimp [prefixCost]
  constructor
  · omega
  · intro spent allowance
    omega

theorem memoryCap (w : Nat) (paid : memCost w ≤ 16777216) : w ≤ 100000 := by
  apply Classical.byContradiction
  intro h
  have large : 100000 * 100000 ≤ w * w := Nat.mul_le_mul (by omega) (by omega)
  unfold memCost at paid
  omega

-- 16 data words, one length word and one event word.
theorem returnWords (n : Nat) (bounded : n ≤ 512) : words n + 2 ≤ 18 := by
  unfold words
  omega

theorem growth (w d : Nat) (wcap : w ≤ 100000) (dcap : d ≤ 18) :
    memCost (w + d) ≤ memCost w + 7200 := by
  have cross := Nat.mul_le_mul wcap dcap
  have cross' := Nat.mul_le_mul dcap wcap
  have small := Nat.mul_le_mul dcap dcap
  simp only [memCost, Nat.add_mul, Nat.mul_add]
  omega

theorem eventWindow (g limit access spent n w d : Nat)
    (guard : g > limit + (limit + 62) / 63 + 100000)
    (cold : access ≤ 2600) (callee : spent ≤ limit)
    (bounded : n ≤ 512) (paid : memCost w ≤ 16777216) (extent : d ≤ words n + 2) :
    let total := prefixCost + access + spent + (if n = 0 then emptySuffix else dataSuffix) +
        3 * words n + (memCost (w + d) - memCost w)
    total ≤ limit + 12529 ∧ g ≥ total + (limit + 62) / 63 + 87472 := by
  have extra := growth w d (memoryCap w paid) (Nat.le_trans extent (returnWords n bounded))
  dsimp only [prefixCost, emptySuffix, dataSuffix]
  split <;> unfold words at * <;> omega

-- A successful canonical wrapper has no ABI return values. Its clone returns zero bytes.
theorem successWindow (g limit access spent w d : Nat)
    (guard : g > limit + (limit + 62) / 63 + 100000)
    (cold : access ≤ 2600) (callee : spent ≤ limit)
    (paid : memCost w ≤ 16777216) (extent : d ≤ 1) :
    let total := prefixCost + access + spent + emptySuffix + (memCost (w + d) - memCost w)
    total ≤ limit + 5479 ∧ g ≥ total + (limit + 62) / 63 + 94522 := by
  have cap := memoryCap w paid
  have cross := Nat.mul_le_mul cap extent
  have cross' := Nat.mul_le_mul extent cap
  have small := Nat.mul_le_mul extent extent
  dsimp only [prefixCost, emptySuffix]
  simp only [memCost, Nat.add_mul, Nat.mul_add]
  omega

#print axioms successWindow
#print axioms encodedRegion
#print axioms callWindow
#print axioms eventWindow

end ProductionWindow
