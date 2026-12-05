import Proof

namespace ChildFunding
open Inv46

private def parent : Cursor :=
  ⟨⟨1, fun _ => 199, fun _ => 131200000000,
    fun id => if id = 1 then 200000000 else 0, fun _ => ⟨3, 2⟩⟩, 1⟩

private theorem parentFresh : UntouchedCarry parent.store := by
  intro id beyond
  change 1 < id at beyond
  simp [parent, show id ≠ 1 by omega]

private def partialChild := parent.child 100 98
private def zeroGrandchild := partialChild.child 0 0
private def below := zeroGrandchild.donate 198
private def equal := below.repair

example : parent.store.carry parent.id = 200000000 ∧
    cashFunded parent.store parent.id ∧ requiredCash parent.store parent.id = 197 := by
  decide

example : partialChild.store.target partialChild.id = ⟨199000000000, 131200000000⟩ := rfl
example : zeroGrandchild.store.target zeroGrandchild.id = partialChild.store.target partialChild.id := rfl
example : zeroGrandchild.store.carry zeroGrandchild.id = 0 := rfl

private theorem execution : Execution partialChild [zeroGrandchild, below, equal] := by
  exact .next (.child _ 0 0 (by decide)) <|
    .next (.donate _ 198 (by decide)) <|
    .next (.repair _ 1 (by decide) (by decide)) (.stop _)

example : ∀ cursor ∈ [partialChild, zeroGrandchild, below, equal],
    Reads 131200000000 199 cursor :=
  snapshot_prefixes parentFresh (by decide) (by decide) (by decide) execution

example : runoff below.store below.id ∧ cashFunded equal.store equal.id := by decide

end ChildFunding
