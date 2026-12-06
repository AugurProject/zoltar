import Checkpoints

namespace Inv50.ExactIndex

open Inv50.Checkpoints Inv50.Current OneResolutionFee

/-- Equality of the unreduced numerator, including on an exhausted book. -/
def AtIndex (r : SettlementQuoteReads) (index : Nat) : Prop :=
  r.feeRemainder ≤ r.bookCash * scale ∧ net r = index * r.bookUnits

private theorem scaledFee_atIndex (weight units index : Nat) (fit : weight ≤ units) :
    scaledFee weight (index * units) units = weight * index := by
  by_cases empty : units = 0
  · have zero : weight = 0 := by omega
    simp [scaledFee, empty, zero]
  by_cases zero : weight = 0
  · simp [scaledFee, zero]
  simp [scaledFee, zero, empty, ← Nat.mul_assoc, Nat.mul_div_cancel _ (Nat.pos_of_ne_zero empty)]

theorem debit_atIndex (r : SettlementQuoteReads) (index weight : Nat)
    (exactIndex : AtIndex r index) (fit : weight ≤ r.bookUnits) :
    AtIndex (debit r weight) index := by
  obtain ⟨carryFit, exactNet⟩ := exactIndex
  have earned : scaledFee weight (net r) r.bookUnits = weight * index := by
    rw [exactNet, scaledFee_atIndex _ _ _ fit]
  have earnedFit : weight * index ≤ net r := by
    rw [exactNet, Nat.mul_comm index]
    exact Nat.mul_le_mul_right index fit
  have conversion := (cash_and_carry weight (net r) r.bookUnits r.feeRemainder).1
  rw [earned] at conversion
  have carryFits : (debit r weight).feeRemainder ≤ (debit r weight).bookCash * scale := by
    change (cashFee weight (net r) r.bookUnits r.feeRemainder).2 ≤
      (r.bookCash - (cashFee weight (net r) r.bookUnits r.feeRemainder).1) * scale
    rw [Nat.sub_mul]
    unfold net at earnedFit
    omega
  refine ⟨carryFits, ?_⟩
  rw [debit_net _ _ carryFit fit, earned, exactNet]
  change index * r.bookUnits - weight * index = index * (r.bookUnits - weight)
  rw [Nat.mul_sub, Nat.mul_comm index weight]

/-- A skipped charge can be inserted as a zero debit once carry is normalized. -/
theorem zero_debit (r : SettlementQuoteReads) (normalized : r.feeRemainder < scale) :
    debit r 0 = r := by
  cases r
  simp [debit, no_cash_without_weight _ _ _ normalized]

def applyDebits (r : SettlementQuoteReads) (weights : List Nat) : SettlementQuoteReads :=
  weights.foldl debit r

theorem partition_atIndex (r : SettlementQuoteReads) (index : Nat) (weights : List Nat)
    (exactIndex : AtIndex r index) (fit : weights.sum ≤ r.bookUnits) :
    let final := applyDebits r weights
    final.bookUnits = r.bookUnits - weights.sum ∧
    AtIndex final index ∧ net final = index * (r.bookUnits - weights.sum) ∧
    final.questionUnits = r.questionUnits ∧ final.outcomeSupply = r.outcomeSupply ∧
    final.feePrincipalWeight = r.feePrincipalWeight := by
  induction weights generalizing r with
  | nil => simpa [applyDebits] using And.intro exactIndex exactIndex.2
  | cons weight rest ih =>
    simp only [List.sum_cons] at fit
    have h := ih (debit r weight) (debit_atIndex r index weight exactIndex (by omega))
      (show rest.sum ≤ r.bookUnits - weight by omega)
    simp only [applyDebits, List.foldl_cons, List.sum_cons]
    have units : (debit r weight).bookUnits - rest.sum =
        r.bookUnits - (weight + rest.sum) := by
      change r.bookUnits - weight - rest.sum = _
      omega
    rw [units] at h
    exact h

theorem surviving_index (r : SettlementQuoteReads) (index : Nat) (weights : List Nat)
    (exactIndex : AtIndex r index) (survives : weights.sum < r.bookUnits) :
    net (applyDebits r weights) / (applyDebits r weights).bookUnits = index := by
  obtain ⟨units, _, exactNet, _⟩ := partition_atIndex r index weights exactIndex (Nat.le_of_lt survives)
  rw [units, exactNet, Nat.mul_div_cancel _ (by omega)]

