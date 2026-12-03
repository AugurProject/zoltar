import Std

namespace CashAllocation

abbrev Source := Nat
abbrev Child := Nat
abbrev Owner := Nat
abbrev Outcome := Nat
abbrev Route := Source → Outcome → Child

structure Snapshot where
  cash : Nat
  commitment : Nat

/-- Reads at their respective cuts in the first successful freeze. -/
structure FreezeReads where
  sealedBookCash : Nat
  activeRoot : Nat
  currentRoot : Nat
  nextRoot : Nat

def FreezeReads.snapshot (r : FreezeReads) : Snapshot :=
  ⟨r.sealedBookCash, r.activeRoot + r.currentRoot + r.nextRoot⟩

/-- The selected fields of the actual export return, after owner settlement. -/
structure Export where
  source : Source
  owner : Owner
  outcome : Outcome
  commitment : Nat
  deriving DecidableEq

structure Branch where
  chosen : Nat
  cash : Nat

structure State where
  frozen : Source → Option Snapshot
  branches : Child → Branch
  recorded : Source × Owner → Bool

def initial : State :=
  ⟨fun _ => none, fun _ => ⟨0, 0⟩, fun _ => false⟩

def set [DecidableEq α] (f : α → β) (key : α) (value : β) : α → β :=
  fun query => if query = key then value else f query

def freeze (s : State) (source : Source) (r : FreezeReads) : State :=
  {s with frozen := set s.frozen source (some ((s.frozen source).getD r.snapshot))}

def gross (f : Snapshot) (k : Nat) : Nat := f.cash * k / f.commitment

def writeChoice (route : Route) (s : State) (e : Export) (f : Snapshot) : State :=
  let key := route e.source e.outcome
  let k := (s.branches key).chosen + e.commitment
  {s with
    branches := set s.branches key ⟨k, gross f k⟩
    recorded := set s.recorded (e.source, e.owner) true}

/-- Effects at the coordinator's allocation fields. A choice is published only
    after the entire call, including the import of the returned position, commits. -/
inductive Step (route : Route) : State → State → List Export → Prop where
  | freeze (s source reads) : Step route s (freeze s source reads) []
  | choose (s e f)
      (snapshot : s.frozen e.source = some f)
      (fresh : s.recorded (e.source, e.owner) = false)
      (positive : 0 < f.commitment)
      (exportPositive : 0 < e.commitment) :
      Step route s (writeChoice route s e f) [e]
  | frame (s) : Step route s s []

/-- A call frame can sequence writer cuts and inner calls. Reverting any
    enclosing frame discards all the projected writes and exports inside it. -/
inductive Execution (route : Route) : State → State → List Export → Prop where
  | empty (s) : Execution route s s []
  | step {s t es} : Step route s t es → Execution route s t es
  | seq {s t u xs ys} :
      Execution route s t xs → Execution route t u ys → Execution route s u (xs ++ ys)
  | rollback {s t es} : Execution route s t es → Execution route s s []

theorem firstFreeze (s : State) (source : Source) (reads : FreezeReads)
    (fresh : s.frozen source = none) :
    (freeze s source reads).frozen source = some reads.snapshot := by
  simp [freeze, set, fresh]

theorem frozenPersists {route s t es source f} (run : Execution route s t es)
    (seen : s.frozen source = some f) : t.frozen source = some f := by
  induction run with
  | empty | rollback => exact seen
  | seq _ _ ih₁ ih₂ => exact ih₂ (ih₁ seen)
  | step step =>
    cases step with
    | freeze key r =>
      by_cases h : source = key
      · subst key
        simp [freeze, set, seen]
      · simp [freeze, set, h, seen]
    | choose => exact seen
    | frame => exact seen

def hits (route : Route) (key : Child) (es : List Export) : List Export :=
  es.filter (fun e => route e.source e.outcome == key)

def weight (es : List Export) : Nat := (es.map Export.commitment).sum

def belongs (route : Route) (key : Child) (source : Source) (es : List Export) : Prop :=
  ∀ e ∈ es, route e.source e.outcome = key → e.source = source

def Accounting (route : Route) (s : State) (es : List Export) : Prop :=
  (∀ e ∈ es, ∃ f, s.frozen e.source = some f) ∧
  (∀ key, (s.branches key).chosen = weight (hits route key es)) ∧
  (∀ key, hits route key es = [] → (s.branches key).cash = 0) ∧
  (∀ key source f, belongs route key source es → s.frozen source = some f →
    (s.branches key).cash = gross f (weight (hits route key es)))

private theorem weightAppend (xs ys : List Export) :
    weight (xs ++ ys) = weight xs + weight ys := by
  simp [weight, List.sum_append_nat]

