import SolidCore.Solidity.Checked

namespace Inv52

structure Node where
  timestamp : Nat := 0
  size : Nat := 0
  left : Nat := 0
  right : Nat := 0
  next : Nat := 0
  value : Nat := 0
  deriving DecidableEq, Repr

def emptyNode : Node := {}

structure Store where
  lastId : Nat
  nodes : Nat → Node

def LinksBelow (id : Nat) (node : Node) : Prop :=
  node.left < id ∧ node.right < id ∧ node.next < id

/-- Node zero and as-yet unallocated indices read as default storage.
    Every allocated index contains a nonzero value and only backward edges. -/
structure Valid (s : Store) : Prop where
  zero : s.nodes 0 = emptyNode
  fresh : ∀ i, s.lastId < i → s.nodes i = emptyNode
  allocated : ∀ i, 0 < i → i ≤ s.lastId →
    (s.nodes i).value ≠ 0 ∧ LinksBelow i (s.nodes i)

def empty : Store := ⟨0, fun _ => emptyNode⟩

theorem empty_valid : Valid empty := by
  constructor
  · rfl
  · intros; rfl
  · intro i hp hi
    change i ≤ 0 at hi
    omega

def joins (s : Store) (head : Nat) : Bool :=
  let first := s.nodes head
  first.next != 0 && first.size == (s.nodes first.next).size

theorem joins_iff (s : Store) (head : Nat) :
    joins s head = true ↔
      (s.nodes head).next ≠ 0 ∧
        (s.nodes head).size = (s.nodes (s.nodes head).next).size := by
  simp [joins, Bool.and_eq_true]

def newNode (s : Store) (head timestamp value : Nat) : Node :=
  let first := s.nodes head
  let second := s.nodes first.next
  if joins s head then
    ⟨timestamp, 1 + (first.size + second.size), head, first.next, second.next, value⟩
  else
    ⟨timestamp, 1, 0, 0, head, value⟩

def insert (s : Store) (node : Node) : Store :=
  ⟨s.lastId + 1, fun i => if i = s.lastId + 1 then node else s.nodes i⟩

/-- Normal return of the Solidity body with uint-typed arguments.
    The two checks on size represent the two checked uint48 additions. -/
def append (s : Store) (head timestamp value : Nat) : Option Store :=
  let first := s.nodes head
  let second := s.nodes first.next
  if value = 0 ∨ (head ≠ 0 ∧ timestamp ≤ first.timestamp) then none
  else if joins s head && decide (2^48 ≤ first.size + second.size) then none
  else if 2^48 ≤ (newNode s head timestamp value).size ∨ 2^64 ≤ s.lastId + 1 then none
  else some (insert s (newNode s head timestamp value))

theorem append_result {s t : Store} {head timestamp value : Nat}
    (h : append s head timestamp value = some t) :
    t = insert s (newNode s head timestamp value) ∧ value ≠ 0 := by
  simp only [append] at h
  split at h
  · contradiction
  · rename_i guard
    split at h
    · contradiction
    · split at h
      · contradiction
      · exact ⟨(Option.some.inj h).symm, fun hz => guard (Or.inl hz)⟩

theorem no_join_zero {s : Store} (hs : Valid s) : joins s 0 = false := by
  simp [joins, hs.zero, emptyNode]

theorem newNode_links {s : Store} (hs : Valid s) {head timestamp value : Nat}
    (hh : head ≤ s.lastId) : LinksBelow (s.lastId + 1) (newNode s head timestamp value) := by
  unfold newNode
  split
  · rename_i join
    have j : joins s head = true := by simpa using join
    have hpos : 0 < head := by
      by_contra hn
      have hz : head = 0 := by omega
      simp [hz, no_join_zero hs] at j
    have nextNonzero := ((joins_iff s head).mp j).1
    have nextPos : 0 < (s.nodes head).next := by omega
    have nextLt := (hs.allocated head hpos hh).2.2.2
    have nextNextLt := (hs.allocated _ nextPos (by omega)).2.2.2
    change head < _ ∧ (s.nodes head).next < _ ∧ (s.nodes (s.nodes head).next).next < _
    exact ⟨by omega, by omega, by omega⟩
  · change 0 < _ ∧ 0 < _ ∧ head < _
    exact ⟨by omega, by omega, by omega⟩

