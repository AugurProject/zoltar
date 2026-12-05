import Inv41Floor

namespace Inv41

def ValidRoot : Option Patricia → Prop
  | none => True
  | some tree => tree.Valid

def floorEntries : Option Patricia → List Entry
  | none => []
  | some tree => tree.entries

def floorLookup (root : Option Patricia) (probe : Nat) : Nat :=
  (root.map (Patricia.floorWord probe)).getD 0

def UniqueStamps (history : List Entry) : Prop :=
  ∀ a ∈ history, ∀ b ∈ history, a.stamp = b.stamp → a = b

structure SameHistory (root : Option Patricia) (store : Inv52.Store) (head : Nat)
    (history : List Entry) : Prop where
  patricia : ValidRoot root
  forest : Forest store head history
  common : ∀ e, e ∈ floorEntries root ↔ e ∈ history
  unique : UniqueStamps history
  nonzero : ∀ e ∈ history, e.value ≠ 0

theorem lookup_bounds {root store head history}
    (shared : SameHistory root store head history) (probe : Nat) :
    ∃ upper, Floor probe history (root.bind (Patricia.floor probe)) ∧ Ceiling probe history upper ∧
      floorLookup root probe = word (root.bind (Patricia.floor probe)) ∧
      (∀ value, Inv52.Returns store head probe value ↔ value = word upper) := by
  obtain ⟨upper, bestUpper, returns⟩ := frozen_ceiling (probe := probe) shared.forest
  refine ⟨upper, ?_, bestUpper, ?_, returns⟩
  · have best : Floor probe (floorEntries root) (root.bind (Patricia.floor probe)) := by
      cases root with
      | none => simp [floorEntries, Best]
      | some tree => exact Patricia.floor_best probe shared.patricia
    revert best
    cases root.bind (Patricia.floor probe) with
    | none => exact fun best e he => best e ((shared.common e).mpr he)
    | some e =>
      exact fun best => ⟨(shared.common e).mp best.1, best.2.1, fun other mem =>
        best.2.2 other ((shared.common other).mpr mem)⟩
  · cases root with
    | none => rfl
    | some tree =>
      exact Patricia.floor_word probe shared.patricia
        (fun e he => shared.nonzero e ((shared.common e).mp he))

theorem exact_key {root store head history e}
    (shared : SameHistory root store head history) (recorded : e ∈ history) :
    floorLookup root e.stamp = e.value ∧
      (∀ value, Inv52.Returns store head e.stamp value ↔ value = e.value) := by
  obtain ⟨upper, fl, cl, result, returns⟩ := lookup_bounds shared e.stamp
  rw [floor_at fl recorded (Nat.le_refl _) (fun _ _ h => h) shared.unique] at result
  rw [ceiling_at cl recorded (Nat.le_refl _) (fun _ _ h => h) shared.unique] at returns
  exact ⟨result, returns⟩

theorem ordered_neighbors {root store head history lo hi probe}
    (shared : SameHistory root store head history)
    (loMem : lo ∈ history) (hiMem : hi ∈ history)
    (aboveLo : lo.stamp < probe) (belowHi : probe < hi.stamp)
    (adjacent : ∀ e ∈ history, lo.stamp < e.stamp → e.stamp < hi.stamp → False) :
    floorLookup root probe = lo.value ∧
      (∀ value, Inv52.Returns store head probe value ↔ value = hi.value) := by
  obtain ⟨upper, fl, cl, result, returns⟩ := lookup_bounds shared probe
  have maximal : ∀ e ∈ history, e.stamp ≤ probe → e.stamp ≤ lo.stamp := by
    intro e mem le
    exact Nat.le_of_not_gt (fun gt => adjacent e mem gt (Nat.lt_of_le_of_lt le belowHi))
  have minimal : ∀ e ∈ history, probe ≤ e.stamp → hi.stamp ≤ e.stamp := by
    intro e mem le
    exact Nat.le_of_not_gt (fun lt => adjacent e mem (Nat.lt_of_lt_of_le aboveLo le) lt)
  rw [floor_at fl loMem (Nat.le_of_lt aboveLo) maximal shared.unique] at result
  rw [ceiling_at cl hiMem (Nat.le_of_lt belowHi) minimal shared.unique] at returns
  exact ⟨result, returns⟩