/-- A monotone partition of cumulative charged weight, with pauses represented
    by an unchanged observation. -/
inductive DebitPartition : Nat → Nat → List Nat → Prop
  | done (atWeight : Nat) : DebitPartition atWeight atWeight []
  | next {start middle finish : Nat} {rest : List Nat}
      (ordered : start ≤ middle) (tail : DebitPartition middle finish rest) :
      DebitPartition start finish ((middle - start) :: rest)

theorem DebitPartition.total {start finish : Nat} {weights : List Nat}
    (partition : DebitPartition start finish weights) :
    start ≤ finish ∧ weights.sum = finish - start := by
  induction partition with
  | done => simp
  | next ordered _ ih =>
    exact ⟨Nat.le_trans ordered ih.1, by
      rw [List.sum_cons, ih.2]
      exact integral_partition _ _ _ ordered ih.1⟩

/-- The current question view clips at the stored stream end and has no
    debit if the clipped clock has not advanced past the stored start. -/
def clippedFundedDuration (fundedSeconds : Nat → Nat) (clock start finish : Nat) : Nat :=
  let through := min clock finish
  if start < through then fundedSeconds through - fundedSeconds start else 0

theorem clipped_duration_agrees (first second : Nat → Nat) (clock start finish : Nat)
    (sameStart : first start = second start)
    (sameEnd : first (min clock finish) = second (min clock finish)) :
    clippedFundedDuration first clock start finish =
      clippedFundedDuration second clock start finish := by
  simp only [clippedFundedDuration, sameStart, sameEnd]

/-- Only materialized units change in the question reads during a holding
    interval. The rate and clipped funded duration determine their loss. -/
def materializedReads (r : SettlementQuoteReads) (rate fundedDuration : Nat) :
    SettlementQuoteReads :=
  { r with questionUnits := r.questionUnits - rate * fundedDuration }

theorem equal_partition_charges (first second : SettlementQuoteReads)
    (index cash bps period minimum firstRate firstDuration secondRate secondDuration : Nat)
    (left right : List Nat)
    (firstIndex : AtIndex first index) (secondIndex : AtIndex second index)
    (sameWeight : first.bookUnits = second.bookUnits) (sameDebit : left.sum = right.sum)
    (fits : left.sum ≤ first.bookUnits)
    (sameUnits : first.questionUnits - firstRate * firstDuration =
      second.questionUnits - secondRate * secondDuration)
    (sameSupply : first.outcomeSupply = second.outcomeSupply)
    (samePrincipal : first.feePrincipalWeight = second.feePrincipalWeight) :
    let a := materializedReads (applyDebits first left) firstRate firstDuration
    let b := materializedReads (applyDebits second right) secondRate secondDuration
    purchaseFee cash (a.rawPrincipal cash) bps period minimum =
      purchaseFee cash (b.rawPrincipal cash) bps period minimum := by
  obtain ⟨u₁, _, n₁, q₁, s₁, p₁⟩ := partition_atIndex first index left firstIndex fits
  obtain ⟨u₂, _, n₂, q₂, s₂, p₂⟩ := partition_atIndex second index right secondIndex
    (by simpa only [← sameWeight, ← sameDebit] using fits)
  apply idleCapacityIndependence_fromSettlementReads
  · change net (applyDebits first left) = net (applyDebits second right)
    rw [n₁, n₂, sameWeight, sameDebit]
  · change (applyDebits first left).bookUnits = (applyDebits second right).bookUnits
    rw [u₁, u₂, sameWeight, sameDebit]
  · simpa only [materializedReads, q₁, q₂] using sameUnits
  · simpa only [materializedReads, s₁, s₂] using sameSupply
  · simpa only [materializedReads, p₁, p₂] using samePrincipal

/-- Common starting state, cumulative endpoints, and clipped question fee
    duration discharge the matched quote operands. -/