theorem newNode_value (s : Store) (head timestamp value : Nat) :
    (newNode s head timestamp value).value = value := by
  unfold newNode
  split <;> rfl

theorem append_valid {s t : Store} (hs : Valid s) {head timestamp value : Nat}
    (hh : head ≤ s.lastId) (h : append s head timestamp value = some t) : Valid t := by
  obtain ⟨rfl, hv⟩ := append_result h
  constructor
  · simpa [insert] using hs.zero
  · intro i hi
    change s.lastId + 1 < i at hi
    simpa [insert, show i ≠ s.lastId + 1 by omega] using hs.fresh i (by omega)
  · intro i hp hi
    change i ≤ s.lastId + 1 at hi
    by_cases he : i = s.lastId + 1
    · subst i
      simpa [insert, newNode_value] using And.intro hv (newNode_links hs hh (timestamp := timestamp) (value := value))
    · simpa [insert, he] using hs.allocated i hp (by omega)

theorem allocation {s t : Store} (hs : Valid s) {head timestamp value : Nat}
    (h : append s head timestamp value = some t) :
    t.lastId = s.lastId + 1 ∧
    s.nodes t.lastId = emptyNode ∧
    t.nodes t.lastId = newNode s head timestamp value ∧
    t.nodes t.lastId ≠ s.nodes t.lastId ∧
    ∀ i, i ≠ t.lastId → t.nodes i = s.nodes i := by
  obtain ⟨rfl, hv⟩ := append_result h
  have hf := hs.fresh (s.lastId + 1) (by omega)
  refine ⟨rfl, hf, by simp [insert], ?_, ?_⟩
  · simp [insert, hf]
    intro he
    have heValue := congrArg Node.value he
    simp [newNode_value, emptyNode, hv] at heValue
  · intro i hi
    change i ≠ s.lastId + 1 at hi
    simp [insert, hi]

theorem join_fields (s : Store) (head timestamp value : Nat) (h : joins s head = true) :
    newNode s head timestamp value =
      ⟨timestamp, 1 + ((s.nodes head).size + (s.nodes (s.nodes head).next).size),
        head, (s.nodes head).next, (s.nodes (s.nodes head).next).next, value⟩ := by
  simp [newNode, h]

theorem leaf_fields (s : Store) (head timestamp value : Nat) (h : joins s head = false) :
    newNode s head timestamp value = ⟨timestamp, 1, 0, 0, head, value⟩ := by
  simp [newNode, h]


def eligible (s : Store) (timestamp id : Nat) : Bool :=
  id != 0 && decide (timestamp ≤ (s.nodes id).timestamp)

def nextRoot (s : Store) (timestamp id : Nat) : Option Nat :=
  let next := (s.nodes id).next
  if eligible s timestamp next then some next else none

def nextChild (s : Store) (timestamp id : Nat) : Option Nat :=
  let node := s.nodes id
  if eligible s timestamp node.right then some node.right
  else if eligible s timestamp node.left then some node.left
  else none

/-- Each iteration either exits at the current ID or follows the selected edge.
    The zero-fuel case detects exhaustion. -/
def walk (step : Nat → Option Nat) : Nat → Nat → Option Nat
  | 0, _ => none
  | fuel + 1, id =>
    match step id with
    | none => some id
    | some next => walk step fuel next

def ceiling (s : Store) (head timestamp : Nat) : Option Nat :=
  if eligible s timestamp head then do
    let root ← walk (nextRoot s timestamp) head head
    let found ← walk (nextChild s timestamp) head root
    return (s.nodes found).value
  else some 0

def Decreases (step : Nat → Option Nat) (bound : Nat) : Prop :=
  ∀ i j, 0 < i → i ≤ bound → step i = some j → 0 < j ∧ j < i

