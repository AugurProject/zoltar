import PrefixIteration
import PrefixShapes

set_option autoImplicit false
set_option maxRecDepth 8192
set_option maxHeartbeats 1500000

namespace Inv54.PrefixExecution

open SolidCore.Solidity hiding Word Expr Stmt Ty
open SolidCore.Solidity.Source hiding Word
open Inv54.BidPrefix Inv54.QuoteRead Inv51.Storage

private def prefixShape : Shape (Option InternalFunction) :=
  checked_shape% (some prefixFunction)

private def beforeShape : Shape (Option InternalFunction) :=
  checked_shape% (some beforeFunction)

private def rootShape : Shape (Option StorageField) :=
  checked_shape% (some rootMetadata)

private def nodesShape : Shape (Option StorageField) :=
  checked_shape% (some nodesMetadata)

private def bidsShape : Shape (Option StorageField) :=
  checked_shape% (some bidsMetadata)

private theorem checked_present : checked.toOption.isSome = true := by native_decide

def checkedPrefixModel : TypeCheck.CheckedContract := checked.toOption.get checked_present

/-- The closed checks run the pinned typechecker and structural recognizers.
The recognizer soundness lemmas convert their results to interpreter equalities. -/
theorem checked_binding : CheckedBinding checkedPrefixModel := by
  refine ⟨?_, prefixShape.sound _ ?_, beforeShape.sound _ ?_,
    rootShape.sound _ ?_, nodesShape.sound _ ?_, bidsShape.sound _ ?_⟩
  · exact (Option.some_get checked_present).symm
  all_goals native_decide

theorem prefixBridge_of_represents {state : State} {book : Inv51.Auction}
    (reachable : Inv51.Reachable book)
    (represented : Represents mappingBase (stateMemory state)
      (rootId (stateMemory state)) book.root.erase)
    (bid : Inv51.Entry) (member : bid ∈ book.root.erase.entries) (target : Id)
    (key : target.toNat = bid.1) (fuel : Nat) (enough : 149 ≤ fuel) :
    PrefixBridge fuel state (QuoteCut.fullId target) :=
  prefixBridge_of_iterations checked_binding
    (iterationSteps_of_metadata _ _ state checked_binding.before checked_binding.nodes checked_binding.bids)
    reachable represented bid member target key fuel enough

end Inv54.PrefixExecution

#print axioms Inv54.PrefixExecution.checked_binding
#print axioms Inv54.PrefixExecution.prefixBridge_of_represents
