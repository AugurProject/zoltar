import Inv51Height
namespace Inv51
def Tree.entries : Tree → List (Nat × Nat × Nat)
 | .empty => []
 | .node id p n l r => l.entries ++ [(id,p,n)] ++ r.entries
def Tree.ordered (t : Tree) : Prop := t.entries.Pairwise (fun a b => a.2.1 < b.2.1 ∨ (a.2.1=b.2.1 ∧ a.1<b.1))
def leftBefore (i p n j q v : Nat) (l m r : Tree) := Tree.node i p n l (.node j q v m r)
def leftAfter (i p n j q v : Nat) (l m r : Tree) := Tree.node j q v (.node i p n l m) r
theorem left_entries (i p n j q v : Nat) (l m r : Tree) :
 (leftAfter i p n j q v l m r).entries = (leftBefore i p n j q v l m r).entries := by
 simp [leftAfter,leftBefore,Tree.entries,List.append_assoc]
theorem left_weight (i p n j q v : Nat) (l m r : Tree) :
 (leftAfter i p n j q v l m r).weight = (leftBefore i p n j q v l m r).weight := by
 simp only [leftAfter,leftBefore,Tree.weight]; omega
/-- Right rotation is the inverse link arrangement, with the same payload at each ID. -/
theorem right_entries (i p n j q v : Nat) (l m r : Tree) :
 (leftBefore i p n j q v l m r).entries = (leftAfter i p n j q v l m r).entries :=
 (left_entries i p n j q v l m r).symm
theorem right_weight (i p n j q v : Nat) (l m r : Tree) :
 (leftBefore i p n j q v l m r).weight = (leftAfter i p n j q v l m r).weight :=
 (left_weight i p n j q v l m r).symm
end Inv51
