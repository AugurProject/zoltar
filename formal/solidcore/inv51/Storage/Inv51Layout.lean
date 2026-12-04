namespace Inv51.Storage

/-- Location of a packed struct member relative to the struct base slot. -/
structure Field where
  /-- Word offset from the struct base slot. -/
  slot : Nat
  /-- Bit offset of the member within that word. -/
  offset : Nat
  /-- Bit width of the member. -/
  width : Nat

/-- Declared storage slot of the `bids` mapping. -/
def bidsSlot : Nat := 15
/-- Declared storage slot of the `nodes` mapping. -/
def nodesSlot : Nat := 17

-- Relative word slot, bit offset, bit width from solc storageLayout.
/-- `Node.left`, the uint96 left child ID. -/
def nodeLeft : Field := ⟨0, 0, 96⟩
/-- `Node.right`, the uint96 right child ID. -/
def nodeRight : Field := ⟨0, 96, 96⟩
/-- `Node.height`, the uint8 cached height. -/
def nodeHeight : Field := ⟨0, 192, 8⟩
/-- `Node.subtreeLots`, the uint128 cached subtree lots. -/
def nodeSubtreeLots : Field := ⟨1, 0, 128⟩
/-- `Node.removedLots`, a uint128 counter outside the tree projection. -/
def nodeRemovedLots : Field := ⟨1, 128, 128⟩
/-- `Node.pendingAttoEth`, a uint128 fee amount outside the tree projection. -/
def nodePendingAttoEth : Field := ⟨2, 0, 128⟩
/-- `Node.ownedAttoEth`, a uint128 fee amount outside the tree projection. -/
def nodeOwnedAttoEth : Field := ⟨2, 128, 128⟩

/-- The uint256 lots word of a bid. -/
def bidLots : Field := ⟨1, 0, 256⟩

end Inv51.Storage
