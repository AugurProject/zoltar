import Inv48MinimaTableBindings
import Inv48MinimaTail
namespace Inv48.Minima
private abbrev bindings := TableCheck.generatedLinks
/-- `collateralTailRun` specialized to the model's function table and its certified `Math.ceilDiv` and `SafeCast.toUint` links. -/
theorem generatedCollateralTail :
    type_of% (collateralTailRun Inv48.Source.model.core.table bindings.2.2.1 bindings.2.2.2) :=
  collateralTailRun Inv48.Source.model.core.table bindings.2.2.1 bindings.2.2.2
/-- `repTailRun` specialized to the model's function table and its certified `Math.ceilDiv` and `SafeCast.toUint` links. -/
theorem generatedRepTail : type_of% (repTailRun Inv48.Source.model.core.table bindings.2.2.1 bindings.2.2.2) :=
  repTailRun Inv48.Source.model.core.table bindings.2.2.1 bindings.2.2.2
#print axioms generatedCollateralTail
#print axioms generatedRepTail
end Inv48.Minima
