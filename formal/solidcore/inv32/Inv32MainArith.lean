import Inv32Source

/-! Arithmetic facts behind main's `TwoWayConstantProductMath` quote bodies
(`solidity/contracts/trading/TwoWayConstantProductMath.sol` at 4e35331bcc):
`_scaledProduct` (:65-74) returns the exact 768-bit product as three words, `_canBuy`
(:56-63) compares two such triples lexicographically, and the two binary searches
(:26-31, :45-52) converge on the `Inv32Source` model values. Statements are over `Nat`
with every runtime word bounded by `W`. -/

namespace Inv32MainArith

/-- `_scaledProduct(a, b, factor)` evaluated word by word: two `Math.mul512` calls on the
    halves of `a*b`, an unchecked carry add and the unchecked `top++` on wrap. -/
def scaled (W a b f : Nat) : Nat × Nat × Nat :=
  let ph := a*b/W
  let pl := a*b%W
  let carry := pl*f/W
  let bottom := pl*f%W
  let top := ph*f/W
  let high := ph*f%W
  let sum := (high+carry)%W
  ((if sum < high then (top+1)%W else top), sum, bottom)

/-- The three comparisons in `_canBuy`, in source order. -/
def lexLe (l r : Nat × Nat × Nat) : Bool :=
  if l.1 ≠ r.1 then decide (l.1 < r.1)
  else if l.2.1 ≠ r.2.1 then decide (l.2.1 < r.2.1)
  else decide (l.2.2 ≤ r.2.2)

/-- `_canBuy(x, y, a, q, factor)`: `_scaledProduct(x, q, BPS)` against
    `_scaledProduct(a, y - q, factor)`. -/
def canBuy (W x y a q f : Nat) : Bool := lexLe (scaled W x q 10000) (scaled W a (y-q) f)

