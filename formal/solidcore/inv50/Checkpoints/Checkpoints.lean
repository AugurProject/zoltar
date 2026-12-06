import PurchaseQuote
import FeeCarry

namespace Inv50.Checkpoints

open Inv50.Current OneResolutionFee

def debit (r : SettlementQuoteReads) (weight : Nat) : SettlementQuoteReads :=
  let (cash, carry) := cashFee weight (r.bookCash * scale - r.feeRemainder)
    r.bookUnits r.feeRemainder
  { r with bookCash := r.bookCash - cash, feeRemainder := carry, bookUnits := r.bookUnits - weight }

def net (r : SettlementQuoteReads) := r.bookCash * scale - r.feeRemainder

private theorem scaled_fee_le (weight value units : Nat) (fit : weight ≤ units) :
    scaledFee weight value units ≤ value := by
  unfold scaledFee
  split
  · exact Nat.zero_le _
  · exact Nat.div_le_of_le_mul (Nat.mul_le_mul_right value fit)

theorem debit_net (r : SettlementQuoteReads) (weight : Nat)
    (carryFit : r.feeRemainder ≤ r.bookCash * scale)
    (weightFit : weight ≤ r.bookUnits) :
    net (debit r weight) = net r - scaledFee weight (net r) r.bookUnits :=
  net_debit _ _ _ carryFit (scaled_fee_le _ _ _ weightFit)

theorem rounded_le (n d k : Nat) (hd : 0 < d) :
    rounded n d ≤ k ↔ n ≤ k * d :=
  ceil_le_iff n d k hd

/-- A weight debit rounds the surviving scaled cash up. -/
theorem surviving_net (n u w : Nat) (hu : 0 < u) (hw : w ≤ u) :
    n - scaledFee (u - w) n u = rounded (n * w) u := by
  have product : (u - w) * n + n * w = n * u := by
    rw [Nat.mul_comm (u - w), ← Nat.mul_add, Nat.sub_add_cancel hw]
  have fee : scaledFee (u - w) n u = (u - w) * n / u := by
    by_cases h : u - w = 0 <;> simp [scaledFee, h, Nat.ne_of_gt hu]
  rw [fee]
  have lo := Nat.div_mul_le_self ((u - w) * n) u
  have hi := (Nat.div_lt_iff_lt_mul hu).mp (Nat.lt_succ_self (((u - w) * n) / u))
  rw [Nat.succ_mul] at hi
  have hfit : (u - w) * n / u ≤ n := Nat.div_le_of_le_mul (Nat.mul_le_mul_right n (Nat.sub_le u w))
  have spent := Nat.sub_add_cancel hfit
  have balance := congrArg (· * u) spent
  rw [Nat.add_mul] at balance
  apply Nat.le_antisymm
  · have upper := (rounding (n * w) u hu).2.1
    by_cases h : n - (u - w) * n / u ≤ rounded (n * w) u
    · exact h
    ·
      have gap := Nat.mul_le_mul_right u (show rounded (n * w) u + 1 ≤ n - (u - w) * n / u by omega)
      rw [Nat.add_mul, Nat.one_mul] at gap
      have lower := (rounding (n * w) u hu).1
      omega
  · exact (rounded_le _ _ _ hu).mpr (by omega)

/-- Subdivision changes final scaled cash by at most one scaled unit. -/
theorem subdivide (n u v w : Nat) (hu : 0 < u) (hv : 0 < v)
    (hwv : w ≤ v) :
    let direct := rounded (n * w) u
    let split := rounded (rounded (n * v) u * w) v
    direct ≤ split ∧ split ≤ direct + 1 := by
  let mid := rounded (n * v) u
  let direct := rounded (n * w) u
  let split := rounded (mid * w) v
  change direct ≤ split ∧ split ≤ direct + 1
  obtain ⟨midLo, midHi, _⟩ := rounding (n * v) u hu
  have directLo := (rounding (n * w) u hu).1
  have splitLo := (rounding (mid * w) v hv).1
  change n * v ≤ mid * u at midLo
  change mid * u < n * v + u at midHi
  change n * w ≤ direct * u at directLo
  change mid * w ≤ split * v at splitLo
  constructor
  · apply (rounded_le _ _ _ hu).mpr
    apply Nat.le_of_mul_le_mul_right (c := v) _ hv
    have a := Nat.mul_le_mul_right w midLo
    have b := Nat.mul_le_mul_right u splitLo
    simp only [Nat.mul_left_comm, Nat.mul_comm] at a b ⊢
    exact Nat.le_trans a b
  · apply (rounded_le _ _ _ hv).mpr
    apply Nat.le_of_mul_le_mul_right (c := u) _ hu
    have a := Nat.mul_le_mul_right w (Nat.le_of_lt midHi)
    have b := Nat.mul_le_mul_right v directLo
    have c := Nat.mul_le_mul_left u hwv
    rw [Nat.add_mul] at a
    rw [Nat.add_mul, Nat.one_mul, Nat.add_mul]
    simp only [Nat.mul_left_comm, Nat.mul_comm] at a b c ⊢
    exact Nat.le_trans a (Nat.add_le_add b c)

