import PeriodFee
import Inv08Current

namespace Inv50.Current

def denominator : Nat := 10000 * (365 * 86400)

def purchaseBase (cash quotedPrincipal : Nat) := min cash quotedPrincipal

def periodCharge (base annualBps period : Nat) :=
  rounded (base * (annualBps * period)) denominator

def purchaseFee (cash quotedPrincipal annualBps period minimumFee : Nat) :=
  max minimumFee (periodCharge (purchaseBase cash quotedPrincipal) annualBps period)

theorem purchaseBase_exact (cash quotedPrincipal : Nat) :
    (cash ≤ quotedPrincipal → purchaseBase cash quotedPrincipal = cash) ∧
    (quotedPrincipal ≤ cash → purchaseBase cash quotedPrincipal = quotedPrincipal) :=
  ⟨Nat.min_eq_left, Nat.min_eq_right⟩

theorem ceiling_and_minimum (cash principal bps period minimumFee : Nat) :
    let n := purchaseBase cash principal * (bps * period)
    let charge := periodCharge (purchaseBase cash principal) bps period
    n ≤ charge * denominator ∧ charge * denominator < n + denominator ∧
    (charge * denominator = n ↔ n % denominator = 0) ∧
    minimumFee ≤ purchaseFee cash principal bps period minimumFee ∧
    (charge ≤ minimumFee → purchaseFee cash principal bps period minimumFee = minimumFee) ∧
    (minimumFee ≤ charge → purchaseFee cash principal bps period minimumFee = charge) := by
  dsimp only [periodCharge, purchaseFee]
  have h := rounding (purchaseBase cash principal * (bps * period)) denominator (by decide)
  exact ⟨h.1, h.2.1, ⟨fun e => h.2.2.mp e.le, fun r => Nat.le_antisymm (h.2.2.mpr r) h.1⟩,
    Nat.le_max_left .., Nat.max_eq_left, Nat.max_eq_right⟩

/-- The factor, denominator and rounded result fit their Solidity words.
    The numerator is a mathematical product used by full-precision mulDiv. -/
theorem configuredWidths (cash principal bps period minimumFee : Nat)
    (cashFit : cash < 2^256) (annualBound : bps ≤ 10000)
    (minPeriod : 86400 ≤ period) (maxPeriod : period ≤ 30 * 86400)
    (minimumFit : minimumFee < 2^128) :
    0 < period ∧ period < 2^48 ∧ bps * period < 2^256 ∧
    0 < denominator ∧ denominator < 2^256 ∧
    periodCharge (purchaseBase cash principal) bps period ≤ purchaseBase cash principal ∧
    purchaseFee cash principal bps period minimumFee < 2^256 := by
  have factor : bps * period ≤ denominator :=
    (Nat.mul_le_mul annualBound maxPeriod).trans (by decide)
  let base := purchaseBase cash principal
  let charge := periodCharge base bps period
  have upper := (rounding (base * (bps * period)) denominator (by decide)).2.1
  change charge * denominator < base * (bps * period) + denominator at upper
  have budget := Nat.mul_le_mul_left base factor
  have bound : charge ≤ base := by
    by_contra! h
    have gap := Nat.mul_le_mul_right denominator (show base + 1 ≤ charge by omega)
    rw [Nat.add_mul, Nat.one_mul] at gap
    omega
  have baseFit : base < 2^256 := (Nat.min_le_left ..).trans_lt cashFit
  exact ⟨by omega, by omega, factor.trans_lt (by decide), by decide, by decide, bound,
    Nat.max_lt.mpr ⟨minimumFit.trans (by decide), bound.trans_lt baseFit⟩⟩

/-- Compare the two actual post-checkpoint quotes at fixed cash and configuration. -/
theorem idleCapacityIndependence (cash firstPrincipal secondPrincipal bps period minimumFee : Nat)
    (sameBase : purchaseBase cash firstPrincipal = purchaseBase cash secondPrincipal) :
    purchaseFee cash firstPrincipal bps period minimumFee =
      purchaseFee cash secondPrincipal bps period minimumFee := by
  simp only [purchaseFee, sameBase]

