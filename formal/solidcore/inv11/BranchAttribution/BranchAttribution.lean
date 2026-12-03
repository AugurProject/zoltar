import CashAllocation

namespace CashAllocation.BranchAttribution

private def Priced (route : Route) (s : State) (es : List Export) : Prop :=
  ∀ key e, (hits route key es).getLast? = some e →
    ∃ f, s.frozen e.source = some f ∧ 0 < f.commitment ∧ (s.branches key).cash = gross f (s.branches key).chosen

private theorem pricedStep {route s t xs ys} (step : Step route s t ys) (prior : Priced route s xs) :
    Priced route t (xs ++ ys) := by
  intro key last hit
  cases step with
  | frame => exact prior key last (by simpa using hit)
  | freeze source reads =>
    obtain ⟨f, frozen, positive, cash⟩ := prior key last (by simpa using hit)
    exact ⟨f, frozenPersists (.step (.freeze _ source reads) : Execution route ..) frozen, positive, cash⟩
  | choose e f snapshot _ positive _ =>
    by_cases same : route e.source e.outcome = key
    · have eq : e = last := by
        simpa [hits, List.getLast?_append, same] using hit
      subst last
      exact ⟨f, snapshot, positive, by simp [writeChoice, set, same]⟩
    · have old : (hits route key xs).getLast? = some last := by
        simpa [hits, List.getLast?_append, same] using hit
      obtain ⟨f', previous, positive', cash⟩ := prior key last old
      exact ⟨f', previous, positive', by simpa [writeChoice, set, Ne.symm same] using cash⟩

private theorem pricedRun {route s t xs ys} (run : Execution route s t ys) (prior : Priced route s xs) :
    Priced route t (xs ++ ys) := by
  induction run generalizing xs with
  | empty | rollback => simpa using prior
  | step step => exact pricedStep step prior
  | seq _ _ ih₁ ih₂ => simpa [List.append_assoc] using ih₂ (ih₁ prior)

/-- Every nonempty physical child row uses the frozen source of the last
committed choice that wrote it and the cumulative weight of every hit.
Preparations, reads, and rolled-back calls never select a pricing source. -/
theorem lastChoice {route s es key e}
    (run : Execution route initial s es) (last : (hits route key es).getLast? = some e) :
    ∃ f, s.frozen e.source = some f ∧ 0 < f.commitment ∧
      getter s key = (weight (hits route key es), gross f (weight (hits route key es))) := by
  have empty : Priced route initial [] := by simp [Priced, hits]
  have priced : Priced route s es := by simpa using pricedRun run empty
  obtain ⟨f, snapshot, positive, cash⟩ := priced key e last
  have amount := (fromDeployment run).2.1 key
  exact ⟨f, snapshot, positive, Prod.ext amount (cash.trans (congrArg (gross f) amount))⟩

/-- The accounting at any observation cut is determined by the source of
its final hit. An empty child has both counters zero. -/
theorem getterAtCut {route s es key source f}
    (run : Execution route initial s es) (snapshot : s.frozen source = some f)
    (lastSource : ∀ e, (hits route key es).getLast? = some e → e.source = source) :
    getter s key = (weight (hits route key es), gross f (weight (hits route key es))) := by
  cases h : (hits route key es).getLast? with
  | none =>
    have empty := List.getLast?_eq_none_iff.mp h
    obtain ⟨_, chosen, cash, _⟩ := fromDeployment run
    exact Prod.ext (chosen _) (by simp [getter, cash _ empty, empty, weight, gross])
  | some e =>
    obtain ⟨asRead, atSource, _, read⟩ := lastChoice run h
    rw [lastSource e h, snapshot] at atSource
    exact Option.some.inj atSource ▸ read

/-- The unrepaired parent contribution at branch start has the same
source and cumulative amount as the final committed choice. -/
theorem grossStart {route s t es key e}
    (run : Execution route initial s es) (start : Execution route s t [])
    (last : (hits route key es).getLast? = some e) :
    ∃ f, t.frozen e.source = some f ∧ 0 < f.commitment ∧
      startOperand t key = (key, gross f (weight (hits route key es))) := by
  obtain ⟨f, snapshot, positive, read⟩ := lastChoice run last
  refine ⟨f, frozenPersists start snapshot, positive, ?_⟩
  have cash := congrArg Prod.snd read
  simp only [startOperand, getter, noChoiceFrame start]
  exact congrArg (Prod.mk key) cash

private theorem sameWeight {xs ys : List Export} (p : xs.Perm ys) : weight xs = weight ys := by
  induction p with
  | nil => rfl
  | cons e _ ih => simpa [weight] using congrArg (Nat.add e.commitment) ih
  | swap => simp [weight, Nat.add_left_comm]
  | trans _ _ left right => exact left.trans right

