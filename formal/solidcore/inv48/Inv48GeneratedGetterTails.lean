import Inv48MinimaTableBindings
import Inv48MinimaTail
namespace Inv48.Minima
private abbrev bindings := TableCheck.generatedLinks
theorem generatedCollateralTail :
    type_of% (collateralTailRun Inv48.Source.model.core.table bindings.2.2.1 bindings.2.2.2) :=
  collateralTailRun Inv48.Source.model.core.table bindings.2.2.1 bindings.2.2.2
theorem generatedRepTail : type_of% (repTailRun Inv48.Source.model.core.table bindings.2.2.1 bindings.2.2.2) :=
  repTailRun Inv48.Source.model.core.table bindings.2.2.1 bindings.2.2.2
#print axioms generatedCollateralTail
#print axioms generatedRepTail
end Inv48.Minima