theorem idleCapacityIndependence_cashCapped (cash firstPrincipal secondPrincipal bps period minimumFee : Nat)
    (firstCapped : cash ≤ firstPrincipal) (secondCapped : cash ≤ secondPrincipal) :
    purchaseFee cash firstPrincipal bps period minimumFee =
      purchaseFee cash secondPrincipal bps period minimumFee :=
  idleCapacityIndependence _ _ _ _ _ _
    ((Nat.min_eq_left firstCapped).trans (Nat.min_eq_left secondCapped).symm)

/-- Arithmetic reads at a successful charge quote. Question units are the
    materialized units returned by `scaledQuestion`. The source guards establish
    the domain of the natural-number operations below. -/
structure SettlementQuoteReads where
  bookCash : Nat
  feeRemainder : Nat
  bookUnits : Nat
  questionUnits : Nat
  outcomeSupply : Nat
  feePrincipalWeight : Nat

def SettlementQuoteReads.rawPrincipal (reads : SettlementQuoteReads) (cash : Nat) : Nat :=
  let scale := 10^9
  let netCash := reads.bookCash * scale - reads.feeRemainder
  let addedUnits := if reads.bookUnits = 0 then cash * scale
    else cash * scale * reads.bookUnits / netCash
  let increment := if reads.outcomeSupply = 0 then addedUnits
    else
      let shares := addedUnits * reads.outcomeSupply / reads.questionUnits
      rounded (reads.feePrincipalWeight * shares) reads.outcomeSupply
  if reads.bookUnits = 0 then cash
  else rounded (increment * netCash) (reads.bookUnits * scale)

/-- Compare the settlement operands of two successful charge quotes at fixed
    purchase cash. Cash and carry enter through their net scaled value. -/
theorem settlementReads_sameBase (cash : Nat) (first second : SettlementQuoteReads)
    (sameNetCash : first.bookCash * 10^9 - first.feeRemainder =
      second.bookCash * 10^9 - second.feeRemainder)
    (sameBookUnits : first.bookUnits = second.bookUnits)
    (sameQuestionUnits : first.questionUnits = second.questionUnits)
    (sameSupply : first.outcomeSupply = second.outcomeSupply)
    (samePrincipalWeight : first.feePrincipalWeight = second.feePrincipalWeight) :
    purchaseBase cash (first.rawPrincipal cash) = purchaseBase cash (second.rawPrincipal cash) := by
  simp only [SettlementQuoteReads.rawPrincipal, sameNetCash, sameBookUnits,
    sameQuestionUnits, sameSupply, samePrincipalWeight]

/-- Matched settlement operands give the same base and the same charge. -/
theorem idleCapacityIndependence_fromSettlementReads
    (cash bps period minimumFee : Nat) (first second : SettlementQuoteReads)
    (sameNetCash : first.bookCash * 10^9 - first.feeRemainder =
      second.bookCash * 10^9 - second.feeRemainder)
    (sameBookUnits : first.bookUnits = second.bookUnits)
    (sameQuestionUnits : first.questionUnits = second.questionUnits)
    (sameSupply : first.outcomeSupply = second.outcomeSupply)
    (samePrincipalWeight : first.feePrincipalWeight = second.feePrincipalWeight) :
    purchaseFee cash (first.rawPrincipal cash) bps period minimumFee =
      purchaseFee cash (second.rawPrincipal cash) bps period minimumFee :=
  idleCapacityIndependence _ _ _ _ _ _
    (settlementReads_sameBase cash first second sameNetCash sameBookUnits
      sameQuestionUnits sameSupply samePrincipalWeight)

open Inv08 Inv08.Current

/-- A successful nonzero funding call appends a logical deposit to the purchase-fee
    schedule with expiry funding time plus period, including when it merges a stored
    expiry record. The resolution-fee schedule is unchanged. -/
