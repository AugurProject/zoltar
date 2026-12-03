import CashAllocation

namespace Inv12.FullChoice

open CashAllocation
set_option autoImplicit false

structure Ledger where
  allocation : CashAllocation.State
  assigned : Source → Nat
  neutral : Source → Option Nat

def deployed : Ledger := ⟨initial, fun _ => 0, fun _ => none⟩

def assignChoice (route : Route) (s : Ledger) (e : Export) (f : Snapshot) : Ledger :=
  let key := route e.source e.outcome
  let next := writeChoice route s.allocation e f
  {s with
    allocation := next
    assigned := CashAllocation.set s.assigned e.source
      (s.assigned e.source + ((next.branches key).cash - (s.allocation.branches key).cash))}

def fund (s : Ledger) (source : Source) (f : Snapshot) : Ledger :=
  {s with neutral := CashAllocation.set s.neutral source (some (f.cash - s.assigned source))}

/-- The writer cuts in a successful frame. All other effects on these fields
    are identity. A failed tail rolls back the frame containing these cuts. -/
inductive Cut (route : Route) : Ledger → Ledger → List Export → Prop where
  | frame (s) : Cut route s s []
  | freeze (s source reads) :
      Cut route s {s with allocation := freeze s.allocation source reads} []
  | choose (s e f)
      (step : Step route s.allocation (writeChoice route s.allocation e f) [e])
      (deltaFits : (s.allocation.branches (route e.source e.outcome)).cash ≤
        ((writeChoice route s.allocation e f).branches (route e.source e.outcome)).cash) :
      Cut route s (assignChoice route s e f) [e]
  | firstFund (s source f)
      (snapshot : s.allocation.frozen source = some f)
      (first : s.neutral source = none)
      (fits : s.assigned source ≤ f.cash) :
      Cut route s (fund s source f) []

/-- A sequence can represent calls in the same frame or successful subframes.
    A rollback erases the entire subtree, including funding and inline freeze. -/
inductive Frames (route : Route) : Ledger → Ledger → List Export → Prop where
  | cut {s t es} : Cut route s t es → Frames route s t es
  | group {s t u xs ys} :
      Frames route s t xs → Frames route t u ys → Frames route s u (xs ++ ys)
  | rollback {s t es} : Frames route s t es → Frames route s s []

theorem project {route s t es} (run : Frames route s t es) :
    Execution route s.allocation t.allocation es := by
  induction run with
  | cut effect =>
    cases effect with
    | frame | firstFund => exact .empty _
    | freeze => exact .step (.freeze ..)
    | choose _ _ step _ => exact .step step
  | group _ _ left right => exact .seq left right
  | rollback _ ih => exact .rollback ih

def total (keys : List Child) (read : Child → Nat) : Nat := (keys.map read).sum

private theorem updateTotal {keys : List Child} (distinct : keys.Nodup)
    {key : Child} (member : key ∈ keys) (read : Child → Nat) (value : Nat) :
    total keys (CashAllocation.set read key value) + read key = total keys read + value := by
  induction keys with
  | nil => simp at member
  | cons head tail ih =>
    obtain ⟨absent, distinctTail⟩ := List.nodup_cons.mp distinct
    rcases List.mem_cons.mp member with rfl | inTail
    · have unchanged : tail.map (CashAllocation.set read key value) = tail.map read := by
        apply List.map_congr_left
        intro k hk
        exact if_neg (fun eq : k = key => absent (eq ▸ hk))
      simp only [total, List.map_cons, List.sum_cons, unchanged]
      rw [CashAllocation.set, if_pos rfl]
      omega
    · have different : head ≠ key := fun eq => absent (eq ▸ inTail)
      have rest := ih distinctTail inTail
      simp only [total, List.map_cons, List.sum_cons, CashAllocation.set, if_neg different]
      unfold total at rest
      omega

def sourceExports (source : Source) (es : List Export) : List Export :=
  es.filter (fun e => e.source == source)

/-- The census supplies all committed writers. The local key condition says
    exactly which of those writes touch the queried source's branch rows. -/
def Routed (route : Route) (source : Source) (keys : List Child) (es : List Export) : Prop :=
  ∀ e ∈ es, route e.source e.outcome ∈ keys ↔ e.source = source

def Sums (s : Ledger) (source : Source) (keys : List Child) (es : List Export) : Prop :=
  s.assigned source = total keys (fun k => (s.allocation.branches k).cash) ∧
  weight (sourceExports source es) = total keys (fun k => (s.allocation.branches k).chosen)