private theorem groupWeight {groups : List (List Export)} {es : List Export}
    (same : groups.flatten.Perm es) : weight es = subtotals groups := by
  rw [← sameWeight same]
  clear same es
  induction groups with
  | nil => rfl
  | cons g rest ih =>
    simpa [subtotals, weight, List.sum_append_nat] using congrArg (Nat.add (weight g)) ih

/-- All commitments in the actual slot enter one division. The grouping
contains the owners' exported commitments; no rounded group payouts are added. -/
theorem groupedCut {route s es key source f groups}
    (run : Execution route initial s es) (snapshot : s.frozen source = some f)
    (lastSource : ∀ e, (hits route key es).getLast? = some e → e.source = source)
    (same : groups.flatten.Perm (hits route key es)) :
    getter s key = (subtotals groups, gross f (subtotals groups)) := by
  rw [getterAtCut run snapshot lastSource, groupWeight same]

/-- At fixed frozen inputs, any two successful orders with the same
routed exports and the same final pricing source yield identical rows. -/
theorem reorderedCuts {route s t es other key source f}
    (left : Execution route initial s es) (right : Execution route initial t other)
    (leftSnapshot : s.frozen source = some f) (rightSnapshot : t.frozen source = some f)
    (leftLast : ∀ e, (hits route key es).getLast? = some e → e.source = source)
    (rightLast : ∀ e, (hits route key other).getLast? = some e → e.source = source)
    (same : (hits route key es).Perm (hits route key other)) :
    getter s key = getter t key := by
  rw [getterAtCut left leftSnapshot leftLast, getterAtCut right rightSnapshot rightLast]
  exact congrArg (fun k => (k, gross f k)) (sameWeight same)

private theorem positiveExports {route s t es} (run : Execution route s t es) :
    ∀ e ∈ es, 0 < e.commitment := by
  induction run with
  | empty | rollback => simp
  | step step =>
    cases step with
    | choose _ _ _ _ _ positive => simpa using positive
    | freeze | frame => simp
  | seq _ _ left right =>
    intro e mem
    exact (List.mem_append.mp mem).elim (left e) (right e)

/-- Each successful export contributes strictly positive commitment. Exact
raw-outcome weight therefore characterizes trace-local branch attribution. -/
private theorem weights {route : Route} {source outcome es}
    (positive : ∀ e ∈ es, 0 < e.commitment) :
    weight (selected source outcome es) ≤ weight (hits route (route source outcome) es) ∧
    (weight (hits route (route source outcome) es) = weight (selected source outcome es) ↔
      Identifies route source outcome es) := by
  induction es with
  | nil => simp [hits, selected, weight, Identifies]
  | cons e es ih =>
    obtain ⟨bounded, eq⟩ := ih (fun x mem => positive x (by simp [mem]))
    have nonzero := positive e (by simp)
    by_cases hs : e.source = source <;> by_cases ho : e.outcome = outcome <;>
      by_cases hk : route e.source e.outcome = route source outcome <;>
      simp_all [hits, selected, weight, Identifies] <;> omega

/-- Compare the independent positive exports for exactly this request to
the chosen-commitment getter. This finite numerical check certifies
logical branch identity without reading the cash field. -/
theorem chosenIdentifies {route s es source outcome}
    (run : Execution route initial s es) :
    (getter s (route source outcome)).1 = weight (selected source outcome es) ↔
      Identifies route source outcome es := by
  change (s.branches _).chosen = _ ↔ _
  rw [(fromDeployment run).2.1 _]
  exact (weights (positiveExports run)).2

theorem grossFromChosen {route s es source outcome f}
    (run : Execution route initial s es) (snapshot : s.frozen source = some f)
    (chosen : (getter s (route source outcome)).1 = weight (selected source outcome es)) :
    (getter s (route source outcome)).2 = gross f (weight (selected source outcome es)) :=
  congrArg Prod.snd (outcomeGetter run ((chosenIdentifies run).mp chosen) snapshot)

theorem exactOutcomeIff {route s es source outcome f}
    (run : Execution route initial s es) (snapshot : s.frozen source = some f) :
    getter s (route source outcome) =
      (weight (selected source outcome es), gross f (weight (selected source outcome es))) ↔
      Identifies route source outcome es := by
  constructor
  · intro read
    exact (chosenIdentifies run).mp (congrArg Prod.fst read)
  · intro identified
    exact outcomeGetter run identified snapshot

end CashAllocation.BranchAttribution