theorem eligible_pos {s : Store} {timestamp id : Nat} (h : eligible s timestamp id = true) :
    0 < id := by
  simp [eligible, Bool.and_eq_true] at h
  omega

theorem root_decreases {s : Store} (hs : Valid s) (timestamp : Nat) :
    Decreases (nextRoot s timestamp) s.lastId := by
  intro i j hp hi hj
  simp only [nextRoot] at hj
  split at hj
  · obtain rfl := (Option.some.inj hj).symm
    exact ⟨eligible_pos (by assumption), (hs.allocated i hp hi).2.2.2⟩
  · contradiction

theorem child_decreases {s : Store} (hs : Valid s) (timestamp : Nat) :
    Decreases (nextChild s timestamp) s.lastId := by
  intro i j hp hi hj
  simp only [nextChild] at hj
  split at hj
  · obtain rfl := (Option.some.inj hj).symm
    exact ⟨eligible_pos (by assumption), (hs.allocated i hp hi).2.2.1⟩
  · split at hj
    · obtain rfl := (Option.some.inj hj).symm
      exact ⟨eligible_pos (by assumption), (hs.allocated i hp hi).2.1⟩
    · contradiction

theorem walk_total {step : Nat → Option Nat} {bound : Nat} (hd : Decreases step bound)
    {fuel id : Nat} (hp : 0 < id) (hb : id ≤ bound) (hf : id ≤ fuel) :
    ∃ found, walk step fuel id = some found ∧ 0 < found ∧ found ≤ id := by
  induction fuel generalizing id with
  | zero => omega
  | succ fuel ih =>
    cases he : step id with
    | none => exact ⟨id, by simp [walk, he], hp, Nat.le_refl _⟩
    | some next =>
      have ⟨hnp, hlt⟩ := hd id next hp hb he
      obtain ⟨found, hw, hfp, hfl⟩ := ih hnp (by omega) (by omega)
      exact ⟨found, by simp [walk, he, hw], hfp, by omega⟩

theorem ceiling_total {s : Store} (hs : Valid s) {head timestamp : Nat} (hh : head ≤ s.lastId) :
    ∃ value, ceiling s head timestamp = some value := by
  unfold ceiling
  split
  · rename_i he
    obtain ⟨root, hr, hp, hb⟩ := walk_total (root_decreases hs timestamp)
      (eligible_pos he) hh (Nat.le_refl _)
    obtain ⟨found, hf, _, _⟩ := walk_total (child_decreases hs timestamp) hp (by omega) hb
    exact ⟨(s.nodes found).value, by simp [hr, hf]⟩
  · exact ⟨0, rfl⟩

theorem walk_frame {step other : Nat → Option Nat} {bound : Nat} (hd : Decreases step bound)
    (same : ∀ i, 0 < i → i ≤ bound → other i = step i) {fuel id : Nat}
    (hp : 0 < id) (hb : id ≤ bound) : walk other fuel id = walk step fuel id := by
  induction fuel generalizing id with
  | zero => rfl
  | succ fuel ih =>
    simp only [walk, same id hp hb]
    cases he : step id with
    | none => rfl
    | some next =>
      have ⟨hnp, hlt⟩ := hd id next hp hb he
      exact ih hnp (by omega)