theorem groupedDeltas {route s t es source keys} (run : Frames route s t es)
    (distinct : keys.Nodup) (routed : Routed route source keys es)
    {prior : List Export} (before : Sums s source keys prior) :
    Sums t source keys (prior ++ es) := by
  induction run generalizing prior with
  | rollback => simpa using before
  | group _ _ left right =>
    have first := left (fun e mem => routed e (List.mem_append_left _ mem)) before
    simpa only [List.append_assoc] using
      right (fun e mem => routed e (List.mem_append_right _ mem)) first
  | cut effect =>
    cases effect with
    | frame | freeze | firstFund => simpa [Sums, CashAllocation.freeze, fund] using before
    | choose e f step deltaFits =>
      rename_i s
      let key := route e.source e.outcome
      have routeChoice := routed e (by simp)
      obtain ⟨assigned, chosen⟩ := before
      by_cases own : e.source = source
      · have member := routeChoice.mpr own
        have cashSum := updateTotal distinct member
          (fun k => (s.allocation.branches k).cash)
          (gross f ((s.allocation.branches key).chosen + e.commitment))
        have chosenSum := updateTotal distinct member
          (fun k => (s.allocation.branches k).chosen)
          ((s.allocation.branches key).chosen + e.commitment)
        have fits : (s.allocation.branches key).cash ≤
            gross f ((s.allocation.branches key).chosen + e.commitment) := by
          simpa [key, writeChoice, CashAllocation.set] using deltaFits
        subst source
        have rows (read : Branch → Nat) :
            (fun k => read ((assignChoice route s e f).allocation.branches k)) =
              CashAllocation.set (fun k => read (s.allocation.branches k)) key
                (read ⟨(s.allocation.branches key).chosen + e.commitment,
                  gross f ((s.allocation.branches key).chosen + e.commitment)⟩) := by
          funext k
          by_cases h : k = route e.source e.outcome <;>
            simp [assignChoice, writeChoice, CashAllocation.set, key, h]
        have assignedWrite : (assignChoice route s e f).assigned e.source =
            s.assigned e.source + (gross f ((s.allocation.branches key).chosen + e.commitment) -
              (s.allocation.branches key).cash) := by
          simp [assignChoice, writeChoice, CashAllocation.set, key]
        have exportSum : weight (sourceExports e.source (prior ++ [e])) =
            weight (sourceExports e.source prior) + e.commitment := by
          simp [sourceExports, weight, List.sum_append_nat]
        unfold Sums
        rw [assignedWrite, exportSum, rows Branch.cash, rows Branch.chosen]
        dsimp only [key] at cashSum chosenSum fits ⊢
        exact ⟨by omega, by omega⟩
      · have absent : key ∉ keys := fun mem => own (routeChoice.mp mem)
        have branchFrame (k : Child) (member : k ∈ keys) :
            ((assignChoice route s e f).allocation.branches k) = s.allocation.branches k := by
          simp [assignChoice, writeChoice, CashAllocation.set, show k ≠ route e.source e.outcome from fun h => absent (h ▸ member : route e.source e.outcome ∈ keys)]
        have sumFrame (read : Branch → Nat) :
            total keys (fun k => read ((assignChoice route s e f).allocation.branches k)) =
            total keys (fun k => read (s.allocation.branches k)) := by
          unfold total
          rw [List.map_congr_left (fun k mem => congrArg read (branchFrame k mem))]
        unfold Sums
        rw [sumFrame Branch.cash, sumFrame Branch.chosen]
        simp [assignChoice, CashAllocation.set, Ne.symm own, assigned, sourceExports, own, ← chosen]

theorem fromDeploymentDeltas {route t es source keys} (run : Frames route deployed t es)
    (distinct : keys.Nodup) (routed : Routed route source keys es) : Sums t source keys es := by
  have zero : Sums deployed source keys [] := by
    have zeroSum (ks : List Child) : (ks.map (fun _ => (0 : Nat))).sum = 0 := by
      induction ks with
      | nil => rfl
      | cons _ _ ih => simpa using ih
    simp [Sums, deployed, initial, total, weight, sourceExports, zeroSum]
  simpa using groupedDeltas run distinct routed zero

private def dust (f : Snapshot) (weights : List Nat) : Nat :=
  (weights.map (fun k => f.cash * k % f.commitment)).sum

private theorem scale (f : Snapshot) (weights : List Nat) :
    f.commitment * (weights.map (gross f)).sum + dust f weights = f.cash * weights.sum := by
  induction weights with
  | nil => simp [dust]
  | cons k ks ih =>
    have head := Nat.mod_add_div (f.cash * k) f.commitment
    simp only [dust, gross, List.map_cons, List.sum_cons, Nat.mul_add] at *
    omega

private theorem dustBound (f : Snapshot) (weights : List Nat) (positive : 0 < f.commitment)
    (nonempty : 0 < weights.length) : dust f weights < f.commitment * weights.length := by
  induction weights with
  | nil => simp at nonempty
  | cons k ks ih =>
    have head := Nat.mod_lt (f.cash * k) positive
    cases ks with
    | nil => simpa [dust] using head
    | cons j js =>
      have tail := ih (by simp)
      simp only [dust, List.map_cons, List.sum_cons, List.length_cons, Nat.mul_succ] at *
      omega

