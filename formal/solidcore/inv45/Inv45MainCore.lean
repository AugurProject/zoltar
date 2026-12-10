import Inv45MainPrefix
import Inv45MainTrimBindings

/-! Partial current generated refinement: the complete scalar arithmetic prefix
and the formatter's numeric zero-stripping loop. String calls, concatenation
and the public getter remain separate obligations; this is not INV-45 coverage. -/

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
  for name in #[``Inv45.MainNumeric.generated_prefix, ``Inv45.MainNumeric.generated_pair,
      ``Inv45.MainNumeric.decomposition, ``Inv45.MainNumeric.bounds] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected INV-45 numeric core axiom {dep}"
