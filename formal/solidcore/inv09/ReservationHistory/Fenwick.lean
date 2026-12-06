import Word

namespace Inv09.ReservationHistory

def down (n : Nat) : Nat := n &&& (n - 1)

def low (n : Nat) : Nat := n - down n

def up (n : Nat) : Nat := n + low n

abbrev capacity : Nat := 2 ^ 64

theorem down_odd (n : Nat) : down (2 * n + 1) = 2 * n := by
  unfold down
  rw [show 2 * n + 1 - 1 = 2 * n by omega]
  apply Nat.eq_of_testBit_eq
  intro i
  cases i with
  | zero => simp [Nat.testBit_zero]
  | succ i => simp [Nat.testBit_succ, Nat.and_div_two, show (2 * n + 1) / 2 = n by omega]

theorem down_even {n : Nat} (positive : 0 < n) : down (2 * n) = 2 * down n := by
  unfold down
  apply Nat.eq_of_testBit_eq
  intro i
  cases i with
  | zero => simp [Nat.testBit_zero]
  | succ i => simp [Nat.testBit_succ, Nat.and_div_two, show (2 * n - 1) / 2 = n - 1 by omega]

theorem down_lt {n : Nat} (positive : 0 < n) : down n < n :=
  Nat.lt_of_le_of_lt Nat.and_le_right (by omega)

theorem up_odd (n : Nat) : up (2 * n + 1) = 2 * (n + 1) := by
  simp [up, low, down_odd]
  omega

theorem up_even {n : Nat} (positive : 0 < n) : up (2 * n) = 2 * up n := by
  unfold up low
  rw [down_even positive]
  omega

theorem up_gt {n : Nat} (positive : 0 < n) : n < up n := by
  have := down_lt positive
  simp only [up, low]
  omega

/-- At a positive uint256 cursor Solidity's checked complement-plus-one
is the word negation. Its mask selects exactly the amount cleared by down. -/
theorem source_low {n : Nat} (positive : 0 < n) (bound : n < Word.limit) :
    n &&& ((Word.limit - 1 - n) + 1) = low n := by
  have comp : Word.limit - 1 - n + 1 = 2^256 - (n - 1 + 1) := by
    simp only [Word.limit] at *
    omega
  rw [comp]
  have subBound : n - 1 < 2^256 := by
    simp only [Word.limit] at *
    omega
  have mask : (n &&& (2^256 - (n - 1 + 1))) + down n = n := by
    have parts : (n &&& (2^256 - (n - 1 + 1))) ||| down n = n := by
      apply Nat.eq_of_testBit_eq
      intro i
      simp only [Nat.testBit_or, Nat.testBit_and, down, Nat.testBit_two_pow_sub_succ subBound]
      by_cases h : i < 256
      · simp [h]
        cases n.testBit i <;> cases (n - 1).testBit i <;> rfl
      · have bit : n.testBit i = false := by
          apply Nat.testBit_lt_two_pow
          exact Nat.lt_of_lt_of_le bound (Nat.pow_le_pow_right (by decide) (by omega))
        simp [bit]
    have disjoint : (n &&& (2^256 - (n - 1 + 1))) &&& down n = 0 := by
      apply Nat.eq_of_testBit_eq
      intro i
      simp only [Nat.testBit_and, down, Nat.zero_testBit, Nat.testBit_two_pow_sub_succ subBound]
      by_cases h : i < 256 <;> simp [h]
      cases n.testBit i <;> cases (n - 1).testBit i <;> simp
    let a := n &&& (2^256 - (n - 1 + 1))
    let b := down n
    have ha : a < 2^256 := Nat.lt_of_le_of_lt Nat.and_le_left bound
    have hb : b < 2^256 := Nat.lt_trans (down_lt positive) bound
    have hz : BitVec.ofNat 256 a &&& BitVec.ofNat 256 b = 0 := by
      apply BitVec.eq_of_toNat_eq
      simp only [BitVec.toNat_and, BitVec.toNat_ofNat, Nat.mod_eq_of_lt ha, Nat.mod_eq_of_lt hb]
      exact disjoint
    have sum := BitVec.toNat_add_of_and_eq_zero hz
    have tor := congrArg BitVec.toNat (BitVec.add_eq_or_of_and_eq_zero _ _ hz)
    have addOr : a + b = a ||| b := by
      simpa only [BitVec.toNat_or, BitVec.toNat_ofNat, Nat.mod_eq_of_lt ha,
        Nat.mod_eq_of_lt hb] using sum.symm.trans tor
    exact addOr.trans parts
  unfold low
  omega