theorem ceiling_frame {s t : Store} (hs : Valid s)
    (same : ∀ i, i ≤ s.lastId → t.nodes i = s.nodes i)
    {head timestamp : Nat} (hh : head ≤ s.lastId) :
    ceiling t head timestamp = ceiling s head timestamp := by
  have eligible_same (i : Nat) (hi : i ≤ s.lastId) :
      eligible t timestamp i = eligible s timestamp i := by
    simp [eligible, same i hi]
  have next_same (i : Nat) (hp : 0 < i) (hi : i ≤ s.lastId) :
      nextRoot t timestamp i = nextRoot s timestamp i := by
    have hn := (hs.allocated i hp hi).2.2.2
    simp [nextRoot, same i hi, eligible_same _ (show (s.nodes i).next ≤ s.lastId by omega)]
  have child_same (i : Nat) (hp : 0 < i) (hi : i ≤ s.lastId) :
      nextChild t timestamp i = nextChild s timestamp i := by
    have ⟨hl, hr, _⟩ := (hs.allocated i hp hi).2
    simp only [nextChild, same i hi,
      eligible_same _ (show (s.nodes i).right ≤ s.lastId by omega),
      eligible_same _ (show (s.nodes i).left ≤ s.lastId by omega)]
  unfold ceiling
  rw [eligible_same head hh]
  split
  · rename_i he
    have hp := eligible_pos he
    obtain ⟨root, hr, hrp, hrb⟩ := walk_total (root_decreases hs timestamp) hp hh (Nat.le_refl _)
    obtain ⟨found, hf, _, hfb⟩ := walk_total (child_decreases hs timestamp) hrp (by omega) hrb
    rw [walk_frame (root_decreases hs timestamp) next_same hp hh, hr]
    change (do
      let found ← walk (nextChild t timestamp) head root
      pure (t.nodes found).value) = _
    rw [walk_frame (child_decreases hs timestamp) child_same hrp (by omega), hf]
    simp [hf, same found (by omega)]
  · rfl

theorem append_preserves_ceiling {s t : Store} (hs : Valid s) {head timestamp value : Nat}
    (h : append s head timestamp value = some t) {old deadline : Nat} (ho : old ≤ s.lastId) :
    ceiling t old deadline = ceiling s old deadline := by
  obtain ⟨hid, _, _, _, frame⟩ := allocation hs h
  exact ceiling_frame hs (fun i hi => frame i (by omega)) ho

/-- Appending twice to the same parent retains both the parent and the first child.
    Either or both calls may take the equal-size join branch. -/
theorem sibling_branches {s t u : Store} (hs : Valid s) {parent stampA stampB valueA valueB : Nat}
    (hp : parent ≤ s.lastId) (ha : append s parent stampA valueA = some t)
    (hb : append t parent stampB valueB = some u) (deadline : Nat) :
    u.lastId ≠ t.lastId ∧
    u.nodes u.lastId = newNode s parent stampB valueB ∧
    ceiling u parent deadline = ceiling s parent deadline ∧
    ceiling u t.lastId deadline = ceiling t t.lastId deadline := by
  have ht := append_valid hs hp ha
  obtain ⟨hta, _, _, _, frame⟩ := allocation hs ha
  obtain ⟨hub, _, huNode, _, _⟩ := allocation ht hb
  have parentEq := frame parent (by omega)
  have nextLe : (s.nodes parent).next ≤ s.lastId := by
    by_cases hz : parent = 0
    · simp [hz, hs.zero, emptyNode]
    · have hlt := (hs.allocated parent (by omega) hp).2.2.2
      omega
  have nextEq := frame (s.nodes parent).next (by omega)
  refine ⟨by omega, ?_, ?_, append_preserves_ceiling ht hb (Nat.le_refl _)⟩
  · simp [huNode, newNode, joins, parentEq, nextEq]
  · rw [append_preserves_ceiling ht hb (show parent ≤ t.lastId by omega),
      append_preserves_ceiling hs ha hp]

/-- Unbounded source loop semantics after resolving the loop guard and update. -/
inductive Finishes (step : Nat → Option Nat) : Nat → Nat → Prop where
  | stop {id} : step id = none → Finishes step id id
  | advance {id next found} : step id = some next →
      Finishes step next found → Finishes step id found

theorem walk_finishes {step : Nat → Option Nat} {fuel id found : Nat}
    (h : walk step fuel id = some found) : Finishes step id found := by
  induction fuel generalizing id with
  | zero => contradiction
  | succ fuel ih =>
    cases he : step id with
    | none =>
      simp [walk, he] at h
      subst found
      exact .stop he
    | some next =>
      exact .advance he (ih (by simpa [walk, he] using h))