theorem debit_surviving_net (r : SettlementQuoteReads) (w : Nat)
    (hu : 0 < r.bookUnits) (hw : w ≤ r.bookUnits)
    (carryFit : r.feeRemainder ≤ r.bookCash * scale) :
    net (debit r (r.bookUnits - w)) = rounded (net r * w) r.bookUnits := by
  rw [debit_net _ _ carryFit (Nat.sub_le ..), surviving_net _ _ _ hu hw]

theorem subdivision_of_debits (r : SettlementQuoteReads) (v w : Nat)
    (hu : 0 < r.bookUnits) (hv : 0 < v) (hvu : v ≤ r.bookUnits) (hwv : w ≤ v)
    (carryFit : r.feeRemainder ≤ r.bookCash * scale) :
    let mid := debit r (r.bookUnits - v)
    let direct := debit r (r.bookUnits - w)
    let split := debit mid (v - w)
    direct.bookUnits = w ∧ split.bookUnits = w ∧
      net direct ≤ net split ∧ net split ≤ net direct + 1 := by
  let mid := debit r (r.bookUnits - v)
  have midUnits : mid.bookUnits = v := by
    change r.bookUnits - (r.bookUnits - v) = v
    omega
  have midFit : mid.feeRemainder ≤ mid.bookCash * scale := by
    have cashFit := (cash_and_carry (r.bookUnits - v) (net r) r.bookUnits r.feeRemainder).1
    have earnedFit := scaled_fee_le (r.bookUnits - v) (net r) r.bookUnits (Nat.sub_le ..)
    change (cashFee _ _ _ _).2 ≤ (r.bookCash - (cashFee _ _ _ _).1) * scale
    rw [Nat.sub_mul]
    unfold net at earnedFit cashFit
    omega
  have directNet := debit_surviving_net r w hu (Nat.le_trans hwv hvu) carryFit
  have midNet := debit_surviving_net r v hu hvu carryFit
  have splitNet := debit_surviving_net mid w (midUnits ▸ hv) (midUnits ▸ hwv) midFit
  rw [midUnits, midNet] at splitNet
  change r.bookUnits - (r.bookUnits - w) = w ∧ mid.bookUnits - (v - w) = w ∧ _
  rw [midUnits, directNet, splitNet]
  exact ⟨by omega, by omega, subdivide _ _ _ _ hu hv hwv⟩

/-- A common cumulative integral is additive at a checkpoint inside a funded span. -/
theorem integral_partition (start middle finish : Nat) (h₁ : start ≤ middle) (h₂ : middle ≤ finish) :
    (middle - start) + (finish - middle) = finish - start := by omega

def increment (added q supply principal : Nat) :=
  if supply = 0 then added else rounded (principal * (added * supply / q)) supply

theorem quote_nonempty (r : SettlementQuoteReads) (cash : Nat) (h : r.bookUnits ≠ 0) :
    r.rawPrincipal cash =
      rounded (increment (cash * scale * r.bookUnits / net r) r.questionUnits
        r.outcomeSupply r.feePrincipalWeight * net r) (r.bookUnits * scale) := by
  have scaleEq : scale = 10^9 := by decide
  simp [SettlementQuoteReads.rawPrincipal, h, increment, net, scaleEq]

theorem below_ceiling (n d k : Nat) (hd : 0 < d) :
    k < rounded n d ↔ k * d < n := by
  rw [← Nat.not_le, ← Nat.not_le, rounded_le _ _ _ hd]

