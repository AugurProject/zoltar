import Pure
open Inv45

namespace Inv45.Current
set_option maxRecDepth 4096

abbrev radix : Nat := 2^120
abbrev flag : Nat := 2^255
abbrev word : Int := 2^256
def signedRange (x : Int) := -↑flag ≤ x ∧ x < ↑flag

inductive Answer where
  | malformed
  | invalid
  | tick (index : Nat)
  deriving DecidableEq, Repr

-- A uint120 cast is reduction modulo radix. Right shifts are divisions by powers of two.
def classify (n a : Nat) : Answer :=
  if a &&& (((2^15-1 : Nat) <<< 240)) != 0 then .malformed
  else
    let first := (a >>> 120) % radix
    let second := a % radix
    if a >>> 255 = 0 then
      if first != 0 || second != 0 then .malformed else .invalid
    else if n = 0 || first + second != n then .malformed
    else .tick second

def encode (n k : Nat) := flag + (n-k)*radix + k

theorem reservedSlice (a : Nat) :
    a &&& ((2^15-1 : Nat) <<< 240) = ((a / 2^240) % 2^15) <<< 240 := by
  apply Nat.eq_of_testBit_eq
  intro i
  simp only [Nat.testBit_and, Nat.testBit_shiftLeft, Nat.testBit_mod_two_pow,
    Nat.testBit_two_pow_sub_one, ← Nat.shiftRight_eq_div_pow, Nat.testBit_shiftRight]
  by_cases h : 240 ≤ i
  · simp [h, show 240+(i-240)=i by omega, Bool.and_comm]
  · simp [h]