theorem lex2 (t t' u u' M : Nat) (hu : u < M) (hu' : u' < M) :
    t*M+u ≤ t'*M+u' ↔ t < t' ∨ (t = t' ∧ u ≤ u') := by
  rcases Nat.lt_trichotomy t t' with lt | eq | gt
  · have step : (t+1)*M ≤ t'*M := Nat.mul_le_mul_right M lt
    rw [Nat.succ_mul] at step
    omega
  · subst eq
    omega
  · have step : (t'+1)*M ≤ t*M := Nat.mul_le_mul_right M gt
    rw [Nat.succ_mul] at step
    omega

private theorem pairBound (W s l : Nat) (hs : s < W) (hl : l < W) : s*W+l < W*W := by
  have : (s+1)*W ≤ W*W := Nat.mul_le_mul_right W hs
  rw [Nat.succ_mul] at this
  omega

theorem lexLe_iff (W t s l t' s' l' : Nat) (hs : s < W) (hl : l < W) (hs' : s' < W)
    (hl' : l' < W) :
    lexLe (t,s,l) (t',s',l') = true ↔ t*W*W+s*W+l ≤ t'*W*W+s'*W+l' := by
  have outer := lex2 t t' (s*W+l) (s'*W+l') (W*W) (pairBound W s l hs hl) (pairBound W s' l' hs' hl')
  have inner := lex2 s s' l l' W hl hl'
  rw [Nat.mul_assoc t, Nat.mul_assoc t', Nat.add_assoc, Nat.add_assoc, outer]
  unfold lexLe
  dsimp only
  by_cases ht : t = t'
  · subst ht
    by_cases hh : s = s'
    · subst hh
      simp
    · have step : s*W+l ≤ s'*W+l' ↔ s < s' := by
        rw [inner]
        omega
      simp only [ne_eq, not_true_eq_false, ite_false, hh, not_false_eq_true, ite_true,
        decide_eq_true_eq, lt_self_iff_false, true_and, false_or, step]
  · simp [ht]

private theorem lowWord (W n : Nat) (hW : 0 < W) : n%W < W := Nat.mod_lt _ hW

theorem scaled_value (W a b f : Nat) (hW : 2 < W) (ha : a < W) (hb : b < W) (hf : f < W) :
    let r := scaled W a b f
    r.1*W*W + r.2.1*W + r.2.2 = a*b*f ∧ r.1 < W ∧ r.2.1 < W ∧ r.2.2 < W := by
  have hW0 : 0 < W := by omega
  have sq : (W-1)*(W-1) < (W-1)*W := Nat.mul_lt_mul_of_pos_left (by omega) (by omega)
  have abBound : a*b < (W-1)*W :=
    Nat.lt_of_le_of_lt (Nat.mul_le_mul (by omega) (by omega)) sq
  have phBound : a*b/W < W-1 := (Nat.div_lt_iff_lt_mul hW0).mpr abBound
  have topBound : (a*b/W)*f/W < W-1 :=
    (Nat.div_lt_iff_lt_mul hW0).mpr (Nat.lt_of_le_of_lt (Nat.mul_le_mul (by omega) (by omega)) sq)
  have plB : a*b%W < W := Nat.mod_lt _ hW0
  have cB : (a*b%W)*f/W < W := (Nat.div_lt_iff_lt_mul hW0).mpr (Nat.mul_lt_mul'' plB hf)
  have bB : (a*b%W)*f%W < W := Nat.mod_lt _ hW0
  have hB : (a*b/W)*f%W < W := Nat.mod_lt _ hW0
  have hP := (Nat.div_add_mod (a*b) W).symm
  have hL := (Nat.div_add_mod ((a*b%W)*f) W).symm
  have hH := (Nat.div_add_mod ((a*b/W)*f) W).symm
  unfold scaled
  dsimp only
  generalize a*b/W = ph at *
  generalize a*b%W = pl at *
  generalize pl*f/W = carry at *
  generalize ph*f/W = top at *
  generalize pl*f%W = bottom at *
  generalize ph*f%W = high at *
  have value : a*b*f = top*W*W + (high+carry)*W + bottom := by
    calc a*b*f = (W*ph+pl)*f := by rw [← hP]
      _ = ph*f*W + pl*f := by ring
      _ = (W*top+high)*W + (W*carry+bottom) := by rw [← hH, ← hL]
      _ = top*W*W + (high+carry)*W + bottom := by ring
  by_cases wrap : W ≤ high+carry
  · have sumEq : (high+carry)%W = high+carry-W := by
      rw [Nat.mod_eq_sub_mod wrap, Nat.mod_eq_of_lt (by omega)]
    have lt : high+carry-W < high := by omega
    rw [sumEq, ite_eq_left lt, Nat.mod_eq_of_lt (by omega : top+1 < W)]
    refine ⟨?_, by omega, by omega, bB⟩
    rw [value]
    obtain ⟨s, hs⟩ : ∃ s, high+carry = W+s := ⟨high+carry-W, by omega⟩
    rw [hs, show W+s-W = s by omega]
    ring
  · have sumEq : (high+carry)%W = high+carry := Nat.mod_eq_of_lt (by omega)
    rw [sumEq, ite_eq_right (by omega)]
    exact ⟨value.symm, by omega, by omega, bB⟩

/-- `_canBuy` decides the exact comparison `BPS*x*q ≤ a*factor*(y-q)` for all words, given
    the checked subtraction `y - q` does not revert. -/
theorem canBuy_iff (W x y a q f : Nat) (hW : 10000 < W) (hx : x < W) (hy : y < W)
    (ha : a < W) (hq : q ≤ y) (hf : f < W) :
    canBuy W x y a q f = true ↔ x*q*10000 ≤ a*(y-q)*f := by
  have hq' : q < W := by omega
  have L := scaled_value W x q 10000 (by omega) hx hq' hW
  have Rt := scaled_value W a (y-q) f (by omega) ha (by omega) hf
  unfold canBuy
  generalize scaled W x q 10000 = l at *
  generalize scaled W a (y-q) f = r at *
  obtain ⟨t, s, lo⟩ := l
  obtain ⟨t', s', lo'⟩ := r
  dsimp only at L Rt
  rw [lexLe_iff W t s lo t' s' lo' L.2.2.1 L.2.2.2 Rt.2.2.1 Rt.2.2.2, L.1, Rt.1]

/-- Forward search target: for `q ≤ y`, `_canBuy` at `q` holds iff `q` is at most the
    model output `⌊y*net/(BPS*x + net)⌋`. -/
theorem forwardThreshold (x y g f q : Nat) (hx : 0 < x) :
    x*q*10000 ≤ g*(y-q)*f ↔ q ≤ y*(g*f)/(10000*x + g*f) := by
  have hD : 0 < 10000*x + g*f := by omega
  rw [Nat.le_div_iff_mul_le hD]
  by_cases hq : q ≤ y
  · have split : y*(g*f) = (y-q)*(g*f) + q*(g*f) := by
      rw [← Nat.add_mul, Nat.sub_add_cancel hq]
    have left : q*(10000*x + g*f) = x*q*10000 + q*(g*f) := by ring
    have right : g*(y-q)*f = (y-q)*(g*f) := by ring
    rw [split, left, right]
    omega
  · have zero : y-q = 0 := by omega
    rw [zero, Nat.mul_zero, Nat.zero_mul]
    have big : y*(g*f) < q*(10000*x + g*f) := by
      have h1 : y*(g*f) ≤ y*(10000*x + g*f) := Nat.mul_le_mul_left y (by omega)
      have h2 : y*(10000*x + g*f) < q*(10000*x + g*f) := Nat.mul_lt_mul_of_pos_right (by omega) hD
      omega
    have pos : 0 < x*q*10000 := Nat.mul_pos (Nat.mul_pos hx (by omega)) (by decide)
    omega

theorem forwardBelow (x y g f : Nat) (hx : 0 < x) (hy : 0 < y) :
    y*(g*f)/(10000*x + g*f) < y := by
  have hD : 0 < 10000*x + g*f := by omega
  apply (Nat.div_lt_iff_lt_mul hD).mpr
  exact Nat.mul_lt_mul_of_pos_left (by omega) hy

/-- Inverse search target: `_canBuy` at gross input `a` holds iff
    `ceilDiv (BPS*x*t) ((y-t)*factor) ≤ a`. -/
theorem inverseThreshold (x y t f a : Nat) (ht : t < y) (hf : 0 < f) :
    x*t*10000 ≤ a*(y-t)*f ↔ Inv32.ceilDiv (Inv32.bps*x*t) ((y-t)*f) ≤ a := by
  have hd : 0 < (y-t)*f := Nat.mul_pos (by omega) hf
  rw [Inv32.ceil_le hd]
  have l : Inv32.bps*x*t = x*t*10000 := by unfold Inv32.bps; ring
  have r : a*((y-t)*f) = a*(y-t)*f := by ring
  rw [l, r]

theorem inversePositive (x y t f : Nat) (hx : 0 < x) (ht : 0 < t) (hty : t < y) (hf : 0 < f) :
    1 ≤ Inv32.ceilDiv (Inv32.bps*x*t) ((y-t)*f) := by
  have hd : 0 < (y-t)*f := Nat.mul_pos (by omega) hf
  by_contra small
  have zero : Inv32.ceilDiv (Inv32.bps*x*t) ((y-t)*f) ≤ 0 := by omega
  rw [Inv32.ceil_le hd, Nat.zero_mul] at zero
  have : 0 < Inv32.bps*x*t := Nat.mul_pos (Nat.mul_pos (by decide) hx) ht
  omega

/-- `Math.mulDiv(n₁, n₂, d, Rounding.Ceil)` adds one exactly when the remainder is nonzero. -/
theorem ceilParts (n d : Nat) (hd : 0 < d) :
    n/d + (if 0 < n%d then 1 else 0) = Inv32.ceilDiv n d := by
  unfold Inv32.ceilDiv
  have split := Nat.div_add_mod n d
  have rem := Nat.mod_lt n hd
  generalize n/d = q at *
  generalize n%d = r at *
  subst split
  have expand : (q+1)*d = d*q + d := by ring
  by_cases pos : 0 < r
  · rw [ite_eq_left pos]
    symm
    apply Nat.div_eq_of_lt_le
    · rw [expand]; omega
    · have : (q+1+1)*d = d*q + d + d := by ring
      rw [this]; omega
  · rw [ite_eq_right pos, Nat.add_zero]
    symm
    apply Nat.div_eq_of_lt_le
    · rw [Nat.mul_comm q d]; omega
    · rw [expand]; omega

/-- The direct branch of `quoteExactInput` computes the model output. -/
theorem forwardDirect (x y g fee : Nat) :
    y*(g*(Inv32.bps-fee))/(x*10000 + g*(Inv32.bps-fee)) =
      y*(g*(Inv32.bps-fee))/(10000*x + g*(Inv32.bps-fee)) := by
  rw [Nat.mul_comm x]

/-- The model output in the shape both forward branches produce. -/
theorem forwardModel (x y g fee : Nat) (hx : 0 < x) (hy : 0 < y) (hg : 0 < g)
    (hfee : fee < Inv32.bps) :
    Inv32.quoteExactInput x y g fee =
      let out := y*(g*(10000-fee))/(10000*x + g*(10000-fee))
      if 0 < out then some out else none := by
  unfold Inv32.quoteExactInput
  have b : Inv32.bps = 10000 := rfl
  simp only [b] at hfee ⊢
  by_cases pos : 0 < y*(g*(10000-fee))/(10000*x + g*(10000-fee)) <;> simp [hx, hy, hg, hfee, pos]

/-- The inverse model in the shape both inverse branches produce; the overflow guard
    `_canBuy(x, y, type(uint256).max, t, factor)` is the model's `c < word` side. -/
theorem inverseModel (x y t fee : Nat) (hx : 0 < x) (ht : 0 < t) (hty : t < y)
    (hfee : fee < Inv32.bps) :
    Inv32.quoteExactOutput x y t fee =
      let c := Inv32.ceilDiv (Inv32.bps*x*t) ((y-t)*(Inv32.bps-fee))
      if c ≤ Inv32.word - 1 then some c else none := by
  unfold Inv32.quoteExactOutput
  by_cases fits : Inv32.ceilDiv (Inv32.bps*x*t) ((y-t)*(Inv32.bps-fee)) < Inv32.word
  · have : Inv32.ceilDiv (Inv32.bps*x*t) ((y-t)*(Inv32.bps-fee)) ≤ Inv32.word - 1 := by omega
    simp [hx, ht, hty, hfee, fits, this]
  · have : ¬ Inv32.ceilDiv (Inv32.bps*x*t) ((y-t)*(Inv32.bps-fee)) ≤ Inv32.word - 1 := by
      have : 0 < Inv32.word := by unfold Inv32.word; exact Nat.two_pow_pos _
      omega
    simp [fits, this]

end Inv32MainArith
