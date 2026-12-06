import Inv16AncestorModel

set_option warningAsError true

namespace Inv16FreshRoot

private theorem lookupFrameWithExtraFuel {before after : Store} {root : Nat} {tree : Tree}
    (frame : FreshExtension before after) (represented : Represents before root tree)
    (query fuel extra : Nat) (enough : tree.height ≤ fuel) :
    lookup after query (fuel + extra) root = lookup before query fuel root ∧
      (¬ ReachableKey before root query → lookup before query fuel root = some 0) := by
  induction represented generalizing fuel with
  | empty =>
      have emptyLookup (n : Nat) : lookup after query n 0 = some 0 := by
        cases n <;> rfl
      cases fuel <;> exact ⟨emptyLookup _, fun _ => rfl⟩
  | @leaf id key value nonzero read =>
      cases fuel with
      | zero => simp [Tree.height] at enough
      | succ fuel =>
          refine ⟨by simp [Nat.succ_add, lookup, nonzero, read, frame id _ read], ?_⟩
          intro absent
          have distinct : key ≠ query := fun equal =>
            absent (equal ▸ ReachableKey.leaf nonzero read)
          simp [lookup, nonzero, read, distinct]
  | @branch id firstKey bit left right l r nonzero _ read _ _ leftIH rightIH =>
      cases fuel with
      | zero => simp [Tree.height] at enough
      | succ fuel =>
          have bound : max l.height r.height ≤ fuel := Nat.le_of_succ_le_succ enough
          cases route : query.testBit (bit - 1) with
          | false =>
              have child := leftIH fuel (Nat.le_trans (Nat.le_max_left _ _) bound)
              exact ⟨by simpa [Nat.succ_add, lookup, nonzero, read, frame id _ read, route]
                  using child.1,
                fun absent => by
                  simpa [lookup, nonzero, read, route] using
                    child.2 (fun present => absent (.left nonzero read present))⟩
          | true =>
              have child := rightIH fuel (Nat.le_trans (Nat.le_max_right _ _) bound)
              exact ⟨by simpa [Nat.succ_add, lookup, nonzero, read, frame id _ read, route]
                  using child.1,
                fun absent => by
                  simpa [lookup, nonzero, read, route] using
                    child.2 (fun present => absent (.right nonzero read present))⟩

def ancestorNode (firstKey bit changedKey selected sibling : Nat) : Node :=
  if changedKey.testBit (bit - 1) then .branch firstKey bit sibling selected
  else .branch firstKey bit selected sibling

private theorem lookupAncestorBranch {store : Store}
    {root firstKey bit changedKey selected sibling : Nat}
    (nonzero : root ≠ 0)
    (read : store root = some (ancestorNode firstKey bit changedKey selected sibling))
    (query fuel : Nat) :
    lookup store query (fuel + 1) root =
      lookup store query fuel
        (if query.testBit (bit - 1) = changedKey.testBit (bit - 1) then selected else sibling) := by
  cases changedBit : changedKey.testBit (bit - 1) <;>
    cases queryBit : query.testBit (bit - 1) <;>
    simp [ancestorNode, lookup, nonzero, read, changedBit, queryBit]

