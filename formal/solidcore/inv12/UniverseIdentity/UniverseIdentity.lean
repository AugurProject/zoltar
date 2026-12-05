import BranchCount

namespace UniverseIdentity
open CashAllocation Inv12.FullChoice Inv12.BranchCount

abbrev Request := Source × Outcome

def request (e : Export) : Request := (e.source, e.outcome)

/-- The finite execution avoids the colliding-universe failure boundary of A27. -/
def distinctIdentities (route : Route) (seen : List Request) : Prop :=
  ∀ x ∈ seen, ∀ y ∈ seen, route x.1 x.2 = route y.1 y.2 → x = y

private theorem identified {route seen es source outcome}
    (good : distinctIdentities route seen) (query : (source, outcome) ∈ seen)
    (inputs : ∀ e ∈ es, request e ∈ seen) : Identifies route source outcome es := by
  intro e mem same
  have eq := good _ (inputs e mem) _ query same
  exact ⟨congrArg Prod.fst eq, congrArg Prod.snd eq⟩

theorem allocation {route seen es source outcome s f}
    (run : Execution route initial s es) (frozen : s.frozen source = some f)
    (good : distinctIdentities route seen) (query : (source, outcome) ∈ seen)
    (inputs : ∀ e ∈ es, request e ∈ seen) :
    let k := weight (selected source outcome es)
    getter s (route source outcome) = (k, gross f k) :=
  outcomeGetter run (identified good query inputs) frozen

theorem reordered {route seen es other source outcome s t f}
    (left : Execution route initial s es) (right : Execution route initial t other)
    (fs : s.frozen source = some f) (ft : t.frozen source = some f)
    (good : distinctIdentities route seen) (query : (source, outcome) ∈ seen)
    (inputs : ∀ e ∈ es, request e ∈ seen) (others : ∀ e ∈ other, request e ∈ seen)
    (same : (selected source outcome es).Perm (selected source outcome other)) :
    getter s (route source outcome) = getter t (route source outcome) :=
  outcomeReordering left right (identified good query inputs) (identified good query others) fs ft same

private theorem compatibleInputs {route es source}
    (good : distinctIdentities route (es.map request)) : compatible route source es = true := by
  apply List.all_eq_true.mpr
  intro e mem
  by_cases own : e.source = source
  · simp [own]
  · have misses : route e.source e.outcome ∉ keys route source es := by
      intro hit
      obtain ⟨other, occurs, src, eq⟩ := key_witness.mp hit
      have same := good (request other) (List.mem_map_of_mem occurs)
        (request e) (List.mem_map_of_mem mem) (by simpa [request, src] using eq)
      exact own ((congrArg Prod.fst same).symm.trans src)
    simp [misses]

theorem firstRecovery {route s es source f} (run : Frames route deployed s es)
    (frozen : s.allocation.frozen source = some f) (first : s.neutral source = none)
    (covered : FullCoverage source f es) (nonempty : 0 < (outcomes source es).length)
    (good : distinctIdentities route (es.map request)) :
    Frames route deployed (fund s source f) es ∧
    ∃ n, (fund s source f).neutral source = some n ∧ n = f.cash - s.assigned source ∧
      n ≤ (keys route source es).length - 1 ∧ n ≤ (outcomes source es).length - 1 :=
  recovery_bound run frozen first covered nonempty (compatibleInputs good)

end UniverseIdentity
#print axioms UniverseIdentity.allocation
#print axioms UniverseIdentity.reordered
#print axioms UniverseIdentity.firstRecovery