theorem equal_charges (r : SettlementQuoteReads)
    (index cash bps period minimum rate duration start finish : Nat) (left right : List Nat)
    (exactIndex : AtIndex r index) (fit : finish - start ≤ r.bookUnits)
    (first : DebitPartition start finish left) (second : DebitPartition start finish right) :
    let a := materializedReads (applyDebits r left) rate duration
    let b := materializedReads (applyDebits r right) rate duration
    purchaseFee cash (a.rawPrincipal cash) bps period minimum =
      purchaseFee cash (b.rawPrincipal cash) bps period minimum :=
  equal_partition_charges r r index cash bps period minimum rate duration rate duration left right
    exactIndex exactIndex rfl (first.total.2.trans second.total.2.symm)
    (first.total.2.symm ▸ fit) rfl rfl rfl

/-- The mode histories need only agree on the question's two funded-time
    observations. Aggregate checkpoints may have different boundaries. -/
theorem equal_charges_from_observations (r : SettlementQuoteReads)
    (index cash bps period minimum rate clock feeStart feeEnd start finish : Nat)
    (firstFunded secondFunded : Nat → Nat) (left right : List Nat)
    (exactIndex : AtIndex r index) (fit : finish - start ≤ r.bookUnits)
    (first : DebitPartition start finish left) (second : DebitPartition start finish right)
    (sameStart : firstFunded feeStart = secondFunded feeStart)
    (sameEnd : firstFunded (min clock feeEnd) = secondFunded (min clock feeEnd)) :
    let a := materializedReads (applyDebits r left) rate
      (clippedFundedDuration firstFunded clock feeStart feeEnd)
    let b := materializedReads (applyDebits r right) rate
      (clippedFundedDuration secondFunded clock feeStart feeEnd)
    purchaseFee cash (a.rawPrincipal cash) bps period minimum =
      purchaseFee cash (b.rawPrincipal cash) bps period minimum := by
  rw [← clipped_duration_agrees firstFunded secondFunded clock feeStart feeEnd sameStart sameEnd]
  exact equal_charges r index cash bps period minimum rate _ start finish left right
    exactIndex fit first second

/-- The ceiling for existing-supply credited weight fits inside purchased weight. -/
theorem credited_le_added (added units supply : Nat) (hs : 0 < supply) :
    rounded (added * supply / units * units) supply ≤ added :=
  (rounded_le _ _ _ hs).mpr (Nat.div_mul_le_self _ _)

/-- The successful mint's book update, including dust carried into fee escrow. -/
def mintBalances (r : SettlementQuoteReads) (cash credited : Nat) : SettlementQuoteReads :=
  let backing := if r.bookUnits = 0 then cash * scale
    else rounded (credited * net r) r.bookUnits
  let carry := r.feeRemainder + (cash * scale - backing)
  { r with bookCash := r.bookCash + cash - carry / scale
           feeRemainder := carry % scale
           bookUnits := r.bookUnits + credited }

private theorem carry_after_mint (raw carry backing : Nat)
    (fits : carry + backing ≤ raw * scale) :
    carry % scale ≤ (raw - carry / scale) * scale ∧
    (raw - carry / scale) * scale - carry % scale = raw * scale - carry := by
  have splitCarry := Nat.div_add_mod carry scale
  rw [Nat.mul_comm scale] at splitCarry
  rw [Nat.sub_mul]
  omega

/-- At a positive whole index the pre-mint ceiling is exact, even when the
    share floor leaves part of the bought weight uncredited. -/
theorem nonempty_mint_atIndex (r : SettlementQuoteReads) (index cash credited : Nat)
    (exactIndex : AtIndex r index) (hu : 0 < r.bookUnits)
    (creditedFit : credited ≤ cash * scale * r.bookUnits / net r) :
    AtIndex (mintBalances r cash credited) index := by
  obtain ⟨carryFit, exactNet⟩ := exactIndex
  have funded := Nat.mul_le_mul_right (net r) creditedFit
  have bought := Nat.div_mul_le_self (cash * scale * r.bookUnits) (net r)
  have creditValue : credited * index ≤ cash * scale := by
    have le := Nat.le_trans funded bought
    rw [exactNet, ← Nat.mul_assoc] at le
    exact Nat.le_of_mul_le_mul_right le hu
  have backing : rounded (credited * net r) r.bookUnits = credited * index := by
    rw [exactNet, ← Nat.mul_assoc]
    simp [rounded, Nat.mul_div_cancel _ hu]
  have carryFits : r.feeRemainder + (cash * scale - credited * index) + credited * index ≤
      (r.bookCash + cash) * scale := by
    rw [Nat.add_mul]
    omega
  have normalized := carry_after_mint _ _ _ carryFits
  unfold net at backing
  simp only [AtIndex, net, mintBalances, ite_eq_right (Nat.ne_of_gt hu), backing]
  refine ⟨normalized.1, ?_⟩
  rw [normalized.2, Nat.add_mul, Nat.mul_add, Nat.mul_comm index credited]
  change r.bookCash * scale - r.feeRemainder = _ at exactNet
  omega