-- The ancestor step consumes a child point-update equation at the lookup fuel
-- of the selected child. A collapsed ancestor gives that fuel slot to its sibling.
theorem lookupRebuiltAncestor {before after : Store}
    {oldParent newParent oldChild newChild sibling : Nat} {siblingTree : Tree}
    {oldFirst newFirst bit changedKey siblingKey value fuel : Nat}
    (frame : FreshExtension before after)
    (oldNonzero : oldParent ≠ 0)
    (oldRead : before oldParent = some (ancestorNode oldFirst bit changedKey oldChild sibling))
    (siblingRep : Represents before sibling siblingTree)
    (siblingPrefix : SubtreePrefix before sibling (bit - 1) siblingKey)
    (separates : siblingKey.testBit (bit - 1) ≠ changedKey.testBit (bit - 1))
    (siblingEnough : siblingTree.height ≤ fuel)
    (childUpdate : ∀ query, lookup after query fuel newChild =
      if query = changedKey then some value else lookup before query fuel oldChild)
    (rebuilt :
      (newParent ≠ 0 ∧
        after newParent = some (ancestorNode newFirst bit changedKey newChild sibling)) ∨
      (newChild = 0 ∧ newParent = sibling)) :
    (∀ query, lookup after query (fuel + 1) newParent =
      if query = changedKey then some value else lookup before query (fuel + 1) oldParent) ∧
    (∀ query, ReachableKey before sibling query →
      lookup after query (fuel + 1) newParent = lookup before query fuel sibling) := by
  have siblingRoute : ∀ query, ReachableKey before sibling query →
      query.testBit (bit - 1) ≠ changedKey.testBit (bit - 1) := by
    intro query reachable sameSide
    exact separates ((siblingPrefix query reachable _ (Nat.le_refl _)).symm.trans sameSide)
  have update : ∀ query, lookup after query (fuel + 1) newParent =
      if query = changedKey then some value else lookup before query (fuel + 1) oldParent := by
    intro query
    rw [lookupAncestorBranch oldNonzero oldRead]
    by_cases sameSide : query.testBit (bit - 1) = changedKey.testBit (bit - 1)
    · rw [ite_eq_left sameSide]
      rcases rebuilt with ⟨nonzero, read⟩ | ⟨childZero, parentSibling⟩
      · rw [lookupAncestorBranch nonzero read, ite_eq_left sameSide]
        exact childUpdate query
      · rw [← childUpdate query, childZero, parentSibling]
        have oldMiss := (lookupFrameWithExtraFuel frame siblingRep query fuel 1 siblingEnough).2
          (fun reachable => siblingRoute query reachable sameSide)
        rw [(lookupFrameWithExtraFuel frame siblingRep query fuel 1 siblingEnough).1, oldMiss]
        cases fuel <;> rfl
    · have unchanged : query ≠ changedKey := fun equal => sameSide (equal ▸ rfl)
      rw [ite_eq_right sameSide, ite_eq_right unchanged]
      rcases rebuilt with ⟨nonzero, read⟩ | ⟨_, parentSibling⟩
      · rw [lookupAncestorBranch nonzero read, ite_eq_right sameSide]
        exact lookupFrameWithExtraFuel frame siblingRep query fuel 0 siblingEnough |>.1
      · rw [parentSibling]
        exact lookupFrameWithExtraFuel frame siblingRep query fuel 1 siblingEnough |>.1
  refine ⟨update, ?_⟩
  intro query reachable
  have otherSide := siblingRoute query reachable
  have unchanged : query ≠ changedKey := fun equal => otherSide (equal ▸ rfl)
  rw [update, ite_eq_right unchanged, lookupAncestorBranch oldNonzero oldRead, ite_eq_right otherSide]

def rebuildAncestor (state : DecodedStore) (bit changedKey child sibling : Nat) :
    Option (Nat × DecodedStore) :=
  if changedKey.testBit (bit - 1) then joinUpdate state sibling child
  else joinUpdate state child sibling

private theorem joinBitOfSplit {leftKey rightKey bit : Nat} (positive : 0 < bit)
    (separates : leftKey.testBit (bit - 1) ≠ rightKey.testBit (bit - 1))
    (above : SharesPrefix bit leftKey rightKey) :
    (leftKey ^^^ rightKey).log2 + 1 = bit := by
  let difference := leftKey ^^^ rightKey
  have splitSet : difference.testBit (bit - 1) = true := by
    change (leftKey ^^^ rightKey).testBit (bit - 1) = true
    rw [Nat.testBit_xor]
    cases left : leftKey.testBit (bit - 1) <;>
      cases right : rightKey.testBit (bit - 1) <;> simp_all
  have nonzero : difference ≠ 0 := by
    intro zero
    simp [zero] at splitSet
  have lower : bit - 1 ≤ difference.log2 := by
    apply Nat.le_of_not_gt
    intro greater
    rw [Nat.testBit_lt_two_pow ((Nat.log2_lt nonzero).1 greater)] at splitSet
    contradiction
  have upper : difference.log2 < bit := by
    apply Nat.lt_of_not_ge
    intro bound
    have highest := Nat.testBit_log2 nonzero
    change (leftKey ^^^ rightKey).testBit difference.log2 = true at highest
    simp [Nat.testBit_xor, above _ bound] at highest
  change difference.log2 + 1 = bit
  omega

private theorem joinBranchAtBit {middle after : DecodedStore} {left right root bit : Nat}
    (leftNonzero : left ≠ 0) (rightNonzero : right ≠ 0)
    (positive : 0 < bit) (encodable : bit < 2 ^ 16)
    (split : ((middle.nodes left).key ^^^ (middle.nodes right).key).log2 + 1 = bit)
    (success : joinUpdate middle left right = some (root, after)) :
    FreshExtension (allocatedPrefix middle) (allocatedPrefix after) ∧
      root ≠ 0 ∧
      allocatedPrefix after root = some (.branch (middle.nodes left).key bit left right) := by
  simp only [joinUpdate, ite_eq_right leftNonzero, ite_eq_right rightNonzero, split,
    Nat.mod_eq_of_lt encodable] at success
  by_cases inRange : middle.lastId + 1 < 2 ^ 64
  · simp [allocate, checkedIncrement, inRange] at success
    obtain ⟨rfl, rfl⟩ := success
    refine ⟨?_, by omega, by simp [allocatedPrefix, StorageNode.decode, Nat.ne_of_gt positive]⟩
    intro id node read
    by_cases allocated : 0 < id ∧ id ≤ middle.lastId
    · have retained : 0 < id ∧ id ≤ middle.lastId + 1 :=
        ⟨allocated.1, Nat.le_succ_of_le allocated.2⟩
      have different : id ≠ middle.lastId + 1 := Nat.ne_of_lt (Nat.lt_succ_of_le allocated.2)
      simpa [allocatedPrefix, retained, different] using
        (show some (middle.nodes id).decode = some node from by
          simpa [allocatedPrefix, allocated] using read)
    · simp [allocatedPrefix, allocated] at read
  · simp [allocate, checkedIncrement, inRange] at success

