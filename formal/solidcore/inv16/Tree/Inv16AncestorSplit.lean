import Inv16Ancestor

set_option warningAsError true

namespace Inv16FreshRoot

private theorem reachableOfNonzeroLookup {store : Store} {query value root fuel : Nat}
    (nonzero : value ≠ 0) (hit : lookup store query fuel root = some value) :
    ReachableKey store root query := by
  induction fuel generalizing root with
  | zero =>
      by_cases empty : root = 0 <;> simp [lookup, empty, nonzero.symm] at hit
  | succ fuel ih =>
      by_cases empty : root = 0
      · simp [lookup, empty, nonzero.symm] at hit
      cases read : store root with
      | none => simp [lookup, empty, read] at hit
      | some node =>
          cases node with
          | leaf key storedValue =>
              by_cases equal : key = query
              · subst key
                exact .leaf empty read
              · simp [lookup, empty, read, equal, nonzero.symm] at hit
          | branch firstKey bit left right =>
              cases route : query.testBit (bit - 1) with
              | false =>
                  exact .left empty read (ih (by simpa [lookup, empty, read, route] using hit))
              | true =>
                  exact .right empty read (ih (by simpa [lookup, empty, read, route] using hit))

private theorem framePreservesKey {before middle : DecodedStore} {root query : Nat}
    (frame : FreshExtension (allocatedPrefix before) (allocatedPrefix middle))
    (reachable : ReachableKey (allocatedPrefix before) root query) :
    (middle.nodes root).key = (before.nodes root).key := by
  have existsRead : ∃ node, allocatedPrefix before root = some node := by
    cases reachable with
    | leaf _ read => exact ⟨_, read⟩
    | left _ read _ => exact ⟨_, read⟩
    | right _ read _ => exact ⟨_, read⟩
  obtain ⟨node, read⟩ := existsRead
  have decodeOfRead (state : DecodedStore) (found : allocatedPrefix state root = some node) :
      (state.nodes root).decode = node := by
    by_cases live : 0 < root ∧ root ≤ state.lastId
    · simpa [allocatedPrefix, live] using found
    · simp [allocatedPrefix, live] at found
  let nodeKey : Node → Nat
    | .leaf key _ => key
    | .branch key _ _ _ => key
  have keyOfDecode (row : StorageNode) : nodeKey row.decode = row.key := by
    by_cases leaf : row.bit = 0 <;> simp [StorageNode.decode, leaf, nodeKey]
  rw [← keyOfDecode (middle.nodes root), ← keyOfDecode (before.nodes root),
    decodeOfRead middle (frame _ _ read), decodeOfRead before read]

private theorem prefixOfDescent {firstKey changedKey bit : Nat}
    (descended : (firstKey ^^^ changedKey) = 0 ∨ (firstKey ^^^ changedKey).log2 < bit) :
    SharesPrefix bit firstKey changedKey := by
  intro i above
  have equalBits : (firstKey ^^^ changedKey).testBit i = false := by
    rcases descended with zero | below
    · simp [zero]
    by_cases zero : (firstKey ^^^ changedKey) = 0
    · simp [zero]
    exact Nat.testBit_lt_two_pow ((Nat.log2_lt zero).1 (Nat.lt_of_lt_of_le below above))
  rw [Nat.testBit_xor] at equalBits
  cases h₁ : firstKey.testBit i <;> cases h₂ : changedKey.testBit i <;> simp_all