theorem outside_range {root store head history}
    (shared : SameHistory root store head history) (probe : Nat) :
    ((∀ e ∈ history, probe < e.stamp) → floorLookup root probe = 0) ∧
    ((∀ e ∈ history, e.stamp < probe) →
      ∀ value, Inv52.Returns store head probe value ↔ value = 0) := by
  obtain ⟨upper, fl, cl, result, returns⟩ := lookup_bounds shared probe
  exact ⟨fun below => by
    rw [absent fl (fun e mem => Nat.not_le_of_gt (below e mem))] at result
    exact result,
    fun above => by
      rw [absent cl (fun e mem => Nat.not_le_of_gt (above e mem))] at returns
      exact returns⟩

open Inv52 in
def SelectedRow (store : Store) (head probe : Nat) (record : Entry) : Prop :=
  eligible store probe head = true ∧ ∃ top found,
    Finishes (nextRoot store probe) head top ∧ Finishes (nextChild store probe) top found ∧
    entry store found = record

private theorem selected_records {root store head history lo hi probe}
    (shared : SameHistory root store head history)
    (loMem : lo ∈ history) (hiMem : hi ∈ history)
    (loOK : lo.stamp ≤ probe) (hiOK : probe ≤ hi.stamp)
    (maximal : ∀ e ∈ history, e.stamp ≤ probe → e.stamp ≤ lo.stamp)
    (minimal : ∀ e ∈ history, probe ≤ e.stamp → hi.stamp ≤ e.stamp) :
    root.bind (Patricia.floor probe) = some lo ∧ SelectedRow store head probe hi := by
  obtain ⟨_, fl, _⟩ := lookup_bounds shared probe
  refine ⟨floor_at fl loMem loOK maximal shared.unique, ?_⟩
  cases ok : Inv52.eligible store probe head with
  | false => exact False.elim (shared.forest.miss ok hi hiMem hiOK)
  | true =>
    obtain ⟨top, found, rp, cp, best⟩ := shared.forest.select ok
    exact ⟨ok, top, found, rp, cp, Option.some.inj (ceiling_at best hiMem hiOK minimal shared.unique)⟩

theorem exact_records {root store head history e}
    (shared : SameHistory root store head history) (mem : e ∈ history) :
    root.bind (Patricia.floor e.stamp) = some e ∧ SelectedRow store head e.stamp e :=
  selected_records shared mem mem (Nat.le_refl _) (Nat.le_refl _) (fun _ _ h => h) (fun _ _ h => h)

theorem neighboring_records {root store head history lo hi probe}
    (shared : SameHistory root store head history)
    (loMem : lo ∈ history) (hiMem : hi ∈ history)
    (aboveLo : lo.stamp < probe) (belowHi : probe < hi.stamp)
    (adjacent : ∀ e ∈ history, lo.stamp < e.stamp → e.stamp < hi.stamp → False) :
    root.bind (Patricia.floor probe) = some lo ∧ SelectedRow store head probe hi := by
  apply selected_records shared loMem hiMem (Nat.le_of_lt aboveLo) (Nat.le_of_lt belowHi)
  · exact fun e mem le => Nat.le_of_not_gt (fun gt => adjacent e mem gt (Nat.lt_of_le_of_lt le belowHi))
  · exact fun e mem le => Nat.le_of_not_gt (fun lt => adjacent e mem (Nat.lt_of_lt_of_le aboveLo le) lt)

#print axioms exact_records
#print axioms neighboring_records
#print axioms lookup_bounds
#print axioms exact_key
#print axioms ordered_neighbors
#print axioms outside_range

end Inv41