theorem up_even_value {n : Nat} (positive : 0 < n) : ∃ q, up n = 2 * q := by
  by_cases odd : n % 2 = 1
  · exact ⟨n / 2 + 1, by conv => lhs; rw [show n = 2 * (n / 2) + 1 by omega, up_odd]⟩
  · have half : 0 < n / 2 := by omega
    exact ⟨up (n / 2), by conv => lhs; rw [show n = 2 * (n / 2) by omega, up_even half]⟩

def Covers (bucket point : Nat) : Prop := down bucket < point ∧ point ≤ bucket

instance (k p) : Decidable (Covers k p) := inferInstanceAs (Decidable (_ ∧ _))

theorem covers_up {k p : Nat} (positive : 0 < p) (earlier : p < k) :
    Covers k p ↔ Covers k (up p) := by
  by_cases odd : k % 2 = 1
  · have eq : k = 2 * (k / 2) + 1 := by omega
    have hd : down k = k - 1 := by
      conv => lhs; rw [eq, down_odd]
      omega
    have := up_gt positive
    obtain ⟨q, even⟩ := up_even_value positive
    unfold Covers
    omega
  · have half : 0 < k / 2 := by omega
    have eq : k = 2 * (k / 2) := by omega
    have hd : down k = 2 * down (k / 2) := by conv => lhs; rw [eq, down_even half]
    by_cases po : p % 2 = 1
    · have hp : up p = 2 * (p / 2 + 1) := by
        conv => lhs; rw [show p = 2 * (p / 2) + 1 by omega, up_odd]
      unfold Covers
      omega
    · have pp : 0 < p / 2 := by omega
      have hp : up p = 2 * up (p / 2) := by
        conv => lhs; rw [show p = 2 * (p / 2) by omega, up_even pp]
      have h := covers_up (k := k / 2) pp (by omega)
      unfold Covers at *
      omega
termination_by k
decreasing_by omega

theorem up_scaled (shift n : Nat) (positive : 0 < n) :
    up (2 ^ shift * n) = 2 ^ shift * up n := by
  induction shift with
  | zero => simp
  | succ shift ih =>
    rw [Nat.pow_succ', Nat.mul_assoc, up_even (Nat.mul_pos (Nat.two_pow_pos _) positive),
      ih, ← Nat.mul_assoc]

/-- Number of set bits, which is the number of nonzero read cursors. -/
def readSteps (n : Nat) : Nat :=
  if h : n = 0 then 0 else readSteps (n / 2) + n % 2
termination_by n
decreasing_by omega

private theorem readSteps_even (n : Nat) : readSteps (2 * n) = readSteps n := by
  by_cases zero : n = 0
  · simp [zero]
  · rw [readSteps.eq_def]
    simp [show 2 * n ≠ 0 by omega]

private theorem readSteps_odd (n : Nat) : readSteps (2 * n + 1) = readSteps n + 1 := by
  rw [readSteps.eq_def]
  simp [show (2 * n + 1) / 2 = n by omega]

theorem readSteps_down {n : Nat} (positive : 0 < n) :
    readSteps (down n) + 1 = readSteps n := by
  by_cases odd : n % 2 = 1
  · rw [show n = 2 * (n / 2) + 1 by omega, down_odd, readSteps_even, readSteps_odd]
  · have half : 0 < n / 2 := by omega
    have result := readSteps_down half
    conv => lhs; rw [show n = 2 * (n / 2) by omega, down_even half, readSteps_even]
    conv => rhs; rw [show n = 2 * (n / 2) by omega, readSteps_even]
    exact result
termination_by n
decreasing_by omega

theorem readSteps_bound {n width : Nat} (bound : n < 2 ^ width) : readSteps n ≤ width := by
  induction width generalizing n with
  | zero =>
    have zero : n = 0 := by simpa using bound
    rw [zero, readSteps.eq_def]
    simp
  | succ width ih =>
    by_cases zero : n = 0
    · rw [zero, readSteps.eq_def]
      simp
    · have half : n / 2 < 2 ^ width := by rw [Nat.pow_succ] at bound; omega
      have := ih half
      rw [readSteps.eq_def]
      simp only [dite_eq_right zero]
      omega

end Inv09.ReservationHistory
