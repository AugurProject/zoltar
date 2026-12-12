import BranchCount

namespace Inv12.RowOrder
open CashAllocation Inv12.FullChoice Inv12.BranchCount

/-- At each source choice, inspect the previous writers on its particular row. -/
def Ordered (r : Route) (src : Source) (prior future : List Export) : Prop :=
  ∀ xs e ys, future = xs ++ e :: ys → e.source = src →
    belongs r (r e.source e.outcome) src (prior ++ xs)

private theorem ownHits {r k src es} (ok : belongs r k src es) :
    hits r k (sourceExports src es) = hits r k es := by
  induction es with
  | nil => rfl
  | cons e es ih =>
    have tail := ih (fun h mem key => ok h (by simp [mem]) key)
    by_cases atKey : r e.source e.outcome = k
    · have own := ok e (by simp) atKey
      simp_all [hits, sourceExports]
    · by_cases own : e.source = src <;>
        simp_all [hits, sourceExports]

private theorem actualChoice {r s t e} (st : Step r s t [e]) :
    ∃ f, s.frozen e.source = some f ∧ s.recorded (e.source, e.owner) = false ∧
      0 < f.commitment ∧ 0 < e.commitment ∧ t = writeChoice r s e f := by
  generalize he : [e] = es at st
  cases st with
  | frame | freeze => simp at he
  | choose row f snap fresh den pos =>
    obtain rfl : e = row := by simpa using he
    exact ⟨f, snap, fresh, den, pos, rfl⟩

/-- Compare each physical source credit with the credit computed from just the
    source's exported weight on that row, at that point in the history. -/
def Credits (rel : Nat → Nat → Prop) (r : Route) (src : Source)
    (prior future : List Export) : Prop :=
  ∀ xs e ys, future = xs ++ e :: ys → e.source = src →
    ∀ s f, Frames r deployed s (prior ++ xs) → s.allocation.frozen src = some f →
      let key := r e.source e.outcome
      let row := s.allocation.branches key
      let own := weight (hits r key (sourceExports src (prior ++ xs)))
      rel (gross f (row.chosen + e.commitment) - row.cash)
        (gross f (own + e.commitment) - gross f own)

theorem orderedCredits {r src prior es} (order : Ordered r src prior es) :
    Credits Eq r src prior es := by
  intro xs e ys split own s f history snap
  have attrib := order xs e ys split own
  have get := getterAllocation (project history) attrib snap
  have chosen := congrArg Prod.fst get
  have cash := congrArg Prod.snd get
  simp only [getter] at chosen cash
  simp only [ownHits attrib, chosen, cash]

private def Agree (rel : Nat → Nat → Prop) (src : Source) (s shadow : Ledger) : Prop :=
  s.allocation.frozen src = shadow.allocation.frozen src ∧
  (∀ owner, s.allocation.recorded (src, owner) = shadow.allocation.recorded (src, owner)) ∧
  rel (s.assigned src) (shadow.assigned src)

