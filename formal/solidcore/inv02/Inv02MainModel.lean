import Inv01HarnessGenerated

open SolidCore.Solidity SolidCore.Solidity.Source

namespace Inv02.Main

private def checked := TypeCheck.CheckedInput.contract Inv01HarnessGenerated.importedSourceUnit "InspectableCommitmentIndex"
private theorem present : checked.toOption.isSome = true := by native_decide

/-- Main exposes the file-scope inverse through the repository's inspection harness. -/
def model := checked.toOption.get present

end Inv02.Main
