import Rep039MintShape
import Inv39Getters
open SolidCore.Solidity.Source
namespace Rep039.Mint
open Inv39
abbrev getterKey := "__internal_totalSupply()#[]"
theorem internalGetter : ∃ fn, model.core.table.lookup? getterKey=some fn ∧ fn.params=Inv32Internal.wordBindings [] ∧
    fn.returns=Inv32Internal.wordBindings ["_ret0"] ∧ fn.body=(Getter.shape .actual).value :=
  Inv32Internal.linkedOfCheck _ _ _ _ _ (by native_decide)
end Rep039.Mint
