namespace Inv51.Storage

structure Field where
  slot : Nat
  offset : Nat
  width : Nat

def bidsSlot : Nat := 15
def nodesSlot : Nat := 17

-- Relative word slot, bit offset, bit width from solc storageLayout.
def nodeLeft : Field := ⟨0, 0, 96⟩
def nodeRight : Field := ⟨0, 96, 96⟩
def nodeHeight : Field := ⟨0, 192, 8⟩
def nodeSubtreeLots : Field := ⟨1, 0, 128⟩
def nodeRemovedLots : Field := ⟨1, 128, 128⟩
def nodePendingAttoEth : Field := ⟨2, 0, 128⟩
def nodeOwnedAttoEth : Field := ⟨2, 128, 128⟩

def bidLots : Field := ⟨1, 0, 256⟩

end Inv51.Storage