/-- An exact required weight increment, obtained by inverting both ceilings. -/
theorem covers_from_increment (r : SettlementQuoteReads) (cash bps period minimum previous : Nat)
    (hu : 0 < r.bookUnits) (factor : 0 < bps * period) (above : minimum < previous) :
    let boundary := (previous - 1) * denominator / (bps * period)
    let added := cash * scale * r.bookUnits / net r
    previous ≤ purchaseFee cash (r.rawPrincipal cash) bps period minimum ↔
      boundary < cash ∧
        boundary * (r.bookUnits * scale) <
          increment added r.questionUnits r.outcomeSupply r.feePrincipalWeight * net r := by
  unfold purchaseFee periodCharge
  rw [covers_charge _ _ _ _ (by decide) above, ← Nat.div_lt_iff_lt_mul factor]
  change _ < min cash (r.rawPrincipal cash) ↔ _
  rw [Nat.lt_min, quote_nonempty r cash (Nat.ne_of_gt hu),
    below_ceiling _ _ _ (Nat.mul_pos hu (by decide))]

/-- In a split with one extra scaled unit of net cash, the exact loss of
    purchased weight is zero when the old quotient fits the old remainder. -/
theorem added_units_stable (buy n : Nat) (hn : 0 < n) :
    buy / (n + 1) = buy / n ↔ buy / n ≤ buy % n := by
  have h := Nat.div_add_mod buy n
  have order := Nat.div_le_div_left (show n ≤ n + 1 by omega) hn (a := buy)
  have same : buy / (n + 1) = buy / n ↔ buy / n ≤ buy / (n + 1) :=
    ⟨fun eq => Nat.le_of_eq eq.symm, fun le => Nat.le_antisymm order le⟩
  rw [same, Nat.le_div_iff_mul_le (by omega : 0 < n + 1), Nat.mul_add, Nat.mul_one,
    Nat.mul_comm (buy / n) n]
  omega

/-- Stable or increasing weight increments and net cash suffice even when
    the raw charges are in different rounding buckets. -/
theorem covers_of_ordered_value (direct split : SettlementQuoteReads)
    (cash bps period minimum : Nat) (hu : 0 < split.bookUnits)
    (units : direct.bookUnits = split.bookUnits)
    (value : increment (cash * scale * direct.bookUnits / net direct) direct.questionUnits
        direct.outcomeSupply direct.feePrincipalWeight * net direct ≤
      increment (cash * scale * split.bookUnits / net split) split.questionUnits
        split.outcomeSupply split.feePrincipalWeight * net split) :
    purchaseFee cash (direct.rawPrincipal cash) bps period minimum ≤
      purchaseFee cash (split.rawPrincipal cash) bps period minimum := by
  let previous := purchaseFee cash (direct.rawPrincipal cash) bps period minimum
  by_cases above : minimum < previous
  · have positive : 0 < bps * period := by
      by_cases zero : bps * period = 0
      · simp [previous, purchaseFee, periodCharge, zero, rounded] at above
      · omega
    have hd : 0 < direct.bookUnits := by omega
    have obligation := (covers_from_increment direct cash bps period minimum previous hd positive above).mp
      (Nat.le_refl previous)
    apply (covers_from_increment split cash bps period minimum previous hu positive above).mpr
    have boundary := obligation.2
    rw [units] at boundary value
    exact ⟨obligation.1, Nat.lt_of_lt_of_le boundary value⟩
  · exact Nat.le_trans (by omega : previous ≤ minimum) (Nat.le_max_left ..)

/-- For an existing question, invert the increment ceiling and the share floor. -/
theorem existing_increment_threshold (added q supply principal k : Nat)
    (hq : 0 < q) (hs : 0 < supply) (hp : 0 < principal) :
    k < increment added q supply principal ↔
      (k * supply / principal + 1) * q ≤ added * supply := by
  simp only [increment, ite_eq_right (Nat.ne_of_gt hs)]
  rw [below_ceiling _ _ _ hs, Nat.mul_comm principal, ← Nat.div_lt_iff_lt_mul hp]
  exact Nat.le_div_iff_mul_le hq

/-- The complete residual at the mint-unit floor, including zero principal. -/
theorem covers_from_added_units (r : SettlementQuoteReads)
    (cash bps period minimum previous : Nat)
    (hu : 0 < r.bookUnits) (hn : 0 < net r)
    (hq : r.outcomeSupply ≠ 0 → 0 < r.questionUnits)
    (factor : 0 < bps * period) (above : minimum < previous) :
    let boundary := (previous - 1) * denominator / (bps * period)
    let added := cash * scale * r.bookUnits / net r
    let k := boundary * (r.bookUnits * scale) / net r
    previous ≤ purchaseFee cash (r.rawPrincipal cash) bps period minimum ↔
      boundary < cash ∧
        (if r.outcomeSupply = 0 then k < added
         else if r.feePrincipalWeight = 0 then False
         else (k * r.outcomeSupply / r.feePrincipalWeight + 1) * r.questionUnits ≤
           added * r.outcomeSupply) := by
  dsimp only
  have coverage := covers_from_increment r cash bps period minimum previous hu factor above
  dsimp only at coverage
  rw [coverage, ← Nat.div_lt_iff_lt_mul hn]
  by_cases noSupply : r.outcomeSupply = 0
  · simp [increment, noSupply]
  · simp only [ite_eq_right noSupply]
    by_cases noPrincipal : r.feePrincipalWeight = 0
    · simp [increment, noSupply, noPrincipal, rounded]
    · rw [ite_eq_right noPrincipal, existing_increment_threshold _ _ _ _
        _ (hq noSupply) (Nat.pos_of_ne_zero noSupply) (Nat.pos_of_ne_zero noPrincipal)]

