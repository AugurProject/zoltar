import Inv03Proved

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division

namespace Inv03.Current

/-- Successful net cash conversion subtracts carry from capped cash times SCALE. -/
theorem netWord (cash carry : Nat) (cashBound : cash < 2^128) :
    cash * 10^9 - carry < R := by
  exact lt_of_le_of_lt (Nat.sub_le ..)
    (lt_trans (Nat.mul_lt_mul_of_pos_right cashBound (by decide)) (by decide))

/-- Even a frozen question larger than the active total has a representable
raw value if its own weight and the raw book cash are each below 2^128. -/
theorem rawWord (q cash carry total : Nat) (hq : q < 2^128)
    (hc : cash < 2^128) (ht : 0 < total) :
    rawValue q (cash * 10^9 - carry) total < R := by
  have product : q * cash < R := by
    calc
      q * cash ≤ q * 2^128 := Nat.mul_le_mul_left q (Nat.le_of_lt hc)
      _ < 2^128 * 2^128 := Nat.mul_lt_mul_of_pos_right hq (by decide)
  apply lt_of_le_of_lt _ product
  unfold rawValue
  apply Nat.div_le_of_le_mul
  calc
    q * (cash * 10^9 - carry) ≤ q * (cash * 10^9) :=
      Nat.mul_le_mul_left q (Nat.sub_le ..)
    _ = (q * cash) * 10^9 := (Nat.mul_assoc ..).symm
    _ ≤ (q * cash) * (total * 10^9) :=
      Nat.mul_le_mul_left _ (Nat.le_mul_of_pos_left _ ht)
    _ = total * 10^9 * (q * cash) := Nat.mul_comm ..

/-- For the quote's per-call inputs, instantiate the published theorem on the
included-weight domain. Otherwise use its execution and maximality lemmas
with the more general raw-value word bound. -/
theorem quote (state : State) (q supply rate cash carry total : Nat)
    (supplyWord : supply < R) (rateBound : rate ≤ 10^18)
    (cashBound : cash < 2^128) (qBound : q < 2^128) (totalBound : total < 2^128)
    (netPositive : carry < cash * 10^9) (totalPositive : 0 < total) :
    let net := cash * 10^9 - carry
    let floorCash := ceilQuot (supply * rate) (10^18)
    ∃ b, feeBudget state q supply rate net total = some b ∧
      (floorCash ≤ rawValue q net total →
        b ≤ q ∧ floorCash ≤ rawValue (q - b) net total ∧
        (b < q → rawValue (q - (b + 1)) net total < floorCash) ∧
        ∀ removed, removed ≤ q →
          (floorCash ≤ rawValue (q - removed) net total ↔ removed ≤ b)) ∧
      (rawValue q net total < floorCash → b = 0) := by
  dsimp only
  let net := cash * 10^9 - carry
  let floorCash := ceilQuot (supply * rate) (10^18)
  have hn : 0 < net := Nat.sub_pos_of_lt netPositive
  have nw : net < R := netWord cash carry cashBound
  have witness : ∃ b, feeBudget state q supply rate net total = some b ∧
      (floorCash ≤ rawValue q net total →
        b ≤ q ∧ ∀ removed, removed ≤ q →
          (floorCash ≤ rawValue (q - removed) net total ↔ removed ≤ b)) ∧
      (rawValue q net total < floorCash → b = 0) := by
    by_cases included : q ≤ total
    · exact maximumRemoval state q supply rate net total supplyWord rateBound nw
        totalBound included hn totalPositive
    · let b := budget q floorCash net total
      have qWord : q < R := lt_trans qBound (by decide)
      have totalWord : total < R := lt_trans totalBound (by decide)
      have rateWord : rate < R := lt_of_le_of_lt rateBound (by decide)
      have floorWord : floorCash < R := lt_of_le_of_lt
        ((ceil_le _ _ _ (by decide)).mpr (Nat.mul_le_mul_left supply rateBound)) supplyWord
      have scaledWord : total * 10^9 < R :=
        lt_trans (Nat.mul_lt_mul_of_pos_right totalBound (by decide)) (by decide)
      let ctx := CheckedWordCall.ctx model
      have ev := Harness.execute 49965 ctx (CheckedWordCall.initial ctx state) q supply rate net total
        qWord supplyWord rateWord nw totalWord hn totalPositive floorWord scaledWord
        (rawWord q cash carry total qBound cashBound totalPositive)
      rw [← Harness.checkedBody] at ev
      exact ⟨b, CheckedWordCall.returnsWord model Harness.fn "feeBudget" state _ _ b
        (Option.some_get _).symm (Harness.frameOk _ _ _ _ _) Harness.returns Harness.accepts ev,
        maximal q supply rate net total hn totalPositive⟩
  obtain ⟨b, result, funded, underfunded⟩ := witness
  refine ⟨b, result, ?_, underfunded⟩
  intro enough
  obtain ⟨fits, iffFits⟩ := funded enough
  refine ⟨fits, (iffFits b fits).mpr (Nat.le_refl b), ?_, iffFits⟩
  intro next
  apply Nat.lt_of_not_ge
  intro nextFits
  have := (iffFits (b + 1) next).mp nextFits
  omega

end Inv03.Current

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
  for dep in ← collectAxioms ``Inv03.Current.quote do
    unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do throwError "Unexpected current INV-03 axiom {dep}"
