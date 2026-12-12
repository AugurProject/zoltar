import Inv16TailExecution

set_option warningAsError true
set_option maxRecDepth 8192
set_option maxHeartbeats 12000000

namespace Inv16FreshRoot.TailExecution.Examples

open Getter QuestionMap PrepareHistory SetterStorage
open CoordinatorStorage (childKey publicRead readRoot replaceRoot rootSlot)

private abbrev tree := CoordinatorStorage.Layout.fixedTree
private def child := childKey 0 0
private def request : Invocation := ⟨0, 0, child, rfl⟩
private def before := SetupWrites.setup zeroStore request 20 100

/-- Execute the checked setter, then independently form the physical store.
Check the new Invalid read and the retained parent's absent read. -/
private def freshAndRetained : Bool := Id.run do
  let root := readRoot before 0
  let some out := FirstFixExecution.run before tree 42 1 State.empty root
    | return false
  let writes := SetterTrace.physicalWrites tree out
  let middle := writes.foldl writeWord before
  let childSlot := rootSlot child
  let after := writeWord middle (childSlot,
    replaceRoot (middle childSlot) (BitVec.ofNat 64 out.cursor.root))
  let addresses := writes.map Prod.fst
  return !prepared zeroStore child && prepared before child &&
    runQuestion before tree 42 257 root == some 0 &&
    out.cursor.root == 1 &&
    addresses == [indexCounter tree, indexSlot tree 42, nodeCounter tree] ++ rowSlots tree 1 &&
    decide (addresses ++ [childSlot, rootSlot 0]).Nodup &&
    addresses.all (fun slot => !(SetupWrites.setupSlots child).contains slot) &&
    (after childSlot).extractLsb' 0 184 == (middle childSlot).extractLsb' 0 184 &&
    (after childSlot).extractLsb' 248 8 == (middle childSlot).extractLsb' 248 8 &&
    prepared after child && publicRead after child 42 == some (true, 0) &&
    publicRead after 0 42 == publicRead before 0 42 && publicRead after 0 42 == some (false, 0)

private def coalescedLinks : Bool := Id.run do
  let seed : Word := 0x123456789abcdef0123456789abcdef0fedcba9876543210aabbccddeeff0123
  let row : StorageNode := ⟨7, 9, 0x12345, 0x67890, 43⟩
  let left := SetupWrites.replaceField seed 0 (BitVec.ofNat 64 row.left)
  let right := SetupWrites.replaceField left 8 (BitVec.ofNat 64 row.right)
  let links := SetupWrites.replaceField right 16 (BitVec.ofNat 16 row.bit)
  return links == replaceLinks seed row &&
    links.extractLsb' 144 112 == seed.extractLsb' 144 112

#guard coalescedLinks
#guard freshAndRetained

end Inv16FreshRoot.TailExecution.Examples