/-- Literal full choice at this cut: all frozen source commitment is represented
    in the actual committed source exports. -/
def FullCoverage (source : Source) (f : Snapshot) (es : List Export) : Prop :=
  weight (sourceExports source es) = f.commitment

theorem fullChoiceBound {route s es source keys f}
    (run : Frames route deployed s es) (snapshot : s.allocation.frozen source = some f)
    (distinct : keys.Nodup) (routed : Routed route source keys es)
    (nonempty : 0 < keys.length)
    (nonemptyRows : ∀ key ∈ keys, 0 < (s.allocation.branches key).chosen)
    (full : FullCoverage source f es) :
    s.assigned source ≤ f.cash ∧ f.cash - s.assigned source ≤ keys.length - 1 ∧
      f.cash - s.assigned source ≤ keys.length := by
  obtain ⟨assigned, chosen⟩ := fromDeploymentDeltas run distinct routed
  let weights := keys.map (fun k => (s.allocation.branches k).chosen)
  have lengthEq : weights.length = keys.length := List.length_map _
  have fullSum : weights.sum = f.commitment := chosen.symm.trans full
  have positive : 0 < f.commitment := by
    cases keys with
    | nil => simp at nonempty
    | cons key rest =>
      have head := nonemptyRows key (by simp)
      change (s.allocation.branches key).chosen +
        (rest.map fun k => (s.allocation.branches k).chosen).sum = f.commitment at fullSum
      omega
  have floorSum : s.assigned source = (weights.map (gross f)).sum := by
    rw [assigned]
    unfold total weights
    rw [List.map_map]
    congr 1
    apply List.map_congr_left
    intro key mem
    have same : belongs route key source es := fun e inRun atKey =>
      (routed e inRun).mp (atKey.symm ▸ mem)
    have allocation := getterAllocation (project run) same snapshot
    exact (congrArg Prod.snd allocation).trans
      (congrArg (gross f) (congrArg Prod.fst allocation).symm)
  have scaled := scale f weights
  rw [← floorSum, fullSum, Nat.mul_comm f.cash f.commitment] at scaled
  have fits : s.assigned source ≤ f.cash :=
    Nat.le_of_mul_le_mul_left (by omega) positive
  have scaledRemainder : f.commitment * (f.cash - s.assigned source) = dust f weights := by
    rw [Nat.mul_sub_left_distrib]
    omega
  have strict := dustBound f weights positive (lengthEq.symm ▸ nonempty)
  rw [← scaledRemainder, lengthEq] at strict
  have below := Nat.lt_of_mul_lt_mul_left strict
  exact ⟨fits, by omega, by omega⟩

/-- The selected prefix ends immediately before the first funding arm,
    after any inline freeze. The resulting funded amount uses those very
    same storage operands. The successful outer frame retains this cut. -/
theorem firstFundBound {route s es source keys f}
    (run : Frames route deployed s es) (snapshot : s.allocation.frozen source = some f)
    (first : s.neutral source = none)
    (distinct : keys.Nodup) (routed : Routed route source keys es)
    (nonempty : 0 < keys.length)
    (nonemptyRows : ∀ key ∈ keys, 0 < (s.allocation.branches key).chosen)
    (full : FullCoverage source f es) :
    Frames route deployed (fund s source f) es ∧
      ∃ n, (fund s source f).neutral source = some n ∧ n = f.cash - s.assigned source ∧
        n ≤ keys.length - 1 ∧ n ≤ keys.length := by
  obtain ⟨fits, strong, weak⟩ := fullChoiceBound run snapshot distinct routed nonempty nonemptyRows full
  have funded : Frames route deployed (fund s source f) (es ++ []) :=
    .group run (.cut (.firstFund s source f snapshot first fits))
  exact ⟨by simpa using funded, _, by simp [fund, CashAllocation.set], rfl, strong, weak⟩

theorem fundedPersists {route s t es source n} (run : Frames route s t es)
    (funded : s.neutral source = some n) : t.neutral source = some n := by
  induction run with
  | rollback => exact funded
  | group _ _ left right => exact right (left funded)
  | cut effect =>
    cases effect with
    | frame | choose | freeze => exact funded
    | firstFund other f _ first _ =>
      by_cases same : source = other
      · rw [same, first] at funded
        contradiction
      · simpa [fund, CashAllocation.set, same] using funded

#print axioms project
#print axioms groupedDeltas
#print axioms fromDeploymentDeltas
#print axioms fullChoiceBound
#print axioms firstFundBound
#print axioms fundedPersists

end Inv12.FullChoice
