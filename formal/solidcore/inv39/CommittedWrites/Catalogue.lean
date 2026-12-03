import RepCalls

open SolidCore.Solidity SolidCore.Solidity.Source
namespace Inv39.CommittedWrites
open Current

def selectorCatalogue : List Selector :=
  [.initialize, .mint, .burn] ++ transferSelectors ++ framingSelectors

theorem catalogueComplete (sel : Selector) : sel ∈ selectorCatalogue := by
  cases sel <;> decide

theorem catalogueUnique : selectorCatalogue.Nodup := by decide

/-- The modeled entries exactly cover the current checked source contract.
The native-solc binder separately checks ABI selectors and signatures. -/
theorem catalogueMatchesChecked :
    (selectorCatalogue.map selectorName).mergeSort =
      (((model.core.functions.filter fun f => !f.name.startsWith "__internal_").map
        FunctionDef.name).mergeSort) := by
  native_decide

end Inv39.CommittedWrites