private theorem simulate {rel : Nat → Nat → Prop}
    (add : ∀ {a b c d}, rel a b → rel c d → rel (a+c) (b+d)) {r s t es src} (run : Frames r s t es) {prior shadow}
    (history : Frames r deployed s prior)
    (shadowPrefix : Frames r deployed shadow (sourceExports src prior))
    (before : Agree rel src s shadow) (order : Credits rel r src prior es) :
    ∃ closing, Frames r deployed closing (sourceExports src (prior ++ es)) ∧ Agree rel src t closing := by
  induction run generalizing prior shadow with
  | rollback => exact ⟨shadow, by simpa using shadowPrefix, before⟩
  | @group _ _ _ xs ys leftRun _ left right =>
    obtain ⟨mid, midRun, midAgree⟩ := left history shadowPrefix before (by
      intro a e b split own
      exact order a e (b ++ ys) (by simp [split, List.append_assoc]) own)
    obtain ⟨last, lastRun, lastAgree⟩ := right (.group history leftRun) midRun midAgree (by
      intro a e b split own
      simpa [List.append_assoc] using order (xs ++ a) e b (by simp [split, List.append_assoc]) own)
    exact ⟨last, by simpa [List.append_assoc] using lastRun, lastAgree⟩
  | cut effect =>
    cases effect with
    | frame | firstFund => exact ⟨shadow, by simpa using shadowPrefix, before⟩
    | freeze who reads =>
      refine ⟨{shadow with allocation := freeze shadow.allocation who reads}, ?_, ?_⟩
      · simpa using Frames.group shadowPrefix (.cut (.freeze shadow who reads))
      · obtain ⟨snap, recorded, assigned⟩ := before
        refine ⟨?_, recorded, assigned⟩
        by_cases same : src = who
        · subst who
          simp [freeze, CashAllocation.set, snap]
        · simpa [freeze, CashAllocation.set, same] using snap
    | choose e f step fits =>
      rename_i s
      obtain ⟨snap, recorded, assigned⟩ := before
      by_cases own : e.source = src
      · subst src
        obtain ⟨g, frozen, fresh, den, pos, update⟩ := actualChoice step
        let key := r e.source e.outcome
        have comparison := order [] e [] rfl rfl s g (by simpa using history) frozen
        have right := getterAllocation (project shadowPrefix) (key := key)
          (fun h mem _ => beq_iff_eq.mp (List.mem_filter.mp mem).2) (snap ▸ frozen)
        have chosen := congrArg Prod.fst right
        have cash := congrArg Prod.snd right
        simp only [getter] at chosen cash
        have step' : Step r shadow.allocation (writeChoice r shadow.allocation e g) [e] :=
          .choose _ _ _ (snap ▸ frozen) ((recorded _).symm.trans fresh) den pos
        have fits' : (shadow.allocation.branches key).cash ≤
            ((writeChoice r shadow.allocation e g).branches key).cash :=
          by
            simp only [writeChoice, CashAllocation.set, key]
            change (shadow.allocation.branches key).cash ≤ gross g ((shadow.allocation.branches key).chosen + _)
            rw [cash, chosen]
            exact Nat.div_le_div_right (Nat.mul_le_mul_left _ (Nat.le_add_right _ _))
        refine ⟨assignChoice r shadow e g, ?_, snap, ?_, ?_⟩
        · simpa [sourceExports] using Frames.group shadowPrefix (.cut (.choose _ _ _ step' fits'))
        · intro owner
          by_cases eq : owner = e.owner <;> simp [assignChoice, writeChoice, CashAllocation.set, eq, recorded]
        · simp only [assignChoice, CashAllocation.set]
          change rel (s.assigned e.source + (_ - (s.allocation.branches key).cash))
            (shadow.assigned e.source + (_ - (shadow.allocation.branches key).cash))
          apply add assigned
          rw [update]
          simp only [List.append_nil] at comparison
          dsimp [key] at chosen cash
          simp [writeChoice, CashAllocation.set, key, chosen, cash]
          exact comparison
      · refine ⟨shadow, by simpa [sourceExports, own] using shadowPrefix, snap, ?_, ?_⟩
        · intro owner
          simpa [assignChoice, writeChoice, CashAllocation.set, Ne.symm own] using recorded owner
        · simpa [assignChoice, CashAllocation.set, Ne.symm own] using assigned

private theorem comparedBound {rel : Nat → Nat → Prop}
    (add : ∀ {a b c d}, rel a b → rel c d → rel (a+c) (b+d))
    (zero : rel 0 0) {r s es src f} (run : Frames r deployed s es)
    (frozen : s.allocation.frozen src = some f) (covered : FullCoverage src f es)
    (nonempty : 0 < (outcomes src es).length) (credits : Credits rel r src [] es) :
    ∃ a, rel (s.assigned src) a ∧ a ≤ f.cash ∧ f.cash - a ≤ (keys r src es).length - 1 ∧
      f.cash - a ≤ (outcomes src es).length - 1 := by
  have empty : Frames r deployed deployed [] := .cut (.frame _)
  obtain ⟨shadow, sr, snap, _, assigned⟩ := simulate add run empty empty
    (show Agree rel src deployed deployed from ⟨rfl, fun _ => rfl, zero⟩) credits
  simp only [List.nil_append] at sr
  have twice : sourceExports src (sourceExports src es) = sourceExports src es := by
    simp [sourceExports, List.filter_filter]
  have outs : outcomes src (sourceExports src es) = outcomes src es := by simp [outcomes, twice]
  have ks : keys r src (sourceExports src es) = keys r src es := by simp [keys, outs]
  have bound := BranchCount.assigned_bound sr (snap ▸ frozen)
    (show FullCoverage src f _ by simpa [FullCoverage, twice] using covered)
    (outs ▸ nonempty) (single_source (fun e mem => beq_iff_eq.mp (List.mem_filter.mp mem).2))
  exact ⟨_, assigned, by simpa [outs, ks] using bound⟩

