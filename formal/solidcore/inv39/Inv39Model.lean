import Inv39Generated
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Inv39
/-- Result of type-checking `ReputationToken` in the imported Solidity source unit. -/
def checked := TypeCheck.CheckedInput.contract Inv39Generated.importedSourceUnit "ReputationToken"
private theorem present : checked.toOption.isSome := by native_decide
/-- Checked `ReputationToken` used to interpret its public entries and storage operations. -/
def model := checked.toOption.get present
end Inv39