private theorem noHits {route key source es} {s : State}
    (sealed : ∀ e ∈ es, ∃ f, s.frozen (Export.source e) = some f)
    (same : belongs route key source es) (fresh : s.frozen source = none) :
    hits route key es = [] := by
  apply List.eq_nil_iff_forall_not_mem.mpr
  intro e member
  have ⟨inList, atKey⟩ := List.mem_filter.mp member
  have hs := same e inList (by simpa using atKey)
  obtain ⟨f, hf⟩ := sealed e inList
  rw [hs, fresh] at hf
  contradiction

private theorem accountingStep {route s t xs ys} (step : Step route s t ys)
    (before : Accounting route s xs) : Accounting route t (xs ++ ys) := by
  obtain ⟨sealed, chosen, zero, cash⟩ := before
  cases step with
  | frame => simpa [Accounting] using And.intro sealed ⟨chosen, zero, cash⟩
  | freeze source reads =>
    simp only [List.append_nil]
    refine ⟨?_, chosen, zero, ?_⟩
    · intro e mem
      obtain ⟨f, hf⟩ := sealed e mem
      exact ⟨f, frozenPersists (.step (.freeze s source reads) : Execution route ..) hf⟩
    · intro key parent f same post
      by_cases h : parent = source
      · subst parent
        cases pre : s.frozen source with
        | some old =>
          have eq : old = f := by simpa [freeze, set, pre] using post
          exact cash key source f same (eq ▸ pre)
        | none =>
          have empty := noHits sealed same pre
          simpa [empty, weight, gross] using zero key empty
      · exact cash key parent f same (by simpa [freeze, set, h] using post)
  | choose e f hf _ _ _ =>
    rename_i s
    have onKey (key : Child) (h : key = route e.source e.outcome) :
        hits route key (xs ++ [e]) = hits route key xs ++ [e] := by
      simp [hits, h]
    have offKey (key : Child) (h : key ≠ route e.source e.outcome) :
        hits route key (xs ++ [e]) = hits route key xs := by
      simp [hits, Ne.symm h]
    refine ⟨?_, ?_, ?_, ?_⟩
    · intro x mem
      rcases List.mem_append.mp mem with old | new
      · exact sealed x old
      · obtain rfl : x = e := by simpa using new
        exact ⟨f, hf⟩
    · intro key
      by_cases h : key = route e.source e.outcome
      · rw [onKey key h, weightAppend]
        subst key
        simp [writeChoice, set, chosen, weight]
      · rw [offKey key h]
        simpa [writeChoice, set, h] using chosen key
    · intro key empty
      by_cases h : key = route e.source e.outcome
      · simp [onKey key h] at empty
      · simpa [writeChoice, set, h] using zero key (offKey key h ▸ empty)
    · intro key source snapshot same post
      have prior : belongs route key source xs :=
        fun x mem eq => same x (List.mem_append_left _ mem) eq
      by_cases h : key = route e.source e.outcome
      · have sourceEq := same e (by simp) h.symm
        subst source
        have eq : f = snapshot := Option.some.inj (hf.symm.trans post)
        subst snapshot
        rw [onKey key h, weightAppend]
        subst key
        simp [writeChoice, set, chosen, weight]
      · rw [offKey key h]
        simpa [writeChoice, set, h] using cash key source snapshot prior post

theorem accounting {route s t xs ys} (run : Execution route s t ys)
    (before : Accounting route s xs) : Accounting route t (xs ++ ys) := by
  induction run generalizing xs with
  | empty | rollback => simpa using before
  | step step => exact accountingStep step before
  | seq _ _ ih₁ ih₂ => simpa only [List.append_assoc] using ih₂ (ih₁ before)

theorem fromDeployment {route s es} (run : Execution route initial s es) :
    Accounting route s es := by
  have zero : Accounting route initial [] := by
    refine ⟨by simp, by simp [initial, hits, weight], by simp [initial], ?_⟩
    intro _ _ _ _ impossible
    contradiction
  simpa using accounting run zero

/-- The two relevant fields of the compiler-generated branches(key) getter. -/
def getter (s : State) (key : Child) : Nat × Nat :=
  ((s.branches key).chosen, (s.branches key).cash)

theorem getterAllocation {route s es key source f}
    (run : Execution route initial s es) (same : belongs route key source es)
    (snapshot : s.frozen source = some f) :
    getter s key = (weight (hits route key es), gross f (weight (hits route key es))) := by
  have h := fromDeployment run
  exact Prod.ext (h.2.1 key) (h.2.2.2 key source f same snapshot)

