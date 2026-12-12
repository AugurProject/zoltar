import Uni03ForkAccountingRun
open SolidCore.Solidity.Source Inv32Shapes
namespace Uni03
private def eventShape : Pattern (Option EventDecl) where
  value := some forkEvent
  test
    | some ⟨"UniverseForked",3,some 110146660401729652538315625782618524439896614522744838569081371189528125245088,
        [⟨.address,true⟩,⟨.uint256,true⟩,⟨.uint256,true⟩,⟨.uint256,false⟩,⟨.uint256,false⟩,⟨.uint256,false⟩,⟨.uint256,false⟩]⟩ => true
    | _ => false
  sound s h := by split at h <;> simp_all [forkEvent,forkFields,forkTopic]
theorem eventRegistered : model.core.context.eventDecl? "UniverseForked"=some forkEvent :=
  eventShape.sound _ (by native_decide)

theorem currentEvent (c : Context) (decls : c.eventDecls=model.core.context.eventDecls) :
    c.eventDecl? "UniverseForked"=some forkEvent := by
  change c.eventDecls.find? _=_
  rw [decls]
  exact eventRegistered

#print axioms eventRegistered
end Uni03
