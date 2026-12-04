import Inv45Generated
open SolidCore.Solidity
namespace Inv45
/-- Result of type-checking `ZoltarQuestionData` in the imported Solidity source unit. -/
def checked := TypeCheck.CheckedInput.contract Inv45Generated.importedSourceUnit "ZoltarQuestionData"
private theorem existsChecked : checked.toOption.isSome := by native_decide
/-- Checked `ZoltarQuestionData` used to interpret its public entries and storage operations. -/
def model := checked.toOption.get existsChecked
end Inv45