/-- A successful first mint at a nonempty book quotes cash or cash minus one.
    This uses the actual mint unit-precision guard. -/
theorem first_mint_quote (r : SettlementQuoteReads) (cash : Nat)
    (hu : 0 < r.bookUnits) (hs : r.outcomeSupply = 0)
    (precision : (cash - 1) * scale ≤
      (cash * scale * r.bookUnits / net r) * net r / r.bookUnits) :
    cash - 1 ≤ r.rawPrincipal cash ∧ r.rawPrincipal cash ≤ cash ∧
      (0 < cash → (r.rawPrincipal cash = cash ↔
        cash * (r.bookUnits * scale) % net r < r.bookUnits * scale)) := by
  let d := r.bookUnits * scale
  let buy := cash * d
  let n := net r
  have hd : 0 < d := Nat.mul_pos hu (by decide)
  have assoc : cash * scale * r.bookUnits = buy := by
    simp only [buy, d, Nat.mul_assoc, Nat.mul_comm scale]
  rw [assoc, Nat.le_div_iff_mul_le hu] at precision
  change (cash - 1) * scale * r.bookUnits ≤ _ at precision
  rw [Nat.mul_assoc, Nat.mul_comm scale] at precision
  rw [quote_nonempty r cash (Nat.ne_of_gt hu), hs, increment, ite_eq_left rfl, assoc]
  change cash - 1 ≤ rounded (buy / n * n) d ∧ rounded (buy / n * n) d ≤ cash ∧ _
  have bound := (rounded_le _ _ _ hd).mpr (Nat.div_mul_le_self buy n)
  refine ⟨?_, bound, ?_⟩
  · have lower := (rounding (buy / n * n) d hd).1
    exact Nat.le_of_mul_le_mul_right (Nat.le_trans precision lower) hd
  · intro hc
    change rounded (buy / n * n) d = cash ↔ buy % n < d
    have threshold : (cash - 1) * d + d = buy := by
      rw [← Nat.succ_mul, show (cash - 1).succ = cash by omega]
    have parts := Nat.div_add_mod buy n
    rw [Nat.mul_comm n] at parts
    have full : rounded (buy / n * n) d = cash ↔ cash - 1 < rounded (buy / n * n) d := by omega
    rw [full, below_ceiling _ _ _ hd]
    omega

/-- Pure subdivision covers the reference when the mint-unit floor is stable.
    The modular test is sufficient even when final net cash differs. -/
theorem covers_subdivision_stable (direct split : SettlementQuoteReads)
    (cash bps period minimum : Nat) (hu : 0 < split.bookUnits) (hn : 0 < net direct)
    (units : direct.bookUnits = split.bookUnits)
    (question : direct.questionUnits = split.questionUnits)
    (supply : direct.outcomeSupply = split.outcomeSupply)
    (principal : direct.feePrincipalWeight = split.feePrincipalWeight)
    (netLo : net direct ≤ net split) (netHi : net split ≤ net direct + 1)
    (stable : net split = net direct ∨
      let buy := cash * scale * split.bookUnits
      buy / net direct ≤ buy % net direct) :
    purchaseFee cash (direct.rawPrincipal cash) bps period minimum ≤
      purchaseFee cash (split.rawPrincipal cash) bps period minimum := by
  apply covers_of_ordered_value direct split cash bps period minimum hu units
  rw [units, question, supply, principal]
  have added : cash * scale * split.bookUnits / net split =
      cash * scale * split.bookUnits / net direct := by
    by_cases equal : net split = net direct
    · rw [equal]
    · have extra : net split = net direct + 1 := by omega
      rw [extra]
      exact (added_units_stable _ _ hn).mpr (stable.resolve_left equal)
  rw [added]
  exact Nat.mul_le_mul_left _ netLo