-- The two row keys must still disagree at the old split and agree above it
-- whenever the rebuilt parent allocates. The sibling subtree must route
-- its old keys to the opposite side of the changed key.
theorem lookupAfterRebuildAncestor {before middle after : DecodedStore}
    {oldParent newParent oldChild newChild sibling : Nat} {siblingTree childTree : Tree}
    {oldFirst bit changedKey siblingKey value fuel : Nat}
    (frame : FreshExtension (allocatedPrefix before) (allocatedPrefix middle))
    (oldNonzero : oldParent ≠ 0)
    (oldRead : allocatedPrefix before oldParent =
      some (ancestorNode oldFirst bit changedKey oldChild sibling))
    (positive : 0 < bit) (encodable : bit < 2 ^ 16)
    (siblingNonzero : sibling ≠ 0)
    (siblingRep : Represents (allocatedPrefix before) sibling siblingTree)
    (siblingPrefix : SubtreePrefix (allocatedPrefix before) sibling (bit - 1) siblingKey)
    (separates : siblingKey.testBit (bit - 1) ≠ changedKey.testBit (bit - 1))
    (siblingEnough : siblingTree.height ≤ fuel)
    (childRep : Represents (allocatedPrefix middle) newChild childTree)
    (childEnough : childTree.height ≤ fuel)
    (childUpdate : ∀ query, lookup (allocatedPrefix middle) query fuel newChild =
      if query = changedKey then some value else lookup (allocatedPrefix before) query fuel oldChild)
    (rowSplit : newChild ≠ 0 →
      (middle.nodes sibling).key.testBit (bit - 1) ≠
        (middle.nodes newChild).key.testBit (bit - 1) ∧
      SharesPrefix bit (middle.nodes sibling).key (middle.nodes newChild).key)
    (success : rebuildAncestor middle bit changedKey newChild sibling = some (newParent, after)) :
    (∀ query, lookup (allocatedPrefix after) query (fuel + 1) newParent =
      if query = changedKey then some value
      else lookup (allocatedPrefix before) query (fuel + 1) oldParent) ∧
    (∀ query, ReachableKey (allocatedPrefix before) sibling query →
      lookup (allocatedPrefix after) query (fuel + 1) newParent =
        lookup (allocatedPrefix before) query fuel sibling) := by
  have finish (newFirst : Nat)
      (joinFrame : FreshExtension (allocatedPrefix middle) (allocatedPrefix after))
      (rebuilt : (newParent ≠ 0 ∧ allocatedPrefix after newParent =
          some (ancestorNode newFirst bit changedKey newChild sibling)) ∨
        (newChild = 0 ∧ newParent = sibling)) :=
    lookupRebuiltAncestor (fun id node read => joinFrame id node (frame id node read))
      oldNonzero oldRead siblingRep siblingPrefix separates siblingEnough
      (fun query =>
        (lookupFrameWithExtraFuel joinFrame childRep query fuel 0 childEnough).1.trans
          (childUpdate query)) rebuilt
  by_cases childZero : newChild = 0
  · have collapsed : sibling = newParent ∧ middle = after := by
      cases route : changedKey.testBit (bit - 1) <;>
        simpa [rebuildAncestor, route, childZero, joinUpdate, siblingNonzero] using success
    obtain ⟨rfl, rfl⟩ := collapsed
    exact finish 0 (fun _ _ read => read) (Or.inr ⟨childZero, rfl⟩)
  · obtain ⟨different, above⟩ := rowSplit childZero
    cases route : changedKey.testBit (bit - 1) with
    | false =>
        have reversePrefix : SharesPrefix bit (middle.nodes newChild).key
            (middle.nodes sibling).key := fun i bound => (above i bound).symm
        have split := joinBitOfSplit positive (Ne.symm different) reversePrefix
        have joined := joinBranchAtBit childZero siblingNonzero positive encodable split
          (by simpa [rebuildAncestor, route] using success)
        exact finish (middle.nodes newChild).key joined.1
          (Or.inl ⟨joined.2.1, by simpa [ancestorNode, route] using joined.2.2⟩)
    | true =>
        have split := joinBitOfSplit positive different above
        have joined := joinBranchAtBit siblingNonzero childZero positive encodable split
          (by simpa [rebuildAncestor, route] using success)
        exact finish (middle.nodes sibling).key joined.1
          (Or.inl ⟨joined.2.1, by simpa [ancestorNode, route] using joined.2.2⟩)

#print axioms lookupRebuiltAncestor
#print axioms lookupAfterRebuildAncestor

end Inv16FreshRoot
