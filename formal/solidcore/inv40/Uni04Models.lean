import Inv40Generated
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Uni04
private def checked := TypeCheck.CheckedInput.contract Inv40Generated.importedSourceUnit "Zoltar"
private theorem present : checked.toOption.isSome=true := by native_decide
def model := checked.toOption.get present
end Uni04
