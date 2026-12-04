import Inv44Generated
open SolidCore.Solidity
namespace Inv44
/-- Result of selecting and type-checking DeploymentStatusOracle in the imported Solidity unit. -/
def checked := TypeCheck.CheckedInput.contract Target6_0.importedSourceUnit "DeploymentStatusOracle"
private theorem present : checked.toOption.isSome := by native_decide
/-- The checked oracle whose constructor and mask getter the public-entry proofs execute. -/
def model := checked.toOption.get present
end Inv44
