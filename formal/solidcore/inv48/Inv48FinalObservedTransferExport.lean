import Inv48FinalObservedTransferOperations
import Inv48FinalObservedTransferSimple
namespace Inv48.FinalObservedTransfer
theorem simpleRaw : type_of% (@simpleRawFunding) :=
  @simpleRawFunding
theorem operationsRaw : type_of% (@operationsRawFunding) :=
  @operationsRawFunding
#print axioms simpleRaw
#print axioms operationsRaw
#print axioms actualChildTransfer
end Inv48.FinalObservedTransfer
