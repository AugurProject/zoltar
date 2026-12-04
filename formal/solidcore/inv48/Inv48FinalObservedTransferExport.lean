import Inv48FinalObservedTransferOperations
import Inv48FinalObservedTransferSimple
namespace Inv48.FinalObservedTransfer
/-- Re-export of `simpleRawFunding` for the simple request route. -/
theorem simpleRaw : type_of% (@simpleRawFunding) :=
  @simpleRawFunding
/-- Re-export of `operationsRawFunding` for the request route with operations. -/
theorem operationsRaw : type_of% (@operationsRawFunding) :=
  @operationsRawFunding
#print axioms simpleRaw
#print axioms operationsRaw
#print axioms actualChildTransfer
end Inv48.FinalObservedTransfer
