import Inv32Generated
import Mathlib.Tactic.Ring

open SolidCore.Solidity
namespace Inv32Source
/-- One observed call of the generated `TwoWayConstantProductMathHarness` quote functions,
    which return one word on main. -/
inductive Outcome where
  | returned (amount : Nat)
  | reverted
  | failed
  deriving DecidableEq

def quote (name : String) (x y amount fee : Nat) : Outcome := Id.run do
  let .ok c := TypeCheck.CheckedInput.contract Inv32Generated.importedSourceUnit "TwoWayConstantProductMathHarness" | return .failed
  match TypeCheck.CheckedContract.call 50000 c (.name name) Source.State.empty
    ([x,y,amount,fee].map fun n => .word n) with
  | .ok (.returned _ [.word a]) => return .returned a
  | .ok (.reverted _ _) => return .reverted
  | _ => return .failed

def leastSufficient (x y target fee gross : Nat) : Prop :=
  quote "quoteExactOutput" x y target fee = .returned gross ∧
  (∃ out, quote "quoteExactInput" x y gross fee = .returned out ∧ target ≤ out) ∧
  ∀ smaller, smaller < gross →
    quote "quoteExactInput" x y smaller fee = .reverted ∨
    ∃ out, quote "quoteExactInput" x y smaller fee = .returned out ∧ out < target

-- The catalogue example: at reserves (1, 4) with no fee, a target of 1 costs 1,
-- and that input buys 2.
theorem overshoot : leastSufficient 1 4 1 0 1 := by
  refine ⟨by native_decide, ⟨2, by native_decide, by decide⟩, ?_⟩
  intro smaller below
  have : smaller = 0 := by omega
  subst smaller
  exact Or.inl (by native_decide)

-- At reserves (3, 10) and a 10% fee, a target of 4 costs three gross units.
-- Two units buy 3 and one unit buys 2.
theorem roundedFee : leastSufficient 3 10 4 1000 3 := by
  refine ⟨by native_decide, ⟨4, by native_decide, by decide⟩, ?_⟩
  intro smaller below
  have : smaller = 0 ∨ smaller = 1 ∨ smaller = 2 := by omega
  rcases this with rfl | rfl | rfl
  · exact Or.inl (by native_decide)
  · exact Or.inr ⟨2, by native_decide, by decide⟩
  · exact Or.inr ⟨3, by native_decide, by decide⟩

-- Full-word operands take both exact binary-search branches.
theorem wideDenominatorBoundary :
    let m := 2^256 - 1
    quote "quoteExactOutput" m 4 2 0 = .returned m ∧
    quote "quoteExactInput" m 4 m 0 = .returned 2 ∧
    quote "quoteExactInput" m 4 (m-1) 0 = .returned 1 := by native_decide

end Inv32Source

/- INV-32. All amounts are raw units. Naturals model full-precision intermediate
   products; the quote wrappers below enforce the successful uint256 domain. -/
namespace Inv32

abbrev word : Nat := 2^256

-- Give the linear arithmetic solver a numeral for the limb radix.
private theorem word_value : word = 115792089237316195423570985008687907853269984665640564039457584007913129639936 := by decide
abbrev bps : Nat := 10000
def ceilDiv (n d : Nat) := (n + d - 1) / d

theorem ceil_le {n d k : Nat} (hd : 0 < d) : ceilDiv n d ≤ k ↔ n ≤ k*d := by
  unfold ceilDiv
  rw [Nat.div_le_iff_le_mul hd]
  omega

def limbCompare (a b r : Nat) : Bool :=
  let lo := (a % word + b % word) % word
  let carry := if lo < a % word then 1 else 0
  let hi := (a / word + b / word) % word
  let total := (hi + carry) % word
  if hi < a / word then false else if total < hi then false else
    total < r / word || (total == r / word && lo ≤ r % word)

private theorem addWord {a b : Nat} (ha : a < word) (hb : b < word) :
    (a+b)%word + word*(if (a+b)%word < a then 1 else 0) = a+b := by
  by_cases h : a+b < word
  · rw [Nat.mod_eq_of_lt h, ite_eq_right (by omega)]
    simp
  · have small : a+b-word < word := by omega
    rw [Nat.mod_eq_sub_mod (by omega), Nat.mod_eq_of_lt small, ite_eq_left (by omega)]
    simp
    omega