-- The old sibling representative witnesses the parent's prefix. The inserted
-- key witnesses the new child's prefix at and above the old split.
theorem rowSplitOfNonzeroInsertion {before middle : DecodedStore}
    {oldParent oldChild newChild sibling oldFirst bit changedKey value fuel : Nat}
    (frame : FreshExtension (allocatedPrefix before) (allocatedPrefix middle))
    (oldNonzero : oldParent ≠ 0)
    (oldRead : allocatedPrefix before oldParent =
      some (ancestorNode oldFirst bit changedKey oldChild sibling))
    (parentPrefix : SubtreePrefix (allocatedPrefix before) oldParent bit oldFirst)
    (descended : (oldFirst ^^^ changedKey) = 0 ∨ (oldFirst ^^^ changedKey).log2 < bit)
    (siblingWitness : ReachableKey (allocatedPrefix before) sibling (before.nodes sibling).key)
    (siblingOpposite :
      (before.nodes sibling).key.testBit (bit - 1) ≠ changedKey.testBit (bit - 1))
    (childPrefix : SubtreePrefix (allocatedPrefix middle) newChild
      (middle.nodes newChild).bit (middle.nodes newChild).key)
    (childBelow : (middle.nodes newChild).bit < bit)
    (nonzeroValue : value ≠ 0)
    (childHit : lookup (allocatedPrefix middle) changedKey fuel newChild = some value) :
    (middle.nodes sibling).key.testBit (bit - 1) ≠
      (middle.nodes newChild).key.testBit (bit - 1) ∧
    SharesPrefix bit (middle.nodes sibling).key (middle.nodes newChild).key := by
  have siblingAtParent : ReachableKey (allocatedPrefix before) oldParent (before.nodes sibling).key := by
    cases route : changedKey.testBit (bit - 1)
    · exact .right oldNonzero (by simpa [ancestorNode, route] using oldRead) siblingWitness
    · exact .left oldNonzero (by simpa [ancestorNode, route] using oldRead) siblingWitness
  have siblingAbove := parentPrefix _ siblingAtParent
  have changedAbove := prefixOfDescent descended
  have childMatches := childPrefix _ (reachableOfNonzeroLookup nonzeroValue childHit)
  rw [framePreservesKey frame siblingWitness]
  refine ⟨?_, ?_⟩
  · rw [← childMatches (bit - 1) (by omega)]
    exact siblingOpposite
  · intro i above
    exact (childMatches i (by omega)).symm.trans
      ((changedAbove i above).trans (siblingAbove i above).symm)

theorem lookupAfterNonzeroInsertionRebuildAncestor {before middle after : DecodedStore}
    {oldParent newParent oldChild newChild sibling : Nat} {siblingTree childTree : Tree}
    {oldFirst bit changedKey value fuel : Nat}
    (frame : FreshExtension (allocatedPrefix before) (allocatedPrefix middle))
    (oldNonzero : oldParent ≠ 0)
    (oldRead : allocatedPrefix before oldParent =
      some (ancestorNode oldFirst bit changedKey oldChild sibling))
    (positive : 0 < bit) (encodable : bit < 2 ^ 16)
    (parentPrefix : SubtreePrefix (allocatedPrefix before) oldParent bit oldFirst)
    (descended : (oldFirst ^^^ changedKey) = 0 ∨ (oldFirst ^^^ changedKey).log2 < bit)
    (siblingNonzero : sibling ≠ 0)
    (siblingRep : Represents (allocatedPrefix before) sibling siblingTree)
    (siblingWitness : ReachableKey (allocatedPrefix before) sibling (before.nodes sibling).key)
    (siblingPrefix : SubtreePrefix (allocatedPrefix before) sibling (bit - 1)
      (before.nodes sibling).key)
    (siblingOpposite :
      (before.nodes sibling).key.testBit (bit - 1) ≠ changedKey.testBit (bit - 1))
    (siblingEnough : siblingTree.height ≤ fuel)
    (childRep : Represents (allocatedPrefix middle) newChild childTree)
    (childEnough : childTree.height ≤ fuel)
    (childPrefix : SubtreePrefix (allocatedPrefix middle) newChild
      (middle.nodes newChild).bit (middle.nodes newChild).key)
    (childBelow : (middle.nodes newChild).bit < bit)
    (nonzeroValue : value ≠ 0)
    (childUpdate : ∀ query, lookup (allocatedPrefix middle) query fuel newChild =
      if query = changedKey then some value else lookup (allocatedPrefix before) query fuel oldChild)
    (success : rebuildAncestor middle bit changedKey newChild sibling = some (newParent, after)) :
    (∀ query, lookup (allocatedPrefix after) query (fuel + 1) newParent =
      if query = changedKey then some value
      else lookup (allocatedPrefix before) query (fuel + 1) oldParent) ∧
    (∀ query, ReachableKey (allocatedPrefix before) sibling query →
      lookup (allocatedPrefix after) query (fuel + 1) newParent =
        lookup (allocatedPrefix before) query fuel sibling) := by
  have hit : lookup (allocatedPrefix middle) changedKey fuel newChild = some value := by
    simpa using childUpdate changedKey
  have rowSplit := rowSplitOfNonzeroInsertion frame oldNonzero oldRead parentPrefix descended
    siblingWitness siblingOpposite childPrefix childBelow nonzeroValue hit
  exact lookupAfterRebuildAncestor frame oldNonzero oldRead positive encodable siblingNonzero
    siblingRep siblingPrefix siblingOpposite siblingEnough childRep childEnough childUpdate
    (fun _ => rowSplit) success

#print axioms rowSplitOfNonzeroInsertion
#print axioms lookupAfterNonzeroInsertionRebuildAncestor

end Inv16FreshRoot