theorem assigned_bound {r s es src f} (run : Frames r deployed s es)
    (frozen : s.allocation.frozen src = some f) (covered : FullCoverage src f es)
    (nonempty : 0 < (outcomes src es).length) (order : Ordered r src [] es) :
    s.assigned src ≤ f.cash ∧ f.cash - s.assigned src ≤ (keys r src es).length - 1 ∧
      f.cash - s.assigned src ≤ (outcomes src es).length - 1 := by
  obtain ⟨_, rfl, bound⟩ := comparedBound (fun a b => by rw [a, b]) rfl run frozen covered
    nonempty (orderedCredits order)
  exact bound

/-- The extra committed weight on the physical row may be positive. Its floor
    at the source's exchange rate bounds the extra cash already on the row. -/
def WeightDominance (r : Route) (src : Source) (es : List Export) : Prop :=
  ∀ xs e ys, es = xs ++ e :: ys → e.source = src →
    ∀ s f, Frames r deployed s xs → s.allocation.frozen src = some f →
      let key := r e.source e.outcome
      let row := s.allocation.branches key
      let own := weight (hits r key (sourceExports src xs))
      ∃ extra, row.chosen = own + extra ∧ row.cash ≤ gross f own + gross f extra

theorem orderedDominance {r src es} (order : Ordered r src [] es) :
    WeightDominance r src es := by
  intro xs e ys split own s f history snap
  have attrib : belongs r (r e.source e.outcome) src xs := by simpa using order xs e ys split own
  have get := getterAllocation (project history) attrib snap
  have chosen := congrArg Prod.fst get
  have cash := congrArg Prod.snd get
  simp only [getter] at chosen cash
  exact ⟨0, by simp [ownHits attrib, chosen], by simp [ownHits attrib, cash, gross]⟩

theorem dominanceCredits {r src es} (dom : WeightDominance r src es) :
    Credits (· ≥ ·) r src [] es := by
  intro xs e ys split own s f history snap
  simp only [List.nil_append] at history ⊢
  let key := r e.source e.outcome
  let held := weight (hits r key (sourceExports src xs))
  obtain ⟨extra, count, ceiling⟩ := dom xs e ys split own s f history snap
  have super (a b : Nat) : gross f a + gross f b ≤ gross f (a + b) := by
    by_cases zero : f.commitment = 0
    · simp [gross, zero]
    · simp only [gross, Nat.mul_add]
      rw [Nat.add_div (Nat.pos_of_ne_zero zero)]
      omega
  have lower := super (held + e.commitment) extra
  change (s.allocation.branches key).chosen = held + extra at count
  change (s.allocation.branches key).cash ≤ gross f held + gross f extra at ceiling
  change gross f ((s.allocation.branches key).chosen + e.commitment) -
    (s.allocation.branches key).cash ≥ gross f (held + e.commitment) - gross f held
  rw [count, Nat.add_right_comm held extra e.commitment]
  omega

theorem dominance_funding_bound {r s es src f} (run : Frames r deployed s es)
    (frozen : s.allocation.frozen src = some f) (covered : FullCoverage src f es)
    (nonempty : 0 < (outcomes src es).length) (dom : WeightDominance r src es)
    (first : s.neutral src = none) (fits : s.assigned src ≤ f.cash) :
    Frames r deployed (fund s src f) es ∧ ∃ n, (fund s src f).neutral src = some n ∧
      n = f.cash - s.assigned src ∧ n ≤ (keys r src es).length - 1 ∧
      n ≤ (outcomes src es).length - 1 := by
  obtain ⟨a, lower, _, keyed, byOutcome⟩ := comparedBound (rel := (· ≥ ·))
    (fun h₁ h₂ => Nat.add_le_add h₁ h₂) (Nat.le_refl 0) run frozen covered nonempty
    (dominanceCredits dom)
  have funding := Frames.group run (.cut (.firstFund s src f frozen first fits))
  exact ⟨by simpa using funding, _, by simp [fund, CashAllocation.set], rfl, by omega, by omega⟩

#print axioms orderedDominance
#print axioms orderedCredits
#print axioms assigned_bound
#print axioms dominanceCredits
#print axioms dominance_funding_bound
end Inv12.RowOrder
