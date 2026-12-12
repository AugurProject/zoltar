import Uni04Internal
import Uni04Fixtures
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Uni04

/-- UNI-04: the complete current public selector returns exactly the truncated hash of the ABI pair. -/
theorem childIdentity (n : Nat) (c : Context) (before : State) (parent outcome : Nat)
    (zeroValue : c.value=0) (parentFit : parent<2^248) (outcomeFit : outcome<R) :
    model.callTargetWithContextTree (n+11) (.selector selector) c before [.word parent,.word outcome]=
      some (pure (.returned (returnedState c before)
        [.word (keccakWord (storageWordBytes parent++storageWordBytes outcome)%2^248)])) ∧
    (returnedState c before).storage=before.storage ∧ childId parent outcome<2^248 :=
  ⟨selectorCallWithContext n c before parent outcome zeroValue parentFit outcomeFit,
    storagePreserved c before,childIdFits parent outcome⟩

/-- Repeated derivations of one pair return one ID, independently of storage, sender or clock.
    No injectivity of different hash inputs is asserted. -/
theorem samePair (n m : Nat) (c d : Context) (a b : State) (parent outcome : Nat)
    (zeroC : c.value=0) (zeroD : d.value=0) (parentFit : parent<2^248) (outcomeFit : outcome<R) :
    ∃ id,model.callTargetWithContextTree (n+11) (.selector selector) c a [.word parent,.word outcome]=
      some (pure (.returned (returnedState c a) [.word id])) ∧
    model.callTargetWithContextTree (m+11) (.selector selector) d b [.word parent,.word outcome]=
      some (pure (.returned (returnedState d b) [.word id])) :=
  ⟨childId parent outcome,selectorCallWithContext n c a parent outcome zeroC parentFit outcomeFit,
    selectorCallWithContext m d b parent outcome zeroD parentFit outcomeFit⟩

end Uni04

private def nativeDecideAxiom (env : Lean.Environment) (name : Lean.Name) : Bool :=
  name.components.contains `_native &&
    (name.components.contains `native_decide || name.components.contains `bv_decide) &&
    match env.find? name with
    | some (.axiomInfo info) => info.type.isAppOfArity ``Eq 3 &&
        info.type.getArg! 0 == .const ``Bool [] && info.type.getArg! 2 == .const ``Bool.true []
    | _ => false

open Lean in
run_cmd
  let allowed := #[``propext,``Classical.choice,``Quot.sound]
  for name in #[``Uni04.libraryExecute,``Uni04.libraryCall,``Uni04.getterExecute,
      ``Uni04.selectorCallWithContext,``Uni04.publicInternalCall,``Uni04.childIdentity,
      ``Uni04.samePair,``Uni04.boundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current UNI-04 axiom {dep}"

open Lean in
run_cmd
  let allowed := #[``propext,``Classical.choice,``Quot.sound]
  for name in #[``Uni04.abiPair,``Uni04.normalizeBE,``Uni04.normalTrunc,``Uni04.childIdFits] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep do
        throwError "Unexpected pure UNI-04 encoding axiom {dep}"

#print axioms Uni04.childIdentity
#print axioms Uni04.samePair
#print axioms Uni04.boundaries
