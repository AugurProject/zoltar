import Inv52

namespace Inv41

structure Entry where
  stamp : Nat
  value : Nat

def word (entry : Option Entry) : Nat := (entry.map Entry.value).getD 0

def Best (eligible : Nat → Prop) (better : Nat → Nat → Prop)
    (history : List Entry) : Option Entry → Prop
  | none => ∀ e ∈ history, ¬ eligible e.stamp
  | some e => e ∈ history ∧ eligible e.stamp ∧
      ∀ other ∈ history, eligible other.stamp → better other.stamp e.stamp

abbrev Floor (probe : Nat) := Best (· ≤ probe) (· ≤ ·)
abbrev Ceiling (probe : Nat) := Best (probe ≤ ·) (· ≥ ·)

theorem best_append {eligible : Nat → Prop} {better : Nat → Nat → Prop}
    {xs ys : List Entry} {x y : Option Entry}
    (hx : Best eligible better xs x) (hy : Best eligible better ys y)
    (order : ∀ a ∈ xs, ∀ b ∈ ys, better b.stamp a.stamp) :
    Best eligible better (xs ++ ys) (x.or y) := by
  cases x <;> cases y <;> simp only [Best, Option.or, List.mem_append] at *
  · intro e he
    exact he.elim (hx e) (hy e)
  · exact ⟨Or.inr hy.1, hy.2.1, fun e he good =>
      he.elim (fun h => False.elim (hx e h good)) (fun h => hy.2.2 e h good)⟩
  · exact ⟨Or.inl hx.1, hx.2.1, fun e he good =>
      he.elim (fun h => hx.2.2 e h good) (fun h => False.elim (hy e h good))⟩
  · exact ⟨Or.inl hx.1, hx.2.1, fun e he good =>
      he.elim (fun h => hx.2.2 e h good) (order _ hx.1 e)⟩

theorem floor_at {history : List Entry} {probe : Nat} {answer : Option Entry} {e : Entry}
    (h : Floor probe history answer) (he : e ∈ history) (ok : e.stamp ≤ probe)
    (maximal : ∀ other ∈ history, other.stamp ≤ probe → other.stamp ≤ e.stamp)
    (unique : ∀ a ∈ history, ∀ b ∈ history, a.stamp = b.stamp → a = b) :
    answer = some e := by
  cases answer with
  | none => exact False.elim (h e he ok)
  | some a =>
    exact congrArg some (unique a h.1 e he (Nat.le_antisymm (maximal a h.1 h.2.1) (h.2.2 e he ok)))

theorem ceiling_at {history : List Entry} {probe : Nat} {answer : Option Entry} {e : Entry}
    (h : Ceiling probe history answer) (he : e ∈ history) (ok : probe ≤ e.stamp)
    (minimal : ∀ other ∈ history, probe ≤ other.stamp → e.stamp ≤ other.stamp)
    (unique : ∀ a ∈ history, ∀ b ∈ history, a.stamp = b.stamp → a = b) :
    answer = some e := by
  cases answer with
  | none => exact False.elim (h e he ok)
  | some a =>
    exact congrArg some (unique a h.1 e he (Nat.le_antisymm (h.2.2 e he ok) (minimal a h.1 h.2.1)))

theorem absent {eligible : Nat → Prop} {better : Nat → Nat → Prop}
    {history : List Entry} {answer : Option Entry}
    (h : Best eligible better history answer) (outside : ∀ e ∈ history, ¬ eligible e.stamp) :
    answer = none := by
  cases answer with
  | none => rfl
  | some e => exact False.elim (outside e h.1 h.2.1)

end Inv41