theorem limbCompare_correct (a b r : Nat) (ha : a < word*word)
    (hb : b < word*word) (hr : r < word*word) :
    limbCompare a b r = true ↔ a+b ≤ r := by
  have w : 0 < word := by decide
  have la := addWord (Nat.mod_lt a w) (Nat.mod_lt b w)
  have ah := (Nat.div_lt_iff_lt_mul w).mpr ha
  have bh := (Nat.div_lt_iff_lt_mul w).mpr hb
  have hh := addWord ah bh
  let carry := if (a%word+b%word)%word < a%word then 1 else 0
  have hc : carry < word := by dsimp [carry]; split <;> decide
  have total := addWord (Nat.mod_lt (a/word+b/word) w) hc
  dsimp [carry] at total
  unfold limbCompare
  by_cases low : (a%word+b%word)%word < a%word <;>
    by_cases high : (a/word+b/word)%word < a/word <;>
    simp only [low, high, ↓reduceIte] at * <;>
    (repeat' split at *) <;>
    simp only [Bool.false_eq_true, false_iff, Bool.or_eq_true, Bool.and_eq_true,
      beq_iff_eq, decide_eq_true_eq, word_value] at * <;> omega

def search (test : Nat → Bool) (lo hi : Nat) : Nat :=
  if h : lo < hi then
    let mid := lo + (hi-lo)/2 + 1
    if test mid then search test mid hi else search test lo (mid-1)
  else lo
termination_by hi-lo
decreasing_by all_goals omega

theorem search_correct (test : Nat → Bool) (bound answer lo hi : Nat)
    (spec : ∀ k, k ≤ bound → (test k = true ↔ k ≤ answer)) (hl : lo ≤ answer) (hh : answer ≤ hi) (hb : hi ≤ bound) :
    search test lo hi = answer := by
  induction lo, hi using search.induct test with
  | case1 lo hi h mid yes ih =>
    rw [search, dite_eq_left h, ite_eq_left yes]
    exact ih ((spec mid (by dsimp [mid]; omega)).mp yes) hh hb
  | case2 lo hi h mid no ih =>
    have above : answer < mid := by
      apply Nat.lt_of_not_ge
      intro le
      exact no ((spec mid (by dsimp [mid]; omega)).mpr le)
    rw [search, dite_eq_left h, ite_eq_right no]
    exact ih hl (by omega) (by dsimp [mid]; omega)
  | case3 lo hi h => rw [search, dite_eq_right h]; omega

/-- Source result of `_ratioOfSum`: `scale * part / (other + part)` by division when the sum fits in a
    word, and by binary search over exact product comparisons otherwise. -/
def ratio (scale part other : Nat) : Nat :=
  if other ≤ word-1-part then scale*part/(other+part)
  else search (fun k => limbCompare (k*other) (k*part) (scale*part)) 0 scale

theorem ratio_correct (scale part other : Nat)
    (hs : scale < word) (hp : part < word) (ho : other < word) (hd : 0 < other+part) :
    ratio scale part other = scale*part/(other+part) := by
  unfold ratio
  split
  · rfl
  · have product {a b : Nat} (aSmall : a < word) (bSmall : b < word) :
          a*b < word*word :=
        Nat.lt_of_le_of_lt (Nat.mul_le_mul_right b (Nat.le_of_lt aSmall))
          (Nat.mul_lt_mul_of_pos_left bSmall (by decide))
    apply search_correct _ scale
    · intro k hk
      rw [limbCompare_correct _ _ _ (product (Nat.lt_of_le_of_lt hk hs) ho)
        (product (Nat.lt_of_le_of_lt hk hs) hp) (product hs hp), Nat.le_div_iff_mul_le hd,
        Nat.mul_add]
    · exact Nat.zero_le _
    · apply (Nat.div_le_iff_le_mul hd).mpr
      have := Nat.mul_le_mul_left scale (Nat.le_add_left part other)
      omega
    · exact Nat.le_refl _

/-- `quoteExactInput` on main: with fee factor `f = bps - fee`, the output is the largest `q`
    with `bps*x*q ≤ a*f*(y-q)`, which is `⌊y*a*f/(bps*x + a*f)⌋`. The direct and
    binary-search branches compute the same value; zero output reverts. -/
def quoteExactInput (x y gross fee : Nat) : Option Nat :=
  let net := gross*(bps-fee)
  let out := y*net/(bps*x + net)
  if 0 < x ∧ 0 < y ∧ 0 < gross ∧ fee < bps ∧ 0 < out then some out else none

/-- `quoteExactOutput` on main: the least gross input `a` with
    `bps*x*target ≤ a*f*(y-target)`, reverting when it exceeds uint256. -/
def quoteExactOutput (x y target fee : Nat) : Option Nat :=
  let c := ceilDiv (bps*x*target) ((y-target)*(bps-fee))
  if 0 < x ∧ 0 < target ∧ target < y ∧ fee < bps ∧ c < word then some c else none

private theorem threshold (x y t g f : Nat) (hx : 0 < x) (ht : t < y) (hf : 0 < f) :
    ceilDiv (bps*x*t) ((y-t)*f) ≤ g ↔ t ≤ y*(g*f)/(bps*x + g*f) := by
  have hd : 0 < (y-t)*f := Nat.mul_pos (by omega) hf
  have hD : 0 < bps*x + g*f := by
    have : 0 < bps*x := Nat.mul_pos (by decide) hx
    omega
  rw [ceil_le hd, Nat.le_div_iff_mul_le hD]
  have split : y*(g*f) = (y-t)*(g*f) + t*(g*f) := by
    rw [← Nat.add_mul, Nat.sub_add_cancel (Nat.le_of_lt ht)]
  have left : t*(bps*x + g*f) = bps*x*t + t*(g*f) := by ring
  have right : g*((y-t)*f) = (y-t)*(g*f) := by ring
  rw [split, left, right]
  omega

/-- For unchanged reserves, a successful inverse quote is precisely the threshold among
    all forward inputs, including inputs that revert. -/
theorem minimumGrossInput (x y target fee quoted gross : Nat)
    (inverse : quoteExactOutput x y target fee = some quoted) :
    quoted ≤ gross ↔ ∃ out, quoteExactInput x y gross fee = some out ∧ target ≤ out := by
  unfold quoteExactOutput at inverse
  dsimp only at inverse
  split at inverse <;> simp only [Option.some.injEq, reduceCtorEq] at inverse
  next valid =>
    obtain ⟨xPos, tPos, ty, feeBound, _⟩ := valid
    subst quoted
    rw [threshold x y target gross (bps-fee) xPos ty (by omega)]
    unfold quoteExactInput
    dsimp only
    constructor
    · intro meets
      have gPos : 0 < gross := by
        apply Nat.pos_of_ne_zero
        intro zero
        simp [zero] at meets
        omega
      exact ⟨_, ite_eq_left ⟨xPos, by omega, gPos, feeBound, by omega⟩, meets⟩
    · rintro ⟨out, success, enough⟩
      split at success <;> simp_all

-- Concrete witnesses exercise overshoot, the wide denominator, and inverse overflow.
example : quoteExactOutput 1 4 1 0 = some 1 ∧ quoteExactInput 1 4 1 0 = some 2 := by decide
example : quoteExactOutput (word-1) 4 2 0 = some (word-1) ∧
    quoteExactInput (word-1) 4 (word-1) 0 = some 2 := by decide
example : quoteExactOutput (word-1) 3 2 0 = none := by decide

end Inv32

namespace Inv32Source
/-- Observable quote success with its one return word. -/
def returnsAmount (method : String) (x y a fee amount : Nat) : Prop :=
  quote method x y a fee = .returned amount

def ForwardRefines : Prop := ∀ x y g fee out,
  x < Inv32.word → y < Inv32.word → g < Inv32.word → fee < Inv32.word →
  (returnsAmount "quoteExactInput" x y g fee out ↔ Inv32.quoteExactInput x y g fee = some out)

def InverseSound : Prop := ∀ x y t fee q,
  x < Inv32.word → y < Inv32.word → t < Inv32.word → fee < Inv32.word →
  returnsAmount "quoteExactOutput" x y t fee q → Inv32.quoteExactOutput x y t fee = some q

theorem minimumGrossInput_of_refinement (forward : ForwardRefines) (inverse : InverseSound)
    (x y t fee q g : Nat) (hx : x < Inv32.word) (hy : y < Inv32.word)
    (ht : t < Inv32.word) (hf : fee < Inv32.word) (hg : g < Inv32.word)
    (returned : returnsAmount "quoteExactOutput" x y t fee q) :
    q ≤ g ↔ ∃ out, returnsAmount "quoteExactInput" x y g fee out ∧ t ≤ out := by
  simp only [forward x y g fee _ hx hy hg hf]
  exact Inv32.minimumGrossInput _ _ _ _ _ _ (inverse x y t fee q hx hy ht hf returned)
end Inv32Source