theorem ordinaryFunding {p : Pair} {hp hr : List Deposit} {pp pr wallTime : Nat}
    (cash principal bps period minimumFee : Nat)
    (trace : PairReachable p hp pp hr pr) (configured : p.purchase.duration = period)
    (wall : wallTime = p.through) (endFit : wallTime + period < 2^48)
    (nonzero : 0 < purchaseFee cash principal bps period minimumFee)
    (cap : p.purchase.outstanding + purchaseFee cash principal bps period minimumFee < 2^128) :
    let fee := purchaseFee cash principal bps period minimumFee
    let post : Pair := ⟨addStream p.purchase fee, p.resolution⟩
    PairReachable post (hp ++ [⟨nextId p.purchase, ⟨p.purchase.through, fee⟩⟩]) pp hr pr ∧
    post.purchase.duration = period ∧ ends post.purchase (nextId p.purchase) = wallTime + period := by
  subst wallTime
  subst period
  exact ⟨PairReachable.fundPurchase trace rfl endFit nonzero cap, rfl,
    by simp [ends, addStream, Pair.through]⟩

/-- The deposit appended by a funding call is the fee itself, so once both schedules
    reach their last expiries the whole fee has vested along with every earlier deposit. -/
theorem fundedPurchaseVests {p : Pair} {hp hr : List Deposit} {pp pr : Nat} (fee : Nat)
    (trace : PairReachable p hp pp hr pr) (schedule : Schedule p.through times stop)
    (purchaseExpiry : ends p.purchase p.purchase.last ≤ stop)
    (resolutionExpiry : ends p.resolution p.resolution.last ≤ stop)
    (funded : ∃ d ∈ hp, d.stream.budget = fee) :
    pp + pr + (p.run times).2 = totalRate (streams hp) + totalRate (streams hr) ∧
      fee ≤ totalRate (streams hp) ∧
      (p.run times).1.purchase.outstanding = 0 := by
  obtain ⟨paid, zero, _⟩ := pairFullVesting trace schedule purchaseExpiry resolutionExpiry
  refine ⟨paid, ?_, zero⟩
  obtain ⟨d, mem, rfl⟩ := funded
  clear trace schedule purchaseExpiry resolutionExpiry paid zero
  induction hp with
  | nil => simp at mem
  | cons x xs ih =>
    simp only [streams, List.map_cons, totalRate, List.sum_cons, List.mem_cons] at mem ih ⊢
    rcases mem with rfl | tail
    · omega
    · have := ih tail
      omega

/-- If `F · D < B · A · P + D`, then vesting `F` linearly over `P` seconds stays below the
    exact accrual `B · A · e / D` plus one unit at every elapsed `e`, as a rational and after
    flooring to whole units. -/
theorem vestingBelowAccrual (F B A P D e : Nat) (positive : 0 < P) (dpos : 0 < D)
    (charge : F * D < B * A * P + D) :
    F * min e P * D < (B * A * e + D) * P ∧ F * min e P / P * D < B * A * e + D := by
  have exact : F * min e P * D < (B * A * e + D) * P := by
    rcases Nat.eq_zero_or_pos (min e P) with zero | pos
    · rw [zero, Nat.mul_zero, Nat.zero_mul]
      exact Nat.mul_pos (Nat.add_pos_right _ dpos) positive
    · have le_e : min e P ≤ e := Nat.min_le_left ..
      have le_p : min e P ≤ P := Nat.min_le_right ..
      calc F * min e P * D
          = F * D * min e P := by rw [Nat.mul_right_comm]
        _ < (B * A * P + D) * min e P := Nat.mul_lt_mul_of_pos_right charge pos
        _ = B * A * min e P * P + D * min e P := by
            rw [Nat.add_mul, Nat.mul_right_comm (B * A) P, Nat.mul_comm D]
        _ ≤ B * A * e * P + D * P :=
            Nat.add_le_add (Nat.mul_le_mul_right _ (Nat.mul_le_mul_left _ le_e))
              (Nat.mul_le_mul_left _ le_p)
        _ = (B * A * e + D) * P := (Nat.add_mul ..).symm
  refine ⟨exact, ?_⟩
  have floor := Nat.div_mul_le_self (F * min e P) P
  have scaled : F * min e P / P * D * P < (B * A * e + D) * P := by
    calc F * min e P / P * D * P
        = F * min e P / P * P * D := Nat.mul_right_comm ..
      _ ≤ F * min e P * D := Nat.mul_le_mul_right _ floor
      _ < _ := exact
  exact Nat.lt_of_mul_lt_mul_right scaled

