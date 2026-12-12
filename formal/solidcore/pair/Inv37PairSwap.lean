import Inv37PairMain
import Inv32MainProved
/-! INV-37 swap backing at the pair's reserve check on main's generated quote harness:
`Inv37Main.swapBackingAtCheck_of_refinement` instantiated with `Inv32MainProved.forwardRefines` and
`Inv32MainProved.inverseSound`. -/
namespace Inv37PairSwap
open Inv37Source Inv32Division

theorem swapBackingAtCheck (x y gross out fee supply afterIn afterOut : Nat)
    (hx : x < R) (hy : y < R) (hg : gross < R) (ho : out < R) (hf : fee < R)
    (hi : afterIn < R) (hout : afterOut < R) (sumFits : x + gross < R)
    (quote : Inv32Source.returnsAmount "quoteExactInput" x y gross fee out ∨
             Inv32Source.returnsAmount "quoteExactOutput" x y out fee gross)
    (passed : passedReserveCheck afterIn afterOut (x + gross) (y - out) ∨
              passedReserveCheck afterOut afterIn (y - out) (x + gross)) :
    x * y * supply^2 ≤ afterIn * afterOut * supply^2 :=
  Inv37Main.swapBackingAtCheck_of_refinement Inv32MainProved.forwardRefines Inv32MainProved.inverseSound x y gross
    out fee supply afterIn afterOut hx hy hg ho hf hi hout sumFits quote passed

end Inv37PairSwap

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
  for dep in ← collectAxioms ``Inv37PairSwap.swapBackingAtCheck do
    unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
      throwError "Unexpected INV-37 pair axiom {dep}"