/-- The quote's empty-book branch is independent of carry. -/
theorem empty_books_same_fee (direct split : SettlementQuoteReads)
    (cash bps period minimum : Nat)
    (emptyDirect : direct.bookUnits = 0) (emptySplit : split.bookUnits = 0) :
    purchaseFee cash (direct.rawPrincipal cash) bps period minimum =
      purchaseFee cash (split.rawPrincipal cash) bps period minimum := by
  simp [SettlementQuoteReads.rawPrincipal, emptyDirect, emptySplit]

/-- At the higher index the same minted share count suffices for an existing question. -/
theorem covers_subdivision_stable_shares (direct split : SettlementQuoteReads)
    (cash bps period minimum : Nat) (hu : 0 < split.bookUnits)
    (units : direct.bookUnits = split.bookUnits)
    (supply : direct.outcomeSupply = split.outcomeSupply)
    (nonzeroSupply : split.outcomeSupply ≠ 0)
    (principal : direct.feePrincipalWeight = split.feePrincipalWeight)
    (netLo : net direct ≤ net split)
    (shares : (cash * scale * direct.bookUnits / net direct) * direct.outcomeSupply / direct.questionUnits ≤
      (cash * scale * split.bookUnits / net split) * split.outcomeSupply / split.questionUnits) :
    purchaseFee cash (direct.rawPrincipal cash) bps period minimum ≤
      purchaseFee cash (split.rawPrincipal cash) bps period minimum := by
  apply covers_of_ordered_value direct split cash bps period minimum hu units
  rw [supply, principal] at *
  simp only [increment, ite_eq_right nonzeroSupply]
  have hs : 0 < split.outcomeSupply := Nat.pos_of_ne_zero nonzeroSupply
  have increments : rounded (split.feePrincipalWeight *
      (cash * scale * direct.bookUnits / net direct * split.outcomeSupply / direct.questionUnits))
      split.outcomeSupply ≤
    rounded (split.feePrincipalWeight *
      (cash * scale * split.bookUnits / net split * split.outcomeSupply / split.questionUnits))
      split.outcomeSupply := by
    apply (rounded_le _ _ _ hs).mpr
    exact Nat.le_trans (Nat.mul_le_mul_left _ shares) (rounding _ _ hs).1
  exact Nat.mul_le_mul increments netLo

/-- The gap to the first disallowed raw value is the exact spendable rounding margin. -/
theorem covers_subdivision_margin (direct split : SettlementQuoteReads)
    (cash bps period minimum : Nat) (hu : 0 < split.bookUnits)
    (units : direct.bookUnits = split.bookUnits)
    (factor : 0 < bps * period)
    (above : minimum < purchaseFee cash (direct.rawPrincipal cash) bps period minimum) :
    let previous := purchaseFee cash (direct.rawPrincipal cash) bps period minimum
    let boundary := (previous - 1) * denominator / (bps * period)
    let cutoff := boundary * (split.bookUnits * scale)
    let directValue := increment (cash * scale * direct.bookUnits / net direct)
      direct.questionUnits direct.outcomeSupply direct.feePrincipalWeight * net direct
    let splitValue := increment (cash * scale * split.bookUnits / net split)
      split.questionUnits split.outcomeSupply split.feePrincipalWeight * net split
    previous ≤ purchaseFee cash (split.rawPrincipal cash) bps period minimum ↔
      directValue - splitValue ≤ directValue - (cutoff + 1) := by
  dsimp only
  have hd : 0 < direct.bookUnits := by omega
  have reference := (covers_from_increment direct cash bps period minimum _ hd factor above).mp
    (Nat.le_refl _)
  have oldValue := reference.2
  have coverage := covers_from_increment split cash bps period minimum _ hu factor above
  dsimp only at coverage reference oldValue
  rw [coverage]
  simp only [units] at oldValue ⊢
  exact ⟨fun h => by omega, fun h => ⟨reference.1, by omega⟩⟩

end Inv50.Checkpoints

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for name in #[``Inv50.Checkpoints.subdivision_of_debits,
    ``Inv50.Checkpoints.covers_from_increment,
    ``Inv50.Checkpoints.existing_increment_threshold,
    ``Inv50.Checkpoints.first_mint_quote,
    ``Inv50.Checkpoints.covers_subdivision_stable,
    ``Inv50.Checkpoints.covers_subdivision_stable_shares,
    ``Inv50.Checkpoints.covers_subdivision_margin,
    ``Inv50.Checkpoints.covers_from_added_units] do
    let axioms ← Lean.collectAxioms name
    unless axioms.all allowed.contains do
      throwError "{name} uses unexpected axioms: {axioms}"
    logInfo m!"Audited {name}"
