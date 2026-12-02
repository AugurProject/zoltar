import Inv12

namespace Inv12.Choices

set_option autoImplicit false

abbrev Child := Nat

structure Choice where
  child : Child
  rep : Nat
  commitment : Nat

structure State where
  chosen : Child → Nat
  backing : Child → Nat
  gross : Child → Nat
  assigned : Nat
  -- Ghost enumeration. Solidity stores only the mappings and assigned cash.
  children : List Child

def initial : State := ⟨fun _ => 0, fun _ => 0, fun _ => 0, 0, []⟩

def write (read : Child → Nat) (child : Child) (value : Nat) : Child → Nat :=
  fun key => if key = child then value else read key

def step (cash frozen : Nat) (state : State) (choice : Choice) : State :=
  let key := choice.child
  let prior := state.chosen key
  let chosen := addChoice prior choice.commitment
  let gross := grossCash cash chosen frozen
  { chosen := write state.chosen key chosen
    backing := write state.backing key (state.backing key + choice.rep)
    gross := write state.gross key gross
    assigned := assignDelta state.assigned (state.gross key) gross
    children := if prior = 0 then key :: state.children else state.children }

def run (cash frozen : Nat) (choices : List Choice) : State :=
  choices.foldl (step cash frozen) initial

private theorem sum_write {keys : List Child} (distinct : keys.Nodup)
    (read : Child → Nat) (key : Child) (value : Nat) :
    (keys.map (write read key value)).sum + (if key ∈ keys then read key else 0) =
      (keys.map read).sum + (if key ∈ keys then value else 0) := by
  induction keys with
  | nil => simp
  | cons head tail ih =>
    obtain ⟨fresh, tailDistinct⟩ := List.nodup_cons.mp distinct
    by_cases same : head = key
    · subst head
      simp [fresh] at ih
      have unchanged := ih tailDistinct
      simp [write, fresh]
      omega
    · have updated := ih tailDistinct
      simp [write, same, Ne.symm same]
      omega

private theorem sum_step (state : State) (key : Child)
    (support : ∀ child, child ∈ state.children ↔ 0 < state.chosen child)
    (distinct : state.children.Nodup) (read : Child → Nat) (value : Nat)
    (empty : state.chosen key = 0 → read key = 0) :
    ((if state.chosen key = 0 then key :: state.children else state.children).map
      (write read key value)).sum + read key = (state.children.map read).sum + value := by
  have update := sum_write distinct read key value
  by_cases zero : state.chosen key = 0
  · have absent : key ∉ state.children := by simp [support, zero]
    simp [absent] at update
    simp [zero, write, empty zero, update, Nat.add_comm]
  · have present : key ∈ state.children := (support key).mpr (Nat.pos_of_ne_zero zero)
    simpa [zero, present] using update

structure Totals (cash frozen : Nat) (choices : List Choice) (state : State) : Prop where
  distinct : state.children.Nodup
  complete : ∀ key, key ∈ state.children ↔ key ∈ choices.map Choice.child
  support : ∀ key, key ∈ state.children ↔ 0 < state.chosen key
  chosenAt : ∀ key, state.chosen key =
    ((choices.filter fun choice => choice.child == key).map Choice.commitment).sum
  backingAt : ∀ key, state.backing key =
    ((choices.filter fun choice => choice.child == key).map Choice.rep).sum
  grossAt : ∀ key, state.gross key = grossCash cash (state.chosen key) frozen
  chosenTotal : (state.children.map state.chosen).sum = (choices.map Choice.commitment).sum
  backingTotal : (state.children.map state.backing).sum = (choices.map Choice.rep).sum
  assignedTotal : state.assigned = assignedTotal cash frozen (state.children.map state.chosen)

