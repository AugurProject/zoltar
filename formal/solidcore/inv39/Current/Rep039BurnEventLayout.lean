import Rep039BurnShape
open SolidCore.Solidity.Source Inv32Shapes
namespace Rep039.Burn

def eventFields : List EventField := [⟨.address,true⟩,⟨.uint256,false⟩,⟨.uint256,false⟩]
def eventTopic : Nat := 33289816841466873346971191579335163723668269053023289302591772033105017387818
def eventDecl : EventDecl := ⟨"Burn",1,some eventTopic,eventFields⟩
private def eventShape : Pattern (Option EventDecl) where
  value := some eventDecl
  test | some ⟨"Burn",1,some 33289816841466873346971191579335163723668269053023289302591772033105017387818,
      [⟨.address,true⟩,⟨.uint256,false⟩,⟨.uint256,false⟩]⟩ => true | _ => false
  sound s h := by split at h <;> simp_all [eventDecl,eventTopic,eventFields]
theorem eventRegistered : model.core.context.eventDecl? "Burn"=some eventDecl := eventShape.sound _ (by native_decide)
theorem currentEvent (c : Context) (events : c.eventDecls=model.core.context.eventDecls) :
    c.eventDecl? "Burn"=some eventDecl := by
  change c.eventDecls.find? _=_
  rw [events]
  exact eventRegistered

#print axioms eventRegistered
end Rep039.Burn
