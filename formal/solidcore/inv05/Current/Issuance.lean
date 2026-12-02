import Inv66

namespace Inv05.Current
open Inv66

theorem issuance (cash fees remainder deposit weight question supply : Nat)
    (carryFits : remainder ≤ cash * scale) (positiveWeight : 0 < weight)
    (positiveNet : 0 < netCash cash remainder) :
    let net := netCash cash remainder
    let bought := purchased deposit weight net
    let credit := (mintQuote deposit weight net question supply).2
    let dust := mintDust deposit weight net credit
    let (moved, next) := carry remainder dust
    let afterNet := netCash (cash + deposit - moved) next
    bought * net ≤ deposit * scale * weight ∧
    deposit * scale * weight - bought * net < net ∧
    net * (weight + credit) ≤ afterNet * weight := by
  dsimp only
  let net := netCash cash remainder
  let credit := (mintQuote deposit weight net question supply).2
  have creditBound : credit ≤ purchased deposit weight net := by
    cases supply with
    | zero => simp [credit, mintQuote]
    | succ s => exact (existing_mint deposit weight net question (s+1) (by omega)).1
  have backing := (mint_backing cash fees remainder deposit weight credit carryFits positiveWeight creditBound).2.2.2.2
  have bound : credit * net ≤ ceilDiv (credit * net) weight * weight := by
    have split := Nat.mod_add_div (credit * net) weight
    have rem := Nat.mod_lt (credit * net) positiveWeight
    unfold ceilDiv
    split <;> simp only [Nat.add_mul, Nat.one_mul, Nat.add_zero]
    all_goals rw [Nat.mul_comm ((credit * net) / weight) weight]; omega
  refine ⟨?_, ?_, ?_⟩
  · simpa [purchased, Nat.ne_of_gt positiveWeight] using Nat.div_mul_le_self (deposit * scale * weight) net
  · change deposit * scale * weight - purchased deposit weight net * net < net
    simp only [purchased, if_neg (Nat.ne_of_gt positiveWeight)]
    rw [Nat.mul_comm (_ / _) net, ← Nat.mod_eq_sub_mul_div]
    exact Nat.mod_lt _ positiveNet
  · have scaled := Nat.mul_le_mul_right weight (Nat.le_of_eq backing.symm)
    apply Nat.le_trans _ scaled
    change net * (weight + credit) ≤ (net + ceilDiv (credit * net) weight) * weight
    rw [Nat.mul_add, Nat.add_mul]
    exact Nat.add_le_add_left (by simpa only [Nat.mul_comm net credit] using bound) _

end Inv05.Current

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for dep in ← collectAxioms ``Inv05.Current.issuance do
    unless allowed.contains dep do throwError "Unexpected issuance axiom {dep}"