/-- Discharge the credit bound for both branches of the current quote. -/
theorem quote_mint_atIndex (r : SettlementQuoteReads) (index cash : Nat)
    (exactIndex : AtIndex r index) (hu : 0 < r.bookUnits) :
    let added := cash * scale * r.bookUnits / net r
    let credited := if r.outcomeSupply = 0 then added else
      rounded (added * r.outcomeSupply / r.questionUnits * r.questionUnits) r.outcomeSupply
    AtIndex (mintBalances r cash credited) index := by
  apply nonempty_mint_atIndex r index cash _ exactIndex hu
  split
  · exact Nat.le_refl _
  · rename_i nonzero
    exact credited_le_added _ _ _ (Nat.pos_of_ne_zero nonzero)

/-- The successful empty-book route credits exactly the cash scaled to
    weight. A zero-net empty book therefore seeds the unit index. -/
theorem empty_mint_seeds_index (r : SettlementQuoteReads) (cash : Nat)
    (empty : r.bookUnits = 0) (zeroNet : AtIndex r 1) :
    AtIndex (mintBalances r cash (cash * scale)) 1 := by
  obtain ⟨carryFit, exactNet⟩ := zeroNet
  have fits : r.feeRemainder + 0 ≤ (r.bookCash + cash) * scale := by
    rw [Nat.add_mul]
    omega
  have normalized := carry_after_mint _ _ _ fits
  simp only [AtIndex, net, mintBalances, empty, ↓reduceIte, Nat.sub_self, Nat.add_zero,
    Nat.zero_add, Nat.one_mul]
  refine ⟨normalized.1, ?_⟩
  rw [normalized.2, Nat.add_mul]
  unfold net at exactNet
  simp only [empty, Nat.mul_zero] at exactNet
  omega

/-- The nested funding ceilings compare only net cash with the scaled target.
    At a whole index this means the same funding status at every positive
    surviving weight while the target is fixed. -/
theorem funded_atIndex (r : SettlementQuoteReads) (index numerator denominator : Nat)
    (exactIndex : AtIndex r index) (hu : 0 < r.bookUnits) (hd : 0 < denominator) :
    rounded (rounded (r.bookUnits * numerator) denominator + r.feeRemainder) scale
      ≤ r.bookCash ↔ numerator ≤ index * denominator := by
  obtain ⟨carryFit, exactNet⟩ := exactIndex
  rw [rounded_le _ _ _ (by decide : 0 < scale)]
  have netBound : ∀ need, need + r.feeRemainder ≤ r.bookCash * scale ↔ need ≤ net r := by
    intro need
    unfold net
    omega
  rw [netBound, exactNet, rounded_le _ _ _ hd, Nat.mul_comm index r.bookUnits, Nat.mul_assoc]
  exact ⟨fun h => Nat.le_of_mul_le_mul_left h hu, Nat.mul_le_mul_left _⟩

end Inv50.ExactIndex

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for name in #[``Inv50.ExactIndex.zero_debit, ``Inv50.ExactIndex.partition_atIndex,
    ``Inv50.ExactIndex.surviving_index, ``Inv50.ExactIndex.DebitPartition.total,
    ``Inv50.ExactIndex.equal_partition_charges, ``Inv50.ExactIndex.equal_charges,
    ``Inv50.ExactIndex.equal_charges_from_observations,
    ``Inv50.ExactIndex.credited_le_added, ``Inv50.ExactIndex.quote_mint_atIndex,
    ``Inv50.ExactIndex.empty_mint_seeds_index, ``Inv50.ExactIndex.funded_atIndex] do
    let axioms ← Lean.collectAxioms name
    unless axioms.all allowed.contains do
      throwError "{name} uses unexpected axioms: {axioms}"
    logInfo m!"Audited {name}"
