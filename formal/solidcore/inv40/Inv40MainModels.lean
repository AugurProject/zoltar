import Inv40Generated
import Inv40UtilsGenerated

set_option autoImplicit false

open SolidCore.Solidity SolidCore.Solidity.Source

namespace Inv40.Main

private def checked := TypeCheck.CheckedInput.contract Inv40Generated.importedSourceUnit "Zoltar"
private theorem present : checked.toOption.isSome = true := by native_decide

def model := checked.toOption.get present

private def checkedUtils := TypeCheck.CheckedInput.contract Inv40UtilsGenerated.importedSourceUnit "SecurityPoolUtils"
private theorem utilsPresent : checkedUtils.toOption.isSome = true := by native_decide

def utils := checkedUtils.toOption.get utilsPresent

end Inv40.Main