theorem finishes_unique {step : Nat → Option Nat} {id x y : Nat}
    (hx : Finishes step id x) (hy : Finishes step id y) : x = y := by
  induction hx generalizing y with
  | stop hs =>
    cases hy with
    | stop => rfl
    | advance ht _ => simp [hs] at ht
  | advance hs _ ih =>
    cases hy with
    | stop ht => simp [hs] at ht
    | advance ht hy =>
      rw [hs] at ht
      cases ht
      exact ih hy

/-- Returned value from the early-return guard or the two Solidity loops. -/
def Returns (s : Store) (head deadline value : Nat) : Prop :=
  (eligible s deadline head = false ∧ value = 0) ∨
    (eligible s deadline head = true ∧
      ∃ root found, Finishes (nextRoot s deadline) head root ∧
        Finishes (nextChild s deadline) root found ∧ value = (s.nodes found).value)

theorem ceiling_returns {s : Store} {head deadline value : Nat}
    (h : ceiling s head deadline = some value) : Returns s head deadline value := by
  cases he : eligible s deadline head with
  | false =>
    simp [ceiling, he] at h
    exact .inl ⟨he, h.symm⟩
  | true =>
    cases hr : walk (nextRoot s deadline) head head with
    | none => simp [ceiling, he, hr] at h
    | some root =>
      cases hf : walk (nextChild s deadline) head root with
      | none => simp [ceiling, he, hr, hf] at h
      | some found =>
        simp [ceiling, he, hr, hf] at h
        exact .inr ⟨he, root, found, walk_finishes hr, walk_finishes hf, h.symm⟩

theorem returns_unique {s : Store} {head deadline x y : Nat}
    (hx : Returns s head deadline x) (hy : Returns s head deadline y) : x = y := by
  rcases hx with ⟨hx, rfl⟩ | ⟨hx, rx, fx, rhx, fhx, rfl⟩
  · rcases hy with ⟨_, rfl⟩ | ⟨hy, _⟩
    · rfl
    · simp [hx] at hy
  · rcases hy with ⟨hy, _⟩ | ⟨_, ry, fy, rhy, fhy, rfl⟩
    · simp [hx] at hy
    · cases finishes_unique rhx rhy
      rw [finishes_unique fhx fhy]

inductive Reachable : Store → Prop where
  | start : Reachable empty
  | step {s t head timestamp value} : Reachable s → head ≤ s.lastId →
      append s head timestamp value = some t → Reachable t

theorem reachable_valid {s : Store} (hs : Reachable s) : Valid s := by
  induction hs with
  | start => exact empty_valid
  | step _ hp ha ih => exact append_valid ih hp ha

theorem catalogue {s t : Store} (hs : Reachable s) {head timestamp value : Nat}
    (ha : append s head timestamp value = some t) :
    (t.lastId = s.lastId + 1 ∧ s.nodes t.lastId = emptyNode ∧
      t.nodes t.lastId = newNode s head timestamp value ∧
      t.nodes t.lastId ≠ s.nodes t.lastId ∧
      ∀ i, i ≠ t.lastId → t.nodes i = s.nodes i) ∧
    ∀ old, old ≤ s.lastId → ∀ deadline,
      ∃ result, (∀ v, Returns s old deadline v ↔ v = result) ∧
        (∀ v, Returns t old deadline v ↔ v = result) := by
  have hv := reachable_valid hs
  refine ⟨allocation hv ha, ?_⟩
  intro old ho deadline
  obtain ⟨result, hresult⟩ := ceiling_total hv (timestamp := deadline) ho
  have before := ceiling_returns hresult
  have after := ceiling_returns ((append_preserves_ceiling hv ha ho).trans hresult)
  exact ⟨result, fun v => ⟨fun h => returns_unique h before, fun h => h ▸ before⟩,
    fun v => ⟨fun h => returns_unique h after, fun h => h ▸ after⟩⟩

#print axioms allocation
#print axioms append_valid
#print axioms ceiling_total
#print axioms append_preserves_ceiling
#print axioms sibling_branches
#print axioms catalogue

end Inv52
