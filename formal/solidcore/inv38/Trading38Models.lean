import Inv37PairGenerated
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Trading38
private def checked := TypeCheck.CheckedInput.contract Inv37PairGenerated.importedSourceUnit "TwoWayConstantProductPair"
private theorem present : checked.toOption.isSome := by native_decide
def pairModel := checked.toOption.get present
end Trading38
