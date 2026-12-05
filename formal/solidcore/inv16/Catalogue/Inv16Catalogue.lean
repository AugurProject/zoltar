import Inv16CoordinatorStorage

set_option warningAsError true

namespace Inv16FreshRoot.Catalogue

-- The catalogue clauses and the shared-store example at the coordinator interface.
export Lineage (decodedCatalogue)
export Composition (sameStoreSiblings)

-- Source-level readback from represented coordinator storage.
export CoordinatorStorage (firstProposalPublic inheritedPublic firstFix)

#print axioms decodedCatalogue
#print axioms sameStoreSiblings
#print axioms firstProposalPublic
#print axioms inheritedPublic
#print axioms firstFix

end Inv16FreshRoot.Catalogue