private theorem totals_step {cash frozen : Nat} {choices : List Choice} {state : State}
    (prior : Totals cash frozen choices state) (choice : Choice)
    (positive : 0 < choice.commitment) :
    Totals cash frozen (choices ++ [choice]) (step cash frozen state choice) := by
  have support : ∀ key, key ∈ (step cash frozen state choice).children ↔
      0 < (step cash frozen state choice).chosen key := by
    intro key
    by_cases same : key = choice.child
    · subst key
      by_cases zero : state.chosen choice.child = 0
      · simpa [step, write, addChoice, zero] using positive
      · simp [step, write, addChoice, zero, prior.support]
        omega
    · by_cases zero : state.chosen choice.child = 0 <;>
        simp [step, write, same, zero, prior.support]
  have chosenSum := sum_step state choice.child prior.support prior.distinct state.chosen
    (addChoice (state.chosen choice.child) choice.commitment) id
  have backingSum := sum_step state choice.child prior.support prior.distinct state.backing
    (state.backing choice.child + choice.rep) (by
      intro zero
      have absent : choice.child ∉ choices.map Choice.child := by
        rw [← prior.complete, prior.support, zero]
        simp
      rw [prior.backingAt]
      have empty : choices.filter (fun item => item.child == choice.child) = [] := by
        apply List.filter_eq_nil_iff.mpr
        intro item member
        intro same
        exact absent (List.mem_map.mpr ⟨item, member, beq_iff_eq.mp same⟩)
      simp [empty])
  have grossSum := sum_step state choice.child prior.support prior.distinct state.gross
    (grossCash cash (addChoice (state.chosen choice.child) choice.commitment) frozen) (by
      intro zero
      simp [prior.grossAt, zero, grossCash])
  have grossAt : ∀ key, (step cash frozen state choice).gross key =
      grossCash cash ((step cash frozen state choice).chosen key) frozen := by
    intro key
    by_cases same : key = choice.child <;> simp [step, write, same, prior.grossAt]
  refine ⟨?_, ?_, support, ?_, ?_, grossAt, ?_, ?_, ?_⟩
  · by_cases zero : state.chosen choice.child = 0
    · simp [step, zero, prior.distinct, prior.support]
    · simp [step, zero, prior.distinct]
  · intro key
    by_cases same : key = choice.child
    · subst key
      rw [support]
      simp [step, write, addChoice]
      omega
    · by_cases zero : state.chosen choice.child = 0 <;>
        simp [step, zero, same, prior.complete]
  · intro key
    by_cases same : key = choice.child
    · subst key
      simp [step, write, prior.chosenAt, addChoice, List.sum_append_nat]
    · simp [step, write, same, Ne.symm same, prior.chosenAt]
  · intro key
    by_cases same : key = choice.child
    · subst key
      simp [step, write, prior.backingAt, List.sum_append_nat]
    · simp [step, write, same, Ne.symm same, prior.backingAt]
  · simp only [step, addChoice] at chosenSum ⊢
    rw [prior.chosenTotal] at chosenSum
    simp [List.sum_append_nat]
    omega
  · simp only [step] at backingSum ⊢
    rw [prior.backingTotal] at backingSum
    simp [List.sum_append_nat]
    omega
  · have sumGross (s : State)
        (atKey : ∀ key, s.gross key = grossCash cash (s.chosen key) frozen) :
        (s.children.map s.gross).sum = assignedTotal cash frozen (s.children.map s.chosen) := by
      rw [assignedTotal, List.map_map]
      congr 2
      exact funext atKey
    change ((step cash frozen state choice).children.map (step cash frozen state choice).gross).sum +
      state.gross choice.child = _ at grossSum
    rw [sumGross _ grossAt, sumGross _ prior.grossAt, ← prior.assignedTotal] at grossSum
    have monotone : state.gross choice.child ≤
        grossCash cash (addChoice (state.chosen choice.child) choice.commitment) frozen := by
      rw [prior.grossAt]
      exact Nat.div_le_div_right (Nat.mul_le_mul_left _ (Nat.le_add_right _ _))
    simp only [step, assignDelta]
    -- Keep the updated state's enumeration folded while applying the delta identity.
    change state.assigned + (_ - state.gross choice.child) =
      assignedTotal cash frozen ((step cash frozen state choice).children.map
        (step cash frozen state choice).chosen)
    omega