/-- Freeze and all other framed effects preserve rows when no choice commits. -/
theorem noChoiceFrame {route s t} (run : Execution route s t []) :
    t.branches = s.branches := by
  generalize hempty : ([] : List Export) = es at run
  induction run with
  | empty | rollback => rfl
  | seq _ _ left right =>
    have ⟨hl, hr⟩ := List.append_eq_nil_iff.mp hempty.symm
    exact (right hr.symm).trans (left hl.symm)
  | step step =>
    cases step with
    | freeze | frame => rfl
    | choose => contradiction

/-- The event value on the emitting path of _start. This read follows the
    started flag write and migration and auction-or-burn calls. -/
def startOperand (s : State) (key : Child) : Child × Nat := (key, (getter s key).2)

theorem startAllocation {route s t es key source f}
    (run : Execution route initial s es) (startPrefix : Execution route s t [])
    (same : belongs route key source es) (snapshot : s.frozen source = some f) :
    startOperand t key = (key, gross f (weight (hits route key es))) := by
  have branchFrame := noChoiceFrame startPrefix
  simp [startOperand, getter, branchFrame, (fromDeployment run).2.2.2 key source f same snapshot]

def subtotals (groups : List (List Export)) : Nat := (groups.map weight).sum

private theorem flattenWeight (groups : List (List Export)) :
    weight groups.flatten = subtotals groups := by
  induction groups with
  | nil => rfl
  | cons _ _ ih => simp [subtotals, weightAppend, ih]

private theorem permWeight {xs ys : List Export} (perm : xs.Perm ys) : weight xs = weight ys :=
  by
  induction perm with
  | nil => rfl
  | cons e _ ih => simp [weight, show (List.map Export.commitment _).sum = _ from ih]
  | swap x y rest => simp [weight, Nat.add_left_comm]
  | trans _ _ left right => exact left.trans right

theorem grouping {route s es key source f groups}
    (run : Execution route initial s es) (same : belongs route key source es)
    (snapshot : s.frozen source = some f) (groupsOfChoices : groups.flatten.Perm (hits route key es)) :
    getter s key = (subtotals groups, gross f (subtotals groups)) := by
  rw [getterAllocation run same snapshot, ← permWeight groupsOfChoices, flattenWeight]

theorem reordering {route s t es other key source f}
    (left : Execution route initial s es) (right : Execution route initial t other)
    (leftSource : belongs route key source es) (rightSource : belongs route key source other)
    (leftSeal : s.frozen source = some f) (rightSeal : t.frozen source = some f)
    (sameChoices : (hits route key es).Perm (hits route key other)) :
    getter s key = getter t key := by
  rw [getterAllocation left leftSource leftSeal, getterAllocation right rightSource rightSeal,
    permWeight sameChoices]

/-- The request alone does not carry a weight. From a common live owner
    snapshot, the source read supplies the same weight for each request. -/
def request (e : Export) : Source × Owner × Outcome := (e.source, e.owner, e.outcome)

theorem requestReordering {route s t es other key source f}
    (left : Execution route initial s es) (right : Execution route initial t other)
    (leftSource : belongs route key source es) (rightSource : belongs route key source other)
    (leftSeal : s.frozen source = some f) (rightSeal : t.frozen source = some f)
    (commitment : Source × Owner × Outcome → Nat)
    (fromSnapshot : ∀ e ∈ hits route key es ++ hits route key other,
      e.commitment = commitment (request e))
    (sameRequests : ((hits route key es).map request).Perm ((hits route key other).map request)) :
    getter s key = getter t key := by
  apply reordering left right leftSource rightSource leftSeal rightSeal
  let restore : Source × Owner × Outcome → Export :=
    fun r => ⟨r.1, r.2.1, r.2.2, commitment r⟩
  have recover (e : Export) (mem : e ∈ hits route key es ++ hits route key other) :
      restore (request e) = e := by
    cases e
    simp only [restore, request, Export.mk.injEq, true_and]
    exact (fromSnapshot _ mem).symm
  have lifted := sameRequests.map restore
  rw [List.map_map, List.map_map, Function.comp_def,
    List.map_congr_left (fun e mem => recover e (List.mem_append_left _ mem)),
    List.map_congr_left (fun e mem => recover e (List.mem_append_right _ mem))] at lifted
  simpa using lifted

theorem groupedStart {route s t es key source f groups}
    (run : Execution route initial s es) (startPrefix : Execution route s t [])
    (same : belongs route key source es) (snapshot : s.frozen source = some f)
    (groupsOfChoices : groups.flatten.Perm (hits route key es)) :
    startOperand t key = (key, gross f (subtotals groups)) := by
  rw [startAllocation run startPrefix same snapshot, ← permWeight groupsOfChoices, flattenWeight]

