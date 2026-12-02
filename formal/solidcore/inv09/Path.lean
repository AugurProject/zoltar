import CurrentSource

namespace Inv09

structure Vertex where
  id : Nat
  oldWeight : Nat
  newWeight : Nat

/-- Two normal evaluations of the selected retained-sum assignment. The changed
child occupies the same side in both evaluations and the sibling is unchanged. -/
structure RefreshEdge (child parent : Vertex) where
  changeLeft : Bool
  sibling : Nat
  oldWrite : Source.refreshRetained
    (if changeLeft then child.oldWeight else sibling)
    (if changeLeft then sibling else child.oldWeight) = some parent.oldWeight
  newWrite : Source.refreshRetained
    (if changeLeft then child.newWeight else sibling)
    (if changeLeft then sibling else child.newWeight) = some parent.newWeight

inductive RefreshPath (leaf : Vertex) : Vertex → Prop
  | here : RefreshPath leaf leaf
  | up {child parent : Vertex} : RefreshPath leaf child → RefreshEdge child parent → RefreshPath leaf parent

theorem RefreshPath.preserveDelta {leaf root : Vertex}
    (path : RefreshPath leaf root) (reduced : leaf.newWeight ≤ leaf.oldWeight) :
    root.newWeight + (leaf.oldWeight - leaf.newWeight) = root.oldWeight ∧
    root.oldWeight - root.newWeight = leaf.oldWeight - leaf.newWeight := by
  have invariant : root.newWeight + (leaf.oldWeight - leaf.newWeight) = root.oldWeight := by
    induction path with
    | here => omega
    | @up child parent _ edge ih =>
      have oldValue := Word.add_value edge.oldWrite
      have newValue := Word.add_value edge.newWrite
      cases h : edge.changeLeft <;> simp [h] at oldValue newValue <;> omega
  exact ⟨invariant, by omega⟩

end Inv09
