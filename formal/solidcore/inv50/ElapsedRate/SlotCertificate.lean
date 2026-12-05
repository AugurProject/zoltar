import ElapsedRate

namespace Inv50.ElapsedRate.SlotCertificate
open Current (rounded)

/-- Arithmetic projection of the two normalizeFeeStream calls, with the
    deployment's one-day expiry grid. -/
private def normalized (rate clock budget limit : Nat) :=
  let last := min (min limit (2^33-1)) (clock+budget/rate)
  let aligned := last-last%86400
  if rate = 0 ∨ aligned ≤ clock then 0 else aligned

/-- Ordinary funded first purchase, no earlier cash carry or streams. The
    finite price-valid observation is 28 twelve-second slots after funding.
    The terminal amounts are incremental earnings credited to the only eligible
    provider, with the rest of the checkpoint held fixed. -/
theorem amounts :
    let cash := 93840
    let scale := 10^9
    let bps := 10000
    let year := 365*86400
    let den := 10000*year
    let period := 86400
    let start := 1800057611
    let t := 28*12
    let commitment := 1000000
    let units := cash*scale
    let floor := rounded (cash*(5*10^17)) (10^18)
    let available := units - rounded (floor*units*scale) units
    let reserve := rounded (units*bps*(3*period)) den
    let fee := max 1 (rounded (cash*bps*period) den)
    let rate := rounded (units*bps) den
    let quoteEnd := normalized rate start (available-reserve) (2^48-1)
    let installedEnd := normalized rate start available quoteEnd
    let purchase := fee*t/period
    let holdingScaled := rate*t*units/units
    let holding := holdingScaled/scale
    0 < cash ∧ cash ≤ commitment ∧ 1 < fee ∧ 1 ≤ bps ∧ bps ≤ 10000 ∧
    period ≤ 30*86400 ∧ (10^15 : Nat) ≤ 5*10^17 ∧ 5*10^17 ≤ (10^18 : Nat) ∧
    units < 2^128 ∧ rate < 2^128 ∧ start%12 = 11 ∧ t < 780 ∧
    start+t < installedEnd ∧ installedEnd = quoteEnd ∧ fee = 258 ∧
    rate = 2975647 ∧ cash*t = 31530240 ∧ cash*t < year ∧
    holdingScaled = 999817392 ∧ purchase = 1 ∧ holding = 0 ∧
    purchase*commitment/commitment = 1 ∧ holding*commitment/commitment = 0 := by decide

end Inv50.ElapsedRate.SlotCertificate

#print axioms Inv50.ElapsedRate.SlotCertificate.amounts
