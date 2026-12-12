import Inv16FirstFixExecution

set_option warningAsError true

namespace Inv16FreshRoot.FirstFixExecution.Examples

open Getter QuestionMap SetterStorage
open CoordinatorStorage (childKey publicRead readRoot rootSlot)

private abbrev base := CoordinatorStorage.Layout.fixedTree
private def zero : Storage := fun _ => 0
private def yes : Lineage.Outcome := ⟨1, by decide⟩
private def question : AlreadyFixed.Universe → Word := fun _ => 42

/-- Two first fixes for the same original question at sibling roots.
The second begins at the same empty parent with the first sibling in storage. -/
private def siblings : Bool := Id.run do
  let invalidChild := childKey 0 0
  let yesChild := childKey 0 1
  let index := indexSlot base 42
  let childWord := (1 <<< 248) + 35
  let entry := writeWord (writeWord zero (rootSlot invalidChild, childWord))
    (indexCounter base, 1 <<< 192)
  let entry := writeWord entry (index, 1 <<< 200)
  let some (left, firstStore) := prepare entry State.empty 0 question Lineage.invalid
    | return false
  let some (right, secondStore) := prepare firstStore left.state 0 question yes
    | return false
  return left.cursor.writes.length == 6 && right.cursor.writes.length == 4 &&
    readRoot secondStore 0 == 0 && readRoot secondStore invalidChild == 1 &&
    readRoot secondStore yesChild == 2 &&
    publicRead secondStore 0 42 == some (Composition.publicValue none) &&
    publicRead secondStore invalidChild 42 == some (Composition.publicValue (some Lineage.invalid)) &&
    publicRead secondStore yesChild 42 == some (Composition.publicValue (some yes)) &&
    firstStore (indexCounter base) == (1 <<< 192) + 1 &&
    firstStore index == (1 <<< 200) + 1 &&
    secondStore (indexCounter base) == (1 <<< 192) + 1 &&
    secondStore index == (1 <<< 200) + 1 &&
    secondStore (rootSlot invalidChild) == childWord + (1 <<< 176)

#guard siblings

/-- Insert keys 1, 2 and 3 along one lineage. Key 2 splices at a leaf.
Key 3 descends through the resulting branch, splices and pops that parent. -/
private def rebuild : Bool := Id.run do
  let firstChild := childKey 0 0
  let secondChild := childKey firstChild 1
  let thirdChild := childKey secondChild 1
  let some (first, s₁) := prepare zero State.empty 0 question Lineage.invalid
    | return false
  let some (second, s₂) := prepare s₁ first.state firstChild (fun _ => 43) yes
    | return false
  let some (third, s₃) := prepare s₂ second.state secondChild (fun _ => 44) yes
    | return false
  return second.cursor.writes.length == 10 && third.cursor.writes.length == 14 &&
    readRoot s₃ thirdChild == 6 &&
    publicRead s₃ thirdChild 42 == some (Composition.publicValue (some Lineage.invalid)) &&
    publicRead s₃ thirdChild 43 == some (Composition.publicValue (some yes)) &&
    publicRead s₃ thirdChild 44 == some (Composition.publicValue (some yes)) &&
    publicRead s₃ secondChild 44 == some (Composition.publicValue none) &&
    (prepare s₃ third.state thirdChild question yes).isNone

#guard rebuild

private def rejectsExhaustion : Bool :=
  let full := 2 ^ 64 - 1
  let s : State := ⟨⟨full, fun _ => 0⟩, State.empty.tree⟩
  let storage := writeWord zero (indexCounter base, BitVec.ofNat 256 full)
  (prepare storage s 0 question yes).isNone

#guard rejectsExhaustion

end Inv16FreshRoot.FirstFixExecution.Examples