theorem totals_from_initial (cash frozen : Nat) (choices : List Choice)
    (positive : ∀ choice ∈ choices, 0 < choice.commitment) :
    Totals cash frozen choices (run cash frozen choices) := by
  suffices ∀ reversed : List Choice,
      (∀ choice ∈ reversed.reverse, 0 < choice.commitment) →
      Totals cash frozen reversed.reverse (run cash frozen reversed.reverse) by
    simpa using this choices.reverse (by simpa using positive)
  intro reversed
  induction reversed with
  | nil =>
    intro _
    constructor <;> simp [run, initial, grossCash, assignedTotal]
  | cons choice rest ih =>
    intro positive
    simp only [List.reverse_cons] at positive ⊢
    rw [show run cash frozen (rest.reverse ++ [choice]) =
      step cash frozen (run cash frozen rest.reverse) choice by simp [run, List.foldl_append]]
    exact totals_step (ih fun item member => positive item (List.mem_append_left _ member))
      choice (positive choice (by simp))

/-- The count increases exactly at a child's first successful positive choice. -/
theorem count_after_choice (cash frozen : Nat) (choices : List Choice) (choice : Choice)
    (positive : ∀ item ∈ choices, 0 < item.commitment) :
    (run cash frozen (choices ++ [choice])).children.length =
      (run cash frozen choices).children.length +
        if choice.child ∈ choices.map Choice.child then 0 else 1 := by
  have totals := totals_from_initial cash frozen choices positive
  have present := (totals.complete choice.child).symm.trans (totals.support choice.child)
  simp only [run, List.foldl_append, List.foldl_cons, List.foldl_nil, step]
  change (if (run cash frozen choices).chosen choice.child = 0 then
    choice.child :: (run cash frozen choices).children else
    (run cash frozen choices).children).length = _
  simp only [present]
  by_cases zero : (run cash frozen choices).chosen choice.child = 0
  · simp [zero] <;> rfl
  · simp [zero, Nat.pos_of_ne_zero zero] <;> rfl

/-- The accounting premise is the sum of successful exports. The enumeration is derived
    by the keyed execution and contains every selected child exactly once. -/
theorem dust_from_initial (cash frozen : Nat) (choices : List Choice)
    (positive : ∀ choice ∈ choices, 0 < choice.commitment)
    (frozenPositive : 0 < frozen) (full : (choices.map Choice.commitment).sum = frozen) :
    let state := run cash frozen choices
    state.assigned ≤ cash ∧ neutralCash cash state.assigned ≤ state.children.length - 1 := by
  let state := run cash frozen choices
  have totals := totals_from_initial cash frozen choices positive
  have chosen : (state.children.map state.chosen).sum = frozen := totals.chosenTotal.trans full
  have nonempty : 0 < (state.children.map state.chosen).length := by
    cases h : state.children with
    | nil => simp [h] at chosen; omega
    | cons head tail => simp
  simpa [state, totals.assignedTotal] using
    fully_chosen_floor_dust cash frozen (state.children.map state.chosen) frozenPositive nonempty chosen

-- Two distinct keys, three positive exports, and one raw unit of dust.
theorem repeated_child_example :
    let state := run 5 4 [⟨7, 10, 1⟩, ⟨9, 20, 1⟩, ⟨7, 30, 2⟩]
    state.children.length = 2 ∧ state.chosen 7 = 3 ∧ state.backing 7 = 40 ∧
      state.gross 7 = 3 ∧ state.gross 9 = 1 ∧ state.assigned = 4 ∧
      neutralCash 5 state.assigned = 1 := by decide

-- A positive choice can leave the child's rounded cash share at zero.
theorem zero_gross_example :
    let state := run 1 4 [⟨7, 10, 1⟩]
    state.children.length = 1 ∧ state.gross 7 = 0 ∧ state.assigned = 0 := by decide

#print axioms totals_from_initial
#print axioms count_after_choice
#print axioms repeated_child_example
#print axioms zero_gross_example
#print axioms dust_from_initial

end Inv12.Choices
