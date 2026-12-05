import Init

set_option warningAsError true

namespace Inv16FreshRoot

-- Naturals stand for the decoded unsigned words of the Solidity store.
inductive Node where
  | leaf (key value : Nat)
  | branch (firstKey bit left right : Nat)

abbrev Store := Nat → Option Node

-- An allocated entry retains its entire node. Previously unallocated IDs
-- may receive arbitrary nodes.
def FreshExtension (before after : Store) : Prop :=
  ∀ id node, before id = some node → after id = some node

inductive Tree where
  | empty
  | leaf
  | branch (left right : Tree)

def Tree.height : Tree → Nat
  | .empty => 0
  | .leaf => 1
  | .branch left right => max left.height right.height + 1

-- A finite derivation covers every child of every reachable branch.
inductive Represents (store : Store) : Nat → Tree → Prop where
  | empty : Represents store 0 .empty
  | leaf {id key value : Nat} :
      id ≠ 0 → store id = some (.leaf key value) → Represents store id .leaf
  | branch {id firstKey bit left right : Nat} {l r : Tree} :
      id ≠ 0 → 0 < bit → store id = some (.branch firstKey bit left right) →
      Represents store left l → Represents store right r →
      Represents store id (.branch l r)

-- Some 0 is Solidity's ordinary missing-key result. None is a model
-- failure (exhausted fuel or a nonzero ID without an allocated node).
def lookup (store : Store) (key : Nat) : Nat → Nat → Option Nat
  | 0, root => if root = 0 then some 0 else none
  | fuel + 1, root =>
      if root = 0 then some 0 else
        match store root with
        | none => none
        | some (.leaf leafKey value) => some (if leafKey = key then value else 0)
        | some (.branch _ bit left right) =>
            lookup store key fuel (if key.testBit (bit - 1) then right else left)

-- These constructors follow either child without consulting the lookup bits.
inductive ReachableKey (store : Store) : Nat → Nat → Prop where
  | leaf {id key value : Nat} :
      id ≠ 0 → store id = some (.leaf key value) → ReachableKey store id key
  | left {id firstKey bit left right key : Nat} :
      id ≠ 0 → store id = some (.branch firstKey bit left right) →
      ReachableKey store left key → ReachableKey store id key
  | right {id firstKey bit left right key : Nat} :
      id ≠ 0 → store id = some (.branch firstKey bit left right) →
      ReachableKey store right key → ReachableKey store id key

-- cutoff is zero-based. The prefix includes cutoff itself.
def SharesPrefix (cutoff representative key : Nat) : Prop :=
  ∀ i, cutoff ≤ i → key.testBit i = representative.testBit i

def SubtreePrefix (store : Store) (root cutoff representative : Nat) : Prop :=
  ∀ key, ReachableKey store root key → SharesPrefix cutoff representative key

structure StorageNode where
  key : Nat
  value : Nat
  left : Nat
  right : Nat
  bit : Nat

def StorageNode.decode (row : StorageNode) : Node :=
  if row.bit = 0 then .leaf row.key row.value
  else .branch row.key row.bit row.left row.right

structure DecodedStore where
  lastId : Nat
  nodes : Nat → StorageNode

def allocatedPrefix (state : DecodedStore) : Store :=
  fun id => if 0 < id ∧ id ≤ state.lastId then some (state.nodes id).decode else none

def checkedIncrement (lastId : Nat) : Option Nat :=
  if lastId + 1 < 2 ^ 64 then some (lastId + 1) else none

-- None models the overflow path. The returned state is the state after
-- both the successful prefix increment and the assignment to nodes[id].
def allocate (state : DecodedStore) (row : StorageNode) :
    Option (Nat × DecodedStore) := do
  let id ← checkedIncrement state.lastId
  return (id, ⟨id, fun other => if other = id then row else state.nodes other⟩)

def leafUpdate (state : DecodedStore) (key value : Nat) :
    Option (Nat × DecodedStore) :=
  allocate state ⟨key, value, 0, 0, 0⟩

def joinUpdate (state : DecodedStore) (left right : Nat) :
    Option (Nat × DecodedStore) :=
  if left = 0 then some (right, state)
  else if right = 0 then some (left, state)
  else
    let firstKey := (state.nodes left).key
    let bit := (Nat.log2 (firstKey ^^^ (state.nodes right).key) + 1) % (2 ^ 16)
    allocate state ⟨firstKey, 0, left, right, bit⟩


end Inv16FreshRoot
