import Inv51Refresh
import Inv51Stored

namespace Inv51.Storage

/-- The two words updated by a successful concrete refresh carry exactly
    the cache of the existing decoded-tree refresh. -/
theorem refresh_matches_stored (base : MappingBase) (apart : Separated base)
    (memory result : Memory) (id : Id) (entry : Entry) (left right : Stored)
    (success : refresh base memory id = some result)
    (leftHeight : (decodeNode base memory (decodeNode base memory id).links.left).links.height.toNat = left.height)
    (rightHeight : (decodeNode base memory (decodeNode base memory id).links.right).links.height.toNat = right.height)
    (leftLots : (decodeNode base memory (decodeNode base memory id).links.left).lots.subtreeLots.toNat = left.lots)
    (rightLots : (decodeNode base memory (decodeNode base memory id).links.right).lots.subtreeLots.toNat = right.lots)
    (ownLots : bidWeight base memory id = entry.2.2) :
    (decodeNode base result id).links.height.toNat = (Stored.refresh entry left right).height ∧
    (decodeNode base result id).lots.subtreeLots.toNat = (Stored.refresh entry left right).lots := by
  have ⟨height, lots, _⟩ := refresh_success base apart memory result id success
  exact ⟨by simpa only [refreshHeight, leftHeight, rightHeight, Stored.refresh, Stored.height] using height,
    by simpa only [refreshLots, leftLots, rightLots, ownLots, Stored.refresh, Stored.lots] using lots⟩

end Inv51.Storage
