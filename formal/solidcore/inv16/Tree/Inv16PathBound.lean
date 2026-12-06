import Inv16PathComposition

set_option warningAsError true

namespace Inv16FreshRoot

-- The ceiling is inclusive. After a push, the next bit must be strictly smaller.
inductive DescendingPath (bitOf : Nat → Nat) : Nat → List Nat → Prop where
  | empty {ceiling : Nat} : DescendingPath bitOf ceiling []
  | push {ceiling parent : Nat} {tail : List Nat} :
      0 < bitOf parent → bitOf parent ≤ ceiling →
      DescendingPath bitOf (bitOf parent - 1) tail →
      DescendingPath bitOf ceiling (parent :: tail)

theorem DescendingPath.length_le {bitOf : Nat → Nat} {ceiling : Nat} {path : List Nat}
    (ordered : DescendingPath bitOf ceiling path) : path.length ≤ ceiling := by
  induction ordered with
  | empty => simp
  | push positive bounded _ ih =>
    simp only [List.length_cons]
    omega

-- Refine Represents with a bit ceiling at each subtree.
inductive RepresentsBelow (s : DecodedStore) : Nat → Nat → Tree → Prop where
  | empty {ceiling : Nat} : RepresentsBelow s ceiling 0 .empty
  | leaf {ceiling id key value : Nat} :
      allocatedPrefix s id = some (.leaf key value) → RepresentsBelow s ceiling id .leaf
  | branch {ceiling id firstKey bit left right : Nat} {l r : Tree} :
      0 < bit → bit ≤ ceiling →
      allocatedPrefix s id = some (.branch firstKey bit left right) →
      RepresentsBelow s (bit - 1) left l → RepresentsBelow s (bit - 1) right r →
      RepresentsBelow s ceiling id (.branch l r)

private theorem descentRowDecode {s : DecodedStore} {id : Nat} {node : Node}
    (read : allocatedPrefix s id = some node) : (s.nodes id).decode = node := by
  by_cases live : 0 < id ∧ id ≤ s.lastId
  · simpa [allocatedPrefix, live] using read
  · simp [allocatedPrefix, live] at read

theorem Descent.descendingPath {s : DecodedStore} {key root stop ceiling : Nat}
    {path : List Nat} {tree : Tree} (descent : Descent s key root path stop)
    (represented : RepresentsBelow s ceiling root tree) :
    DescendingPath (fun id => (s.nodes id).bit) ceiling path := by
  induction descent generalizing ceiling tree with
  | stop _ => exact .empty
  | @push parent _ tail goes _ ih =>
    have nonzero : (s.nodes parent).bit ≠ 0 :=
      fun zero => goes (Or.inr (Or.inl zero))
    cases represented with
    | empty => exact False.elim (goes (Or.inl rfl))
    | leaf read =>
      have decoded := descentRowDecode read
      simp [StorageNode.decode, nonzero] at decoded
    | branch positive bounded read left right =>
      have decoded := descentRowDecode read
      simp only [StorageNode.decode, ite_eq_right nonzero, Node.branch.injEq] at decoded
      obtain ⟨_, rfl, rfl, rfl⟩ := decoded
      refine .push positive bounded ?_
      cases side : key.testBit ((s.nodes parent).bit - 1) with
      | false => exact ih (by simpa [selected, side] using left)
      | true => exact ih (by simpa [selected, side] using right)

theorem Descent.fitsBuffer {s : DecodedStore} {key root stop : Nat}
    {path : List Nat} {tree : Tree} (descent : Descent s key root path stop)
    (represented : RepresentsBelow s 256 root tree) : path.length ≤ 256 :=
  (descent.descendingPath represented).length_le

-- depth counts the pushes already performed before writing the next parent.
theorem Descent.pushIndex_lt {s : DecodedStore} {key root stop parent : Nat}
    {path pushed remaining : List Nat} {tree : Tree}
    (descent : Descent s key root path stop)
    (represented : RepresentsBelow s 256 root tree)
    (next : path = pushed ++ parent :: remaining) : pushed.length < 256 := by
  have bound := descent.fitsBuffer represented
  rw [next, List.length_append, List.length_cons] at bound
  omega

end Inv16FreshRoot