theorem reorderedStart {route s t s' t' es other key source f}
    (left : Execution route initial s es) (right : Execution route initial t other)
    (leftStart : Execution route s s' []) (rightStart : Execution route t t' [])
    (leftSource : belongs route key source es) (rightSource : belongs route key source other)
    (leftSeal : s.frozen source = some f) (rightSeal : t.frozen source = some f)
    (sameChoices : (hits route key es).Perm (hits route key other)) :
    startOperand s' key = startOperand t' key := by
  rw [startAllocation left leftStart leftSource leftSeal,
    startAllocation right rightStart rightSource rightSeal, permWeight sameChoices]

/-- Local identity for the committed exports at the queried branch key. -/
def Identifies (route : Route) (source : Source) (outcome : Outcome) (es : List Export) : Prop :=
  ∀ e ∈ es, route e.source e.outcome = route source outcome →
    e.source = source ∧ e.outcome = outcome

def selected (source : Source) (outcome : Outcome) (es : List Export) : List Export :=
  es.filter (fun e => e.source == source && e.outcome == outcome)

private theorem selectedHits {route source outcome es} (id : Identifies route source outcome es) :
    hits route (route source outcome) es = selected source outcome es := by
  unfold hits selected
  apply List.filter_congr
  intro e mem
  change (route e.source e.outcome == route source outcome) = ((e.source == source) && (e.outcome == outcome))
  by_cases h : route e.source e.outcome = route source outcome
  · obtain ⟨hs, ho⟩ := id e mem h
    simp [hs, ho]
  · rw [beq_eq_false_iff_ne.mpr h]
    by_cases hs : e.source = source
    · have ho : e.outcome ≠ outcome := fun he => h (by rw [hs, he])
      simp [hs, ho]
    · simp [hs]

theorem outcomeGetter {route s es source outcome f}
    (run : Execution route initial s es) (id : Identifies route source outcome es)
    (snapshot : s.frozen source = some f) :
    let k := weight (selected source outcome es)
    getter s (route source outcome) = (k, gross f k) := by
  simpa only [← selectedHits id] using
    getterAllocation run (fun e m h => (id e m h).1) snapshot

theorem outcomeStart {route s t es source outcome f}
    (run : Execution route initial s es) (startPrefix : Execution route s t [])
    (id : Identifies route source outcome es) (snapshot : s.frozen source = some f) :
    startOperand t (route source outcome) =
      (route source outcome, gross f (weight (selected source outcome es))) := by
  simpa only [← selectedHits id] using
    startAllocation run startPrefix (fun e m h => (id e m h).1) snapshot

theorem outcomeGrouping {route s es source outcome f groups}
    (run : Execution route initial s es) (id : Identifies route source outcome es)
    (snapshot : s.frozen source = some f)
    (grouped : groups.flatten.Perm (selected source outcome es)) :
    getter s (route source outcome) = (subtotals groups, gross f (subtotals groups)) := by
  rw [outcomeGetter run id snapshot, ← permWeight grouped, flattenWeight]

theorem outcomeReordering {route s t es other source outcome f}
    (left : Execution route initial s es) (right : Execution route initial t other)
    (lid : Identifies route source outcome es) (rid : Identifies route source outcome other)
    (lf : s.frozen source = some f) (rf : t.frozen source = some f)
    (choices : (selected source outcome es).Perm (selected source outcome other)) :
    getter s (route source outcome) = getter t (route source outcome) := by
  rw [outcomeGetter left lid lf, outcomeGetter right rid rf, permWeight choices]

#print axioms outcomeGrouping
#print axioms outcomeReordering

-- An abstract routing function may send two outcomes to one storage key.
-- Source-only accounting remains applicable to the combined commitment.
example :
    let route : Route := fun _ _ => 7
    let a : Export := ⟨1, 2, 0, 3⟩
    let b : Export := ⟨1, 3, 1, 4⟩
    let es := [a, b]
    belongs route 7 1 es ∧ weight (hits route 7 es) = 7 ∧
      weight (selected 1 0 es) = 3 ∧ ¬ Identifies route 1 0 es := by
  dsimp only
  refine ⟨?_, rfl, rfl, ?_⟩
  · intro e mem _
    simp only [List.mem_cons, List.not_mem_nil, or_false] at mem
    rcases mem with rfl | rfl <;> rfl
  · intro h
    have wrong := (h ⟨1, 3, 1, 4⟩ (by simp) rfl).2
    contradiction

#print axioms outcomeGetter
#print axioms outcomeStart

#print axioms firstFreeze
#print axioms frozenPersists
#print axioms fromDeployment
#print axioms getterAllocation
#print axioms noChoiceFrame
#print axioms startAllocation
#print axioms grouping
#print axioms reordering
#print axioms requestReordering
#print axioms groupedStart
#print axioms reorderedStart

end CashAllocation
