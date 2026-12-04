import Inv08Generated
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Inv08
/-- Result of type-checking `SecurityPoolCapitalFeeStreams` in the imported Solidity source unit. -/
def checked := TypeCheck.CheckedInput.contract Inv08Generated.importedSourceUnit "SecurityPoolCapitalFeeStreams"
private theorem present : checked.toOption.isSome := by native_decide
/-- Checked `SecurityPoolCapitalFeeStreams` used to interpret its public entries and storage operations. -/
def model := checked.toOption.get present
end Inv08