/-- Above the minimum the fee is the rounded-up period charge on base `B` at annual rate
    `A` over period `P`. Its own vesting after `e` seconds, `fee · min(e, P) / P`, is less
    than one raw unit above the exact holding-rate accrual `B · A · e / D` on that base,
    both as a rational and after flooring to whole units. -/
theorem releaseBound (cash principal bps period minimumFee e : Nat) (positive : 0 < period)
    (above : minimumFee < periodCharge (purchaseBase cash principal) bps period) :
    purchaseFee cash principal bps period minimumFee * min e period * denominator <
        (purchaseBase cash principal * bps * e + denominator) * period ∧
      purchaseFee cash principal bps period minimumFee * min e period / period * denominator <
        purchaseBase cash principal * bps * e + denominator := by
  have fee : purchaseFee cash principal bps period minimumFee =
      periodCharge (purchaseBase cash principal) bps period := Nat.max_eq_right above.le
  have ceiling := (ceiling_and_minimum cash principal bps period minimumFee).2.1
  rw [fee]
  apply vestingBelowAccrual _ _ _ _ _ _ positive (by decide)
  rw [← Nat.mul_assoc] at ceiling
  exact ceiling

/-- The added deposit contributes this exact numerator on top of older deposits.
    The shared period is the denominator until INV-08 releases whole units. -/
theorem ordinaryContribution (funded period fee t : Nat) (history : List Stream)
    (forward : funded ≤ t) (older : ∀ stream ∈ history, stream.fundedAt ≤ t) :
    integral period t (history ++ [⟨funded, fee⟩]) - baseline (history ++ [⟨funded, fee⟩]) =
      integral period t history - baseline history + fee * min (t - funded) period := by
  have previous := afterFunding period t history older
  have ordered : funded ≤ min t (funded + period) := Nat.le_min.mpr ⟨forward, by omega⟩
  have elapsed : min t (funded + period) - funded = min (t - funded) period := by omega
  have contribution := Nat.mul_sub_left_distrib fee (min t (funded + period)) funded
  rw [elapsed] at contribution
  have weighted := Nat.mul_le_mul_left fee ordered
  simpa only [integral, baseline, List.map_append, List.sum_append, List.map_cons,
    List.map_nil, List.sum_cons, List.sum_nil, Nat.add_zero] using
    (show (integral period t history + fee * min t (funded + period)) -
          (baseline history + fee * funded) =
          integral period t history - baseline history + fee * min (t - funded) period by omega)

theorem ordinaryContribution_full (funded period fee t : Nat)
    (positive : 0 < period) (expired : funded + period ≤ t) :
    fee * min (t - funded) period / period = fee := by
  rw [Nat.min_eq_right (show period ≤ t - funded by omega), Nat.mul_div_cancel _ positive]

end Inv50.Current

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for name in #[``Inv50.Current.covers_charge, ``Inv50.Current.period_vs_rounded_seconds, ``Inv50.Current.scaled_period_comparison, ``Inv50.Current.exact_scaled_second,
    ``Inv50.Current.purchaseBase_exact, ``Inv50.Current.ceiling_and_minimum,
    ``Inv50.Current.configuredWidths, ``Inv50.Current.idleCapacityIndependence,
    ``Inv50.Current.idleCapacityIndependence_cashCapped, ``Inv50.Current.settlementReads_sameBase,
    ``Inv50.Current.idleCapacityIndependence_fromSettlementReads, ``Inv50.Current.ordinaryFunding,
    ``Inv50.Current.fundedPurchaseVests, ``Inv50.Current.vestingBelowAccrual, ``Inv50.Current.releaseBound,
    ``Inv50.Current.ordinaryContribution, ``Inv50.Current.ordinaryContribution_full] do
    let axioms ← Lean.collectAxioms name
    unless axioms.all allowed.contains do
      throwError "{name} uses unexpected axioms: {axioms}"
