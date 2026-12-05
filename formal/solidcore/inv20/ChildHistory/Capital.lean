import ClosingRead

namespace ChildHistory

/-- Commitment projection of a cohort tree. Internal caches are refreshed by addition. -/
inductive Tree where
  | empty
  | leaf (commitment : Nat)
  | branch (left right : Tree)

def Tree.total : Tree → Nat
  | .empty => 0
  | .leaf commitment => commitment
  | .branch left right => left.total + right.total

/-- The two rotations and their application down a path (including double rotations). -/
inductive Repair : Tree → Tree → Prop where
  | done (t) : Repair t t
  | left (a b c) : Repair (.branch a (.branch b c)) (.branch (.branch a b) c)
  | right (a b c) : Repair (.branch (.branch a b) c) (.branch a (.branch b c))
  | underLeft : Repair a b → Repair (.branch a c) (.branch b c)
  | underRight : Repair b c → Repair (.branch a b) (.branch a c)
  | thenRepair : Repair a b → Repair b c → Repair a c

theorem repair_total (h : Repair a b) : b.total = a.total := by
  induction h <;> simp_all [Tree.total, Nat.add_assoc]

/-- Insert the exported position beside the selected leaf, then repair its path. -/
inductive Insert (amount : Nat) : Tree → Tree → Prop where
  | empty : Insert amount .empty (.leaf amount)
  | before (old) : Insert amount (.leaf old) (.branch (.leaf amount) (.leaf old))
  | after (old) : Insert amount (.leaf old) (.branch (.leaf old) (.leaf amount))
  | left : Insert amount a b → Insert amount (.branch a c) (.branch b c)
  | right : Insert amount b c → Insert amount (.branch a b) (.branch a c)
  | repair : Insert amount a b → Repair b c → Insert amount a c

theorem insert_total (h : Insert amount a b) : b.total = a.total + amount := by
  induction h with
  | empty | before | after => simp [Tree.total, Nat.add_comm]
  | left _ ih | right _ ih => simp only [Tree.total, ih]; omega
  | repair _ repaired ih => rw [repair_total repaired, ih]

inductive Cohort where
  | active | current | next

structure Roots where
  active : Tree
  current : Tree
  next : Tree

def Roots.get (r : Roots) : Cohort → Tree
  | .active => r.active
  | .current => r.current
  | .next => r.next

def Roots.put (r : Roots) (t : Tree) : Cohort → Roots
  | .active => { r with active := t }
  | .current => { r with current := t }
  | .next => { r with next := t }

def Roots.total (r : Roots) : Nat := r.active.total + r.current.total + r.next.total

theorem import_total {r : Roots} (h : Insert amount (r.get cohort) t) :
    (r.put t cohort).total = r.total + amount := by
  have added := insert_total h
  cases cohort <;> simp [Roots.get] at added <;> simp [Roots.put, Roots.total, added] <;> omega

structure Capital where
  chosen : Nat
  roots : Roots
  demand : Nat

def Capital.fresh : Capital := ⟨0, ⟨.empty, .empty, .empty⟩, 0⟩

def Capital.read (s : Capital) : ClosingRead.Capital := ⟨s.chosen, s.roots.total, s.demand⟩

/-- A prefix ending at the adapter read. Imports are open throughout this prefix.
    Other writes below are grouped by their actual pre-activation code path. -/
inductive CapitalStep (choiceEnd lower : Nat) : Capital → Capital → Prop where
  | choose (now amount : Nat) (cohort : Cohort) (tree : Tree)
      (begun : lower ≤ now) (before : now < choiceEnd)
      (insert : Insert amount (s.roots.get cohort) tree) :
      CapitalStep choiceEnd lower s ⟨s.chosen + amount, s.roots.put tree cohort, s.demand⟩
  | synchronize (d : Nat) (reduces : d ≤ s.demand) :
      CapitalStep choiceEnd lower s {s with demand := d}
  | checkpoint : CapitalStep choiceEnd lower s s
  | acceptPrice : CapitalStep choiceEnd lower s s
  | feeCredit (eligible : Nat) (guard : eligible = 0) :
      CapitalStep choiceEnd lower s s
  | custodyAndAuction : CapitalStep choiceEnd lower s s

inductive CapitalHistory (choiceEnd lower : Nat) : Capital → Capital → Prop where
  | nil : CapitalHistory choiceEnd lower s s
  | next : CapitalHistory choiceEnd lower s t → CapitalStep choiceEnd lower t u →
      CapitalHistory choiceEnd lower s u

theorem capital_trace (h : CapitalHistory choiceEnd lower s t) (zero : s.demand = 0) :
    ClosingRead.CapitalTrace choiceEnd lower s.read t.read ∧ t.demand = 0 := by
  induction h with
  | nil => exact ⟨.empty _, zero⟩
  | next _ step ih =>
    obtain ⟨trace, zero⟩ := ih
    cases step with
    | choose now amount cohort tree begun before insert =>
      refine ⟨.next trace ?_, zero⟩
      simpa only [Capital.read, import_total insert] using
        ClosingRead.CapitalStep.choose _ now amount begun before
    | synchronize d reduces =>
      have : d = _ := Nat.le_antisymm reduces (by omega)
      subst d
      exact ⟨.next trace (.frame _), zero⟩
    | checkpoint | acceptPrice | feeCredit | custodyAndAuction =>
      exact ⟨.next trace (.frame _), zero⟩

theorem child_capital (h : CapitalHistory (ClosingRead.choiceDeadline parent) 0 Capital.fresh atClose)
    (tail : CapitalHistory (ClosingRead.choiceDeadline parent) (Inv20.deadline parent) atClose atRead)
    (parentForked : 0 < parent) :
    atClose.roots.total = atClose.chosen ∧ atRead.demand = 0 ∧ atRead.read = atClose.read := by
  obtain ⟨beforeTrace, zero⟩ := capital_trace h rfl
  obtain ⟨suffix, zeroRead⟩ := capital_trace tail zero
  exact ⟨(ClosingRead.capital_reads _ _ _ beforeTrace).1, zeroRead,
    ClosingRead.capital_after_choices _ _ _ _ suffix
      (Nat.le_of_lt (ClosingRead.choices_closed _ parentForked))⟩

example : Insert 7 (.branch (.leaf 2) (.leaf 3))
    (.branch (.branch (.leaf 2) (.leaf 3)) (.leaf 7)) :=
  .repair (.right (.after 3)) (.left _ _ _)

example : ¬ (1 ≤ Capital.fresh.demand) := by decide

end ChildHistory
