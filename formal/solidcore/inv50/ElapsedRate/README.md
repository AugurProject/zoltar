# INV-50 purchase releases at elapsed seconds

The strict claim that an above-minimum purchase fee never pays providers faster than the holding rate does not hold on the ordinary source-accounting domain. For an isolated purchase, the cumulative raw release at every second lies between the floor and ceiling of the ideal elapsed holding charge. The purchase can reach that ceiling before the actual holding fee produces its first raw collateral unit. The purchase charge, vesting duration and idle-capacity rules are separate clauses. [Issue #1899](https://github.com/AugurProject/zoltar/issues/1899) · [Catalogue](../../../../docs/reference/invariants.html#inv-50)

## Units and the universal comparison

The configured period is 1–30 days, expressed in seconds. Write `P` for that period, `B` for the smaller of the added cash and quoted principal in raw collateral, `n = B × annualFeeBps`, and `D = 10,000 × 365 × 86,400`. Above the minimum, the purchase charge is `F = ceil(n × P / D)`. Its scheduled rate is `F/P` raw units per second. The unrounded annual holding-rate line is `n/D` raw units per second. The documented purchase ceiling can add less than one raw unit over the entire period. The source holding quote rounds up **in claim-weight units per second**. Its raw cash realization also depends on the active interval, book index and carry. [Contract units](../../../../docs/reference/contract-inventory.html#security-pool-settlement-precision) · [Fee design](../../../../docs/explanation/fees.html#purchase-fee-vesting)

For every elapsed whole second `t ≤ P`, an isolated purchase releases `floor(F × t / P)`. Its value is at least `floor(n × t / D)` and at most `ceil(n × t / D)`. It stays at or below the *unrounded* line at every observation exactly when `D` divides `n × P`. Expiry alone supplies the necessary condition. [Universal proofs](ElapsedRate.lean)

Earlier deposits share a vesting numerator. A single additional fee's marginal release equals its isolated floor plus one exactly when the two period residues at the observation sum to at least `P`. At expiry its contribution is always exactly `F`. At unit index with matched elapsed time and zero holding carry, a holding rate of `r` scaled units per second produces `floor(r × t / S)` raw units for `S = 10⁹`. The marginal purchase stays below that amount for **every** elapsed second and **every** possible purchase residue precisely when `F ≤ P × floor(r/S)`. This uniform criterion includes all integer residues. Individual reachable histories may have a smaller set. At zero purchase residue the earlier endpoint criterion is `F × S ≤ r × P`. Actual provider distributions also depend on eligibility and allocation. [Cumulative release comparison](../HoldingRate/README.md) · [Capital allocation](../Distribution/README.md)

## Slot-aligned ordinary accounting certificate

An isolated first purchase adds **93,840 raw units** at a unit book index, with 10,000 annual bps, a one-day purchase period and a one-unit minimum. At **336 seconds**, the three amounts can be read separately.

| Quantity | At 336 seconds |
| --- | ---: |
| Ideal holding charge | 31,530,240 / 31,536,000 raw |
| Purchase release | floor(258 × 336 / 86,400) = **1 raw** |
| Installed holding accrual | 2,975,647 × 336 = 999,817,392 scaled |
| Holding collection with zero opening carry | **0 raw** |
| Purchase and holding contributions to the sole eligible provider | **1 raw** and **0 raw** |

The initial fee exceeds the minimum. The holding rate rounds upward in scaled units, the resolution reserve is retained, and both normalizations leave the stream active through observation. The opening time has residue 11 modulo 12 and the comparison spans 28 twelve-second slots. The 336-second observation fits inside one 780-second remaining price-valid window. With one fully eligible commitment and no old streams, carry, escrow or resolution release, the allocation's eligible and total weights coincide. These amounts are incremental earned collateral credited to that position. A later wallet withdrawal can include unrelated earnings. [Checked amounts](SlotCertificate.lean) · [Source funding and attribution](../Rate/README.md)

This is a numerical certificate about normal source computations under an admitted fresh funded purchase. Installation, the admitted question, an adequately backed eligible position, successful token transfers, matching clocks and continued price validity are execution premises. It does not attest a deployed transaction or construct the preceding deployment history.

## Replay

From the repository root with native Lean 4.36.0 and solc 0.8.35, run

```sh
python3 -IB formal/solidcore/inv50/ElapsedRate/replay.py \
  --solc /path/to/solc-0.8.35 --lean /path/to/lean
```

The runner binds the catalogue, published units, purchase and holding arithmetic, period installation, cumulative release, normalization, conversion and allocation on the Solidity tree at `bd53210dd0`. It compiles the three Lean modules in temporary storage and checks all six theorem axiom reports.