theorem decoder (n a : Nat) (fit : a < 2^256) (N : n < radix) :
    (classify n a = .invalid ↔ a = 0) ∧
    (∀ k, classify n a = .tick k ↔ 0 < n ∧ k ≤ n ∧ n < radix ∧ a = encode n k)
    := by
  unfold classify encode
  rw [reservedSlice, Nat.shiftLeft_eq, Nat.shiftRight_eq_div_pow, Nat.shiftRight_eq_div_pow]
  simp only [radix, flag] at *
  generalize eh : a / 2^255 = high
  generalize er : a / 2^240 % 2^15 = reserved
  generalize ef : a / 2^120 % 2^120 = first
  generalize es : a % 2^120 = second
  have layout : a = high * 2^255 + reserved * 2^240 + first * 2^120 + second := by
    subst high reserved first second
    have e₁ := Nat.div_div_eq_div_mul a (2^120) (2^120)
    have e₂ := Nat.div_div_eq_div_mul a (2^240) (2^15)
    change a / 2^120 / 2^120 = a / 2^240 at e₁
    change a / 2^240 / 2^15 = a / 2^255 at e₂
    omega
  have highFit : high < 2 := by omega
  have firstFit : first < 2^120 := by omega
  have secondFit : second < 2^120 := by omega
  have resFit : reserved < 2^15 := by omega
  have canonical (k : Nat) (nk : k ≤ n)
      (eq : a = 2^255 + (n-k)*2^120 + k) :
      reserved = 0 ∧ high ≠ 0 ∧ first + second = n ∧ second = k := by
    have payload : first * 2^120 + second < 2^240 := by omega
    -- Lean 4.36: omega overflows the stack on these 2^240-scale bounds in this context; prove them directly.
    have low : reserved * 2^240 + (first * 2^120 + second) < 2^255 :=
      calc reserved * 2^240 + (first * 2^120 + second) < reserved * 2^240 + 2^240 := Nat.add_lt_add_left payload _
        _ = (reserved + 1) * 2^240 := (Nat.succ_mul _ _).symm
        _ ≤ 2^15 * 2^240 := Nat.mul_le_mul_right _ resFit
        _ = 2^255 := by rw [← Nat.pow_add]
    have enc : (n-k)*2^120 + k < 2^240 :=
      calc (n-k)*2^120 + k < (n-k)*2^120 + 2^120 := Nat.add_lt_add_left (Nat.lt_of_le_of_lt nk N) _
        _ = (n - k + 1) * 2^120 := (Nat.succ_mul _ _).symm
        _ ≤ 2^120 * 2^120 := Nat.mul_le_mul_right _ (Nat.lt_of_le_of_lt (Nat.sub_le n k) N)
        _ = 2^240 := by rw [← Nat.pow_add]
    have head : high = 1 := by omega
    have res : reserved = 0 := by omega
    have parts : first * 2^120 + second = (n-k)*2^120 + k := by omega
    have kfit : k < 2^120 := nk.trans_lt N
    have sec := congrArg (· % 2^120) parts
    simp only [Nat.mul_comm first, Nat.mul_comm (n-k), Nat.mul_add_mod,
      Nat.mod_eq_of_lt secondFit, Nat.mod_eq_of_lt kfit] at sec
    omega
  by_cases res : reserved = 0
  · simp only [res, Nat.zero_mul, bne_self_eq_false, Bool.false_eq_true, ite_false]
    by_cases zero : high = 0
    · simp only [zero, ite_true, bne_iff_ne, Bool.or_eq_true]
      constructor
      · split <;> simp_all
        omega
      · intro k
        split <;> simp only [reduceCtorEq, false_iff] <;> intro ⟨_, nk, _, eq⟩ <;>
          exact (canonical k nk eq).2.1 zero
    · simp only [ite_eq_right zero, bne_iff_ne, Bool.or_eq_true, decide_eq_true_eq]
      split
      · rename_i bad
        simp only [reduceCtorEq, false_iff]
        exact ⟨by omega, fun k ⟨npos, nk, _, eq⟩ =>
          bad.elim (fun h => npos.ne' h) (fun h => h (canonical k nk eq).2.2.1)⟩
      · rename_i good
        simp only [reduceCtorEq, false_iff, Answer.tick.injEq]
        exact ⟨by omega, fun k => ⟨fun e => by omega,
          fun ⟨_, nk, _, eq⟩ => (canonical k nk eq).2.2.2⟩⟩
  · simp only [bne_iff_ne, ne_eq, Nat.mul_eq_zero, res, false_or,
      not_false_eq_true, ite_true, reduceCtorEq, false_iff]
    exact ⟨by omega, fun k ⟨_, nk, _, eq⟩ => res (canonical k nk eq).1⟩

def remainderProduct (d n k : Nat) := (d % n) * k
def splitOffset (d n k : Nat) := (d / n) * k + remainderProduct d n k / n

theorem splitExact (d n k : Nat) (pos : 0 < n) :
    splitOffset d n k = Scale.quotient d n k ∧
      remainderProduct d n k % n = k*d%n := by
  have split : k*d = n*(d/n*k) + remainderProduct d n k := by
    conv_lhs => rw [← Nat.div_add_mod d n]
    unfold remainderProduct
    ring
  unfold Scale.quotient splitOffset
  rw [split, Nat.mul_add_div pos, Nat.mul_add_mod]
  simp

def wrap (x : Int) := x % word
def signedWord (x : Int) := if x < ↑flag then x else x-word

theorem signedRoundTrip (x : Int) (h : signedRange x) : signedWord (wrap x) = x := by
  rcases h with ⟨hl, hh⟩
  simp only [flag] at hl hh
  by_cases neg : x < 0
  · have eq : wrap x = x + word := by
      unfold wrap
      rw [← Int.add_emod_right x word, Int.emod_eq_of_lt] <;> simp only [word] <;> omega
    rw [eq, signedWord, ite_eq_right (by simp only [word, flag]; omega)]
    simp [word]
  · unfold wrap signedWord
    rw [Int.emod_eq_of_lt (by omega) (by simp only [word]; omega), ite_eq_left hh]

theorem scalarArithmetic (lo hi : Int) (n k : Nat)
    (L : signedRange lo) (H : signedRange hi) (rise : lo < hi)
    (N : n < radix) (pos : 0 < n) (valid : k ≤ n) :
    let d := (wrap (wrap hi - wrap lo)).toNat
    let p := remainderProduct d n k
    let offset := splitOffset d n k
    d = (hi-lo).toNat ∧ p < 2^240 ∧ offset ≤ d ∧ d < 2^256 ∧
      (d/n)*k < 2^256 ∧ p/n < 2^256 ∧
      signedWord (wrap (wrap lo + offset)) = Scale.display lo (hi-lo).toNat n k ∧
      (if d<n ∧ p%n≠0 then some k else none) = Scale.tag (hi-lo).toNat n k := by
  rcases L with ⟨ll, lh⟩
  rcases H with ⟨hl, hh⟩
  have dist : 0 ≤ hi-lo := by omega
  simp only [flag] at ll lh hl hh
  have fit : hi-lo < word := by simp only [word]; omega
  have dEq : wrap (wrap hi - wrap lo) = hi-lo := by
    unfold wrap
    rw [← Int.sub_emod, Int.emod_eq_of_lt dist fit]
  have addEq (u : Nat) : wrap (wrap lo + u) = wrap (lo + u) := by
    unfold wrap
    rw [Int.emod_add_emod]
  dsimp only
  rw [dEq]
  let d := (hi-lo).toNat
  have dFit : d < 2^256 := by simp only [d, word] at *; omega
  have prod : remainderProduct d n k < 2^240 := by
    unfold remainderProduct
    have r := Nat.mod_lt d pos
    calc
      (d % n) * k ≤ (d % n) * radix := Nat.mul_le_mul_left _ (valid.trans N.le)
      _ < radix * radix := Nat.mul_lt_mul_of_pos_right (r.trans N) (by decide)
      _ = 2^240 := by decide
  have bound : Scale.quotient d n k ≤ d := by
    unfold Scale.quotient
    exact (Nat.div_le_div_right (Nat.mul_le_mul_right d valid)).trans (by
      rw [Nat.mul_comm, Nat.mul_div_cancel _ pos])
  obtain ⟨split, rem⟩ := splitExact d n k pos
  have term : (d/n)*k + remainderProduct d n k / n ≤ d := by simpa only [← split, splitOffset] using bound
  refine ⟨rfl, prod, split.symm ▸ bound, dFit, lt_of_le_of_lt ((Nat.le_add_right _ _).trans term) dFit,
    lt_of_le_of_lt ((Nat.le_add_left _ _).trans term) dFit, ?_, ?_⟩
  · rw [addEq, split, signedRoundTrip]
    · rfl
    · unfold signedRange
      simp only [flag]
      have D : (d : Int) = hi-lo := Int.toNat_of_nonneg dist
      have B : (Scale.quotient d n k : Int) ≤ d := Int.ofNat_le.mpr bound
      omega
  · rw [rem]
    rfl

-- Count the iterations of DecimalStrings' first loop. In the second loop,
-- the initialized suffix grows to the left as each remainder digit is written.
def countDigits (n : Nat) : Nat :=
  if h : n = 0 then 0 else countDigits (n / 10) + 1
termination_by n
decreasing_by exact Nat.div_lt_self (Nat.pos_of_ne_zero h) (by decide)

def writeDigits (n : Nat) (suffix : List Nat) : List Nat :=
  if h : n = 0 then suffix else writeDigits (n / 10) ((48 + n % 10) :: suffix)
termination_by n
decreasing_by exact Nat.div_lt_self (Nat.pos_of_ne_zero h) (by decide)

theorem decimalLoops (n : Nat) (suffix : List Nat) :
    countDigits n = (Decimal.reversed n).length ∧
      writeDigits n suffix = (Decimal.reversed n).reverse ++ suffix := by
  induction n using Nat.strong_induction_on generalizing suffix with
  | ind n ih =>
    by_cases zero : n = 0
    · rw [countDigits, writeDigits, Decimal.reversed]
      simp [zero]
    · rw [countDigits, writeDigits, Decimal.reversed]
      simp only [dite_eq_right zero, List.length_cons, List.reverse_cons]
      have smaller := Nat.div_lt_self (Nat.pos_of_ne_zero zero) (by decide : 1 < 10)
      rw [(ih _ smaller suffix).1, (ih _ smaller ((48 + n % 10) :: suffix)).2]
      simp

theorem decimalCounterFits (n : Nat) (fit : n < 2^256) : countDigits n ≤ 78 := by
  rw [(decimalLoops n []).1]
  exact Decimal.lengthBound n (fit.trans (by decide : 2^256 < 10^78))

def unsignedDecimal (n : Nat) : List Nat := if n = 0 then [48] else writeDigits n []

theorem unsignedDecimalMatches (n : Nat) : unsignedDecimal n = Decimal.decimal n := by
  simp [unsignedDecimal, Decimal.decimal, (decimalLoops n []).2]

open Decimal in
def padded (width fraction : Nat) :=
  List.replicate (width - (decimal fraction).length) 48 ++ decimal fraction

-- The arithmetic loop decreases the nonzero fraction at each iteration.
def trim (width fraction : Nat) : Nat × Nat :=
  if fraction ≠ 0 ∧ fraction % 10 = 0 then trim (width-1) (fraction/10)
  else (width, fraction)
termination_by fraction
decreasing_by exact Nat.div_lt_self (Nat.pos_of_ne_zero (by tauto)) (by decide)

open Decimal in
theorem trimMatches (width fraction : Nat) (nz : 0 < fraction) (fit : fraction < 10^width) :
    let (w, f) := trim width fraction
    0 < w ∧ 0 < f ∧ f < 10^w ∧ f % 10 ≠ 0 ∧
      padded w f = Text.strip (padded width fraction) := by
  induction fraction using Nat.strong_induction_on generalizing width with
  | ind fraction ih =>
    cases width with
    | zero => simp at fit; omega
    | succ w =>
      by_cases last : fraction % 10 = 0
      · rw [trim, ite_eq_left ⟨nz.ne', last⟩]
        simp only [Nat.add_sub_cancel]

        have positive : 0 < fraction / 10 := by omega
        have nextFit : fraction / 10 < 10^w := by
          exact (Nat.div_lt_iff_lt_mul (by decide)).mpr (by simpa only [Nat.pow_succ] using fit)
        have tail := ih _ (Nat.div_lt_self nz (by decide)) w positive nextFit
        have digits : reversed fraction = 48 :: reversed (fraction/10) := by
          rw [reversed]
          simp [nz.ne', last]
        have stripStep : Text.strip (padded (w+1) fraction) =
            Text.strip (padded w (fraction/10)) := by
          simp [Text.strip, padded, decimal, nz.ne', positive.ne', digits]
        rw [stripStep]
        exact tail
      · rw [trim, ite_eq_right (fun h => last h.2)]
        simp only
        have digits : reversed fraction = (48 + fraction % 10) :: reversed (fraction/10) := by
          rw [reversed]
          simp [nz.ne']
        have unchanged : Text.strip (padded (w+1) fraction) = padded (w+1) fraction := by
          have nonzero : ¬ (48 + fraction % 10 == 48) = true := by simp [last]
          simp [Text.strip, padded, decimal, nz.ne', digits, nonzero]
        exact ⟨by omega, nz, fit, last, unchanged.symm⟩

def absolute (v : Int) : Nat :=
  if v ≥ 0 then v.toNat else (- (v + 1)).toNat + 1

theorem absoluteExact (v : Int) (V : signedRange v) :
    absolute v = v.natAbs ∧ absolute v ≤ flag ∧
      (v < 0 → signedRange (v+1) ∧ signedRange (-(v+1))) := by
  rcases V with ⟨low, high⟩
  have asInt : (absolute v : Int) = v.natAbs := by
    by_cases nonneg : 0 ≤ v
    · simp [absolute, nonneg, Int.natAbs_of_nonneg]
    · have neg : v < 0 := by omega
      have value := Int.eq_neg_natAbs_of_nonpos neg.le
      simp only [absolute, ge_iff_le, ite_eq_right nonneg, Int.natCast_add, Int.cast_ofNat_Int]
      rw [Int.toNat_of_nonneg (by omega)]
      omega
  simp only [flag] at low high ⊢
  constructor
  · omega
  constructor
  · omega
  · simp only [signedRange, flag]
    omega

def signedDecimal (value : Int) : List Nat :=
  let magnitude := absolute value
  let whole := unsignedDecimal (magnitude / Text.base)
  let fraction := magnitude % Text.base
  let unsigned := if fraction = 0 then whole else
    let (width, trimmed) := trim 18 fraction
    whole ++ 46 :: padded width trimmed
  if value < 0 then 45 :: unsigned else unsigned

theorem renderer (value : Int) (V : signedRange value) :
    signedDecimal value = Text.signed value := by
  have fraction (r : Nat) (nz : r ≠ 0) (fit : r < Text.base) :
      padded (trim 18 r).1 (trim 18 r).2 = Text.strip (Text.pad (Decimal.decimal r)) := by
    have result := trimMatches 18 r (Nat.pos_of_ne_zero nz) fit
    cases eq : trim 18 r with
    | mk width value => rw [eq] at result; exact result.2.2.2.2
  have unsigned (m : Nat) :
      (if m % Text.base = 0 then Decimal.decimal (m / Text.base) else
        let (w, f) := trim 18 (m % Text.base)
        Decimal.decimal (m / Text.base) ++ 46 :: padded w f) = Text.numeric m := by
    by_cases zero : m % Text.base = 0
    · simp [Text.numeric, zero]
    · have result := fraction (m % Text.base) zero (Nat.mod_lt _ (by decide))
      cases eq : trim 18 (m % Text.base) with
      | mk width frac =>
        rw [eq] at result
        simp [Text.numeric, zero, result]
  unfold signedDecimal Text.signed
  rw [(absoluteExact value V).1]
  dsimp only
  simp only [unsignedDecimalMatches, unsigned]

def tickSuffix (n : Nat) : Option Nat → List Nat
  | none => []
  | some k => [32,40,116,105,99,107,32] ++ unsignedDecimal k ++
      [32,111,102,32] ++ unsignedDecimal n ++ [41]

theorem tickSuffixMatches (n : Nat) (tag : Option Nat) : tickSuffix n tag = Text.suffix n tag := by
  cases tag <;> simp [tickSuffix, Text.suffix, unsignedDecimalMatches]

def scalarLabel (lo hi : Int) (n k : Nat) (unit : List Nat) : List Nat :=
  let d := (wrap (wrap hi - wrap lo)).toNat
  let value := signedWord (wrap (wrap lo + splitOffset d n k))
  let p := remainderProduct d n k
  signedDecimal value ++ (Text.unitBytes unit ++
    tickSuffix n (if d<n ∧ p%n≠0 then some k else none))

-- These are the scalar branches of the two public selectors (labelCount = 0).
def malformedStatus : Answer → Bool
  | .malformed => true
  | _ => false

def nameFor (lo hi : Int) (n : Nat) (unit : List Nat) : Answer → List Nat
  | .malformed => [77,97,108,102,111,114,109,101,100]
  | .invalid => [73,110,118,97,108,105,100]
  | .tick k => scalarLabel lo hi n k unit

def isMalformed (ticks answer : Nat) : Bool := malformedStatus (classify ticks answer)

def answerName (lo hi : Int) (n : Nat) (unit : List Nat) (answer : Nat) : List Nat :=
  nameFor lo hi n unit (classify n answer)

theorem encodedFits (n k : Nat) (N : n < radix) (valid : k ≤ n) :
    encode n k < 2^256 := by
  simp only [encode, flag, radix] at *
  omega

theorem labelMatches (lo hi : Int) (n k : Nat) (unit : List Nat)
    (L : signedRange lo) (H : signedRange hi) (rise : lo < hi)
    (N : n < radix) (pos : 0 < n) (valid : k ≤ n) :
    scalarLabel lo hi n k unit =
      Text.label (Scale.display lo (hi-lo).toNat n k) unit n (Scale.tag (hi-lo).toNat n k) := by
  have lower := Scale.monotone lo (hi-lo).toNat n (Nat.zero_le k)
  have upper := Scale.monotone lo (hi-lo).toNat n valid
  rw [Scale.leftEndpoint] at lower
  rw [Scale.rightEndpoint lo hi n rise pos] at upper
  have inRange : signedRange (Scale.display lo (hi-lo).toNat n k) :=
    ⟨L.1.trans lower, upper.trans_lt H.2⟩
  obtain ⟨_, _, _, _, _, _, value, tag⟩ := scalarArithmetic lo hi n k L H rise N pos valid
  unfold scalarLabel Text.label
  dsimp only
  rw [value, tag, renderer _ inRange, tickSuffixMatches]

theorem publicCall (lo hi : Int) (n k : Nat) (unit : List Nat)
    (L : signedRange lo) (H : signedRange hi) (rise : lo < hi)
    (N : n < radix) (pos : 0 < n) (valid : k ≤ n) :
    isMalformed n (encode n k) = false ∧
    answerName lo hi n unit (encode n k) =
      Text.label (Scale.display lo (hi-lo).toNat n k) unit n (Scale.tag (hi-lo).toNat n k) := by
  have d := ((decoder n _ (encodedFits n k N valid) N).2 k).2 ⟨pos, valid, N, rfl⟩
  exact ⟨congrArg malformedStatus d, (congrArg (nameFor lo hi n unit) d).trans
    (labelMatches lo hi n k unit L H rise N pos valid)⟩

theorem publicLabels (lo hi : Int) (n : Nat) (unit : List Nat)
    (L : signedRange lo) (H : signedRange hi) (rise : lo < hi)
    (N : n < radix) (pos : 0 < n) :
    (∀ k ≤ n, isMalformed n (encode n k) = false ∧
      answerName lo hi n unit (encode n k) =
        Text.label (Scale.display lo (hi-lo).toNat n k) unit n (Scale.tag (hi-lo).toNat n k)) ∧
    (∀ x y, x ≤ n → y ≤ n →
      answerName lo hi n unit (encode n x) = answerName lo hi n unit (encode n y) → x = y) ∧
    Monotone (Scale.display lo (hi-lo).toNat n) ∧
    Scale.display lo (hi-lo).toNat n 0 = lo ∧
    Scale.display lo (hi-lo).toNat n n = hi ∧
    answerName lo hi n unit (encode n 0) = Text.label lo unit n none ∧
    answerName lo hi n unit (encode n n) = Text.label hi unit n none := by
  let calls := fun k valid => publicCall lo hi n k unit L H rise N pos valid
  refine ⟨calls, ?_, Scale.monotone _ _ _, Scale.leftEndpoint _ _ _,
    Scale.rightEndpoint _ _ _ rise pos, ?_, ?_⟩
  · intro x y X Y equal
    rw [(calls x X).2, (calls y Y).2] at equal
    exact Text.labelDistinct lo hi n unit x y rise pos equal
  · rw [(calls 0 (Nat.zero_le n)).2, Scale.leftEndpoint]
    have tag : Scale.tag (hi-lo).toNat n 0 = none := by simp [Scale.tag]
    rw [tag]
  · rw [(calls n (Nat.le_refl n)).2, Scale.rightEndpoint lo hi n rise pos]
    have tag : Scale.tag (hi-lo).toNat n n = none := by simp [Scale.tag]
    rw [tag]

theorem malformedExactly (n answer : Nat) (N : n < radix) (fit : answer < 2^256) :
    isMalformed n answer = true ↔ answer ≠ 0 ∧
      ¬ (0 < n ∧ ∃ k ≤ n, answer = encode n k) := by
  obtain ⟨zero, tick⟩ := decoder n answer fit N
  unfold isMalformed
  cases h : classify n answer with
  | malformed =>
    constructor
    · intro _
      refine ⟨fun z => Answer.noConfusion (h.symm.trans (zero.mpr z)), ?_⟩
      rintro ⟨pos, k, valid, eq⟩
      exact Answer.noConfusion (h.symm.trans ((tick k).mpr ⟨pos, valid, N, eq⟩))
    · intro _
      rfl
  | invalid =>
    simp [malformedStatus, zero.mp h]
  | tick k =>
    obtain ⟨pos, valid, _, eq⟩ := (tick k).mp h
    simp [malformedStatus, pos, show ∃ i ≤ n, answer = encode n i from ⟨k, valid, eq⟩]

theorem decoderSumFits (a : Nat) :
    (a >>> 120) % radix + a % radix < 2^256 := by
  have first := Nat.mod_lt (a >>> 120) (by decide : 0 < 2^120)
  have second := Nat.mod_lt a (by decide : 0 < 2^120)
  simp only [radix]
  omega

end Inv45.Current

/-- Lean 4.36 records each `native_decide` or `bv_decide` evaluation as its own axiom asserting `e = true`. -/
private def nativeDecideAxiom (env : Lean.Environment) (name : Lean.Name) : Bool :=
  name.components.contains `_native &&
    (name.components.contains `native_decide || name.components.contains `bv_decide) &&
    match env.find? name with
    | some (.axiomInfo info) => info.type.isAppOfArity ``Eq 3 &&
        info.type.getArg! 0 == .const ``Bool [] && info.type.getArg! 2 == .const ``Bool.true []
    | _ => false

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for theoremName in #[``Inv45.Current.publicLabels, ``Inv45.Current.malformedExactly,
      ``Inv45.Current.decoderSumFits, ``Inv45.Current.scalarArithmetic, ``Inv45.Current.trimMatches,
      ``Inv45.Current.decimalCounterFits] do
    for dependency in ← collectAxioms theoremName do
      unless allowed.contains dependency || nativeDecideAxiom (← getEnv) dependency do
        throwError "Unexpected axiom {dependency} in {theoremName}"
#print axioms Inv45.Current.publicLabels
#print axioms Inv45.Current.malformedExactly
#print axioms Inv45.Current.decoderSumFits
#print axioms Inv45.Current.scalarArithmetic
#print axioms Inv45.Current.trimMatches
