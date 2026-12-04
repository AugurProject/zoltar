import Inv12Generated
open SolidCore.Solidity
namespace Inv12
/-- Result of type-checking `SecurityPoolForkCoordinator` in the imported Solidity source unit. -/
def checked := TypeCheck.CheckedInput.contract Target57_4.importedSourceUnit "SecurityPoolForkCoordinator"
private theorem present : checked.toOption.isSome := by native_decide
/-- Checked `SecurityPoolForkCoordinator` used to interpret its public entries and storage operations. -/
def model := checked.toOption.get present
end Inv12
