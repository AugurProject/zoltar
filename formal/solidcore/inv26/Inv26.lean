import Std

set_option warningAsError true

namespace Inv26

def width : Nat := 64

/-- Set-bit heights in the verifier's descending geometric scan order. -/
def heights (count : Nat) : Nat → List Nat
  | 0 => []
  | k + 1 => if count.testBit k then k :: heights count k else heights count k

def span : List Nat → Nat
  | [] => 0
  | h :: rest => 2^h + span rest

theorem mem_heights {count width h : Nat} :
    h ∈ heights count width ↔ h < width ∧ count.testBit h = true := by
  induction width with
  | zero => simp [heights]
  | succ k ih =>
    cases b : count.testBit k with
    | false =>
      simp only [heights, b, Bool.false_eq_true, ite_false, ih]
      constructor
      · rintro ⟨hl, hb⟩; exact ⟨by omega, hb⟩
      · rintro ⟨hl, hb⟩
        refine ⟨?_, hb⟩
        by_cases he : h = k
        · subst h
          simp [b] at hb
        · omega
    | true =>
      simp only [heights, b, ite_true, List.mem_cons, ih]
      constructor
      · rintro (rfl | ⟨hl, hb⟩)
        · exact ⟨by omega, b⟩
        · exact ⟨by omega, hb⟩
      · rintro ⟨hl, hb⟩
        by_cases he : h = k
        · exact Or.inl he
        · exact Or.inr ⟨by omega, hb⟩

theorem span_heights (count width : Nat) :
    span (heights count width) = count % 2^width := by
  induction width with
  | zero => simp [heights, span, Nat.mod_one]
  | succ k ih =>
    rw [Nat.mod_pow_succ]
    have b := Nat.testBit_eq_decide_div_mod_eq (x := count) (i := k)
    rcases Nat.mod_two_eq_zero_or_one (count / 2^k) with hz | ho
    · simp [heights, b, hz, ih]
    · simp [heights, b, ho, span, ih, Nat.add_comm]

/-- A mountain is identified by its height and left endpoint. -/
structure Mountain where
  height : Nat
  start : Nat
  deriving DecidableEq, Repr

def Mountain.stop (p : Mountain) : Nat := p.start + 2^p.height

def Mountain.Contains (p : Mountain) (leaf : Nat) : Prop :=
  p.start ≤ leaf ∧ leaf < p.stop

def mountains : List Nat → Nat → List Mountain
  | [], _ => []
  | h :: rest, start => ⟨h, start⟩ :: mountains rest (start + 2^h)

/-- The early-return loop in _getCarryPeakForLeaf, after skipping unset bits. -/
def locate : List Nat → Nat → Nat → Option Mountain
  | [], _, _ => none
  | h :: rest, start, leaf =>
    if leaf < start + 2^h then some ⟨h, start⟩
    else locate rest (start + 2^h) leaf

theorem mountain_bounds {hs : List Nat} {start : Nat} {p : Mountain}
    (hp : p ∈ mountains hs start) :
    p.height ∈ hs ∧ start ≤ p.start ∧ p.stop ≤ start + span hs := by
  induction hs generalizing start with
  | nil => simp [mountains] at hp
  | cons h hs ih =>
    simp only [mountains, List.mem_cons] at hp
    rcases hp with rfl | hp
    · simp [Mountain.stop, span]
    · obtain ⟨hh, hl, hr⟩ := ih (start := start + 2^h) hp
      exact ⟨List.mem_cons_of_mem _ hh, Nat.le_trans (Nat.le_add_right _ _) hl, by simpa [span, Nat.add_assoc] using hr⟩

theorem locate_iff {hs : List Nat} {start leaf : Nat} {p : Mountain}
    (hl : start ≤ leaf) :
    locate hs start leaf = some p ↔ p ∈ mountains hs start ∧ p.Contains leaf := by
  induction hs generalizing start with
  | nil => simp [locate, mountains]
  | cons h hs ih =>
    by_cases hr : leaf < start + 2^h
    · simp only [locate, ite_eq_left hr, mountains, Option.some.injEq, List.mem_cons]
      constructor
      · rintro rfl
        exact ⟨Or.inl rfl, hl, hr⟩
      · rintro ⟨rfl | hp, hc⟩
        · rfl
        · have hb := (mountain_bounds hp).2.1
          have := hc.1
          omega
    · have hnext : start + 2^h ≤ leaf := by omega
      rw [locate, ite_eq_right hr, ih hnext]
      simp only [mountains, List.mem_cons]
      constructor
      · rintro ⟨hp, hc⟩
        exact ⟨Or.inr hp, hc⟩
      · rintro ⟨rfl | hp, hc⟩
        · exact False.elim (hr hc.2)
        · exact ⟨hp, hc⟩

theorem locate_exists {hs : List Nat} {start leaf : Nat}
    (hr : leaf < start + span hs) (hl : start ≤ leaf) :
    ∃ p, locate hs start leaf = some p := by
  induction hs generalizing start with
  | nil => simp [span] at hr; omega
  | cons h hs ih =>
    by_cases hit : leaf < start + 2^h
    · exact ⟨⟨h, start⟩, by simp [locate, hit]⟩
    · rw [locate, ite_eq_right hit]
      exact ih (by simp only [span] at hr; omega) (by omega)

def carryMountains (count : Nat) : List Mountain := mountains (heights count width) 0

def carryPeak (count leaf : Nat) : Option Mountain := locate (heights count width) 0 leaf

def Supported (count : Nat) : Prop := count < 2^width

/-- Lookup characterizes interval membership. Every in-range leaf therefore has
exactly one mountain. Every out-of-range leaf belongs to none. -/
theorem partition (count leaf : Nat) (hc : Supported count) :
    (leaf < count ↔ ∃ p, p ∈ carryMountains count ∧ p.Contains leaf) ∧
    ∀ p, carryPeak count leaf = some p ↔
      p ∈ carryMountains count ∧ p.Contains leaf := by
  have total : span (heights count width) = count :=
    (span_heights count width).trans (Nat.mod_eq_of_lt hc)
  have lookup (p : Mountain) := locate_iff (hs := heights count width) (p := p) (Nat.zero_le leaf)
  refine ⟨?_, lookup⟩
  constructor
  · intro hl
    obtain ⟨p, hp⟩ := locate_exists (hs := heights count width)
      (start := 0) (by simpa [total] using hl) (Nat.zero_le leaf)
    exact ⟨p, (lookup p).mp hp⟩
  · rintro ⟨p, hp, hl⟩
    have hr := (mountain_bounds hp).2.2
    exact Nat.lt_of_lt_of_le hl.2 (by simpa [total] using hr)

theorem unique_mountain {count leaf : Nat} (hc : Supported count) (hl : leaf < count) :
    ∃ p, (p ∈ carryMountains count ∧ p.Contains leaf) ∧
      ∀ q, q ∈ carryMountains count ∧ q.Contains leaf → q = p := by
  obtain ⟨coverage, lookup⟩ := partition count leaf hc
  obtain ⟨p, hp⟩ := coverage.mp hl
  exact ⟨p, hp, fun q hq => Option.some.inj ((lookup q).mpr hq |>.symm.trans ((lookup p).mpr hp))⟩

/-- Full popcount on supported counts, since every bit at height ≥ 64 is clear. -/
def peakCount (count : Nat) : Nat := (heights count width).length

theorem high_bits_clear {count h : Nat} (hc : Supported count) (hh : width ≤ h) :
    count.testBit h = false :=
  Nat.testBit_lt_two_pow (Nat.lt_of_lt_of_le hc (Nat.pow_le_pow_right (by decide) hh))

theorem length_heights_le (count width : Nat) : (heights count width).length ≤ width := by
  induction width with
  | zero => simp [heights]
  | succ k ih =>
    cases b : count.testBit k <;> simp [heights, b] <;> omega

/-- The suffix of the sibling array is read in ascending order of height. -/
def otherPeaks (count h : Nat) : List Nat :=
  ((heights count width).reverse).filter (· != h)

private theorem filter_length {count width h : Nat} (hm : h ∈ heights count width) :
    ((heights count width).filter (· != h)).length + 1 = (heights count width).length := by
  induction width with
  | zero => simp [heights] at hm
  | succ k ih =>
    cases b : count.testBit k with
    | false =>
      simp only [heights, b, Bool.false_eq_true, ite_false] at hm ⊢
      exact ih hm
    | true =>
      simp only [heights, b, ite_true, List.mem_cons] at hm ⊢
      rcases hm with rfl | hm
      · have absent : h ∉ heights count h := by simp [mem_heights]
        have all : ∀ a ∈ heights count h, (a != h) = true := by
          intro a ha
          apply bne_iff_ne.mpr
          rintro rfl
          exact absent ha
        simp [List.filter_eq_self.mpr all]
      · have hk : k ≠ h := by
          have := (mem_heights.mp hm).1
          omega
        simpa [bne_iff_ne.mpr hk] using ih hm

theorem otherPeaks_length {count h : Nat} (hm : h ∈ heights count width) :
    (otherPeaks count h).length + 1 = peakCount count := by
  unfold otherPeaks peakCount
  rw [List.filter_reverse, List.length_reverse]
  exact filter_length hm

/-- The two loops read one sibling per local level, then one per other peak. -/
def siblingReads (count h : Nat) : List Nat :=
  List.range h ++ ((otherPeaks count h).zipIdx h).map Prod.snd

theorem sibling_reads_exact {count h : Nat} (hm : h ∈ heights count width) :
    siblingReads count h = List.range (h + peakCount count - 1) := by
  have hc := otherPeaks_length hm
  have total : h + (otherPeaks count h).length = h + peakCount count - 1 := by omega
  simp only [siblingReads, List.zipIdx_map_snd, ← total, List.range_eq_range']
  simpa using List.range'_append_1 (s := 0) (m := h) (n := (otherPeaks count h).length)

/-- The three shape guards, projected independently of hash values. -/
def shape (count leaf suppliedHeight siblingLength : Nat) : Option Mountain :=
  if leaf < count then
    match carryPeak count leaf with
    | none => none
    | some peak =>
      if suppliedHeight = peak.height ∧ siblingLength = suppliedHeight + peakCount count - 1
      then some peak else none
  else none

theorem verifier_geometry {count leaf h len : Nat} {p : Mountain}
    (hc : Supported count) :
    shape count leaf h len = some p ↔
      p ∈ carryMountains count ∧ p.Contains leaf ∧
      h = p.height ∧ len = p.height + peakCount count - 1 := by
  rw [← and_assoc, ← (partition count leaf hc).2 p, shape]
  by_cases hl : leaf < count
  · rw [ite_eq_left hl]
    cases he : carryPeak count leaf with
    | none => simp
    | some q =>
      change (if h = q.height ∧ len = h + peakCount count - 1 then some q else none) = some p ↔ _
      by_cases guards : h = q.height ∧ len = h + peakCount count - 1
      · rw [ite_eq_left guards]
        obtain ⟨hh, hn⟩ := guards
        subst h
        subst len
        constructor
        · intro heq
          cases Option.some.inj heq
          exact ⟨rfl, rfl, rfl⟩
        · exact And.left
      · rw [ite_eq_right guards]
        constructor
        · simp
        · rintro ⟨heq, hh, hn⟩
          cases Option.some.inj heq
          exact False.elim (guards ⟨hh, by simpa [hh] using hn⟩)
  · rw [ite_eq_right hl]
    constructor
    · simp
    · rintro ⟨hp, -, -⟩
      exact False.elim (hl ((partition count leaf hc).1.mpr
        ⟨p, ((partition count leaf hc).2 p).mp hp⟩))

/-- At each level the containing node has index offset / 2^level.
Even nodes are left children, odd nodes are right children. -/
def currentIsRight (p : Mountain) (leaf level : Nat) : Bool :=
  (leaf - p.start).testBit level

theorem offset_and_orientation {p : Mountain} {leaf : Nat} (hp : p.Contains leaf) :
    ∃ offset, p.start + offset = leaf ∧ offset < 2^p.height ∧
      (∀ other, p.start + other = leaf → other = offset) ∧
      ∀ level, level < p.height →
        (currentIsRight p leaf level = true ↔ (offset / 2^level) % 2 = 1) := by
  obtain ⟨hl, hr⟩ := hp
  unfold Mountain.stop at hr
  refine ⟨leaf - p.start, by omega, by omega, by omega, ?_⟩
  intro level _
  simp [currentIsRight, Nat.testBit_eq_decide_div_mod_eq]

/-- The selected node is the left (0) or right (1) child of the
containing parent at each local level. -/
theorem child_index {p : Mountain} {leaf level : Nat} :
    (leaf - p.start) / 2^level =
      2 * ((leaf - p.start) / 2^(level + 1)) + (if currentIsRight p leaf level then 1 else 0) := by
  rw [Nat.pow_succ, ← Nat.div_div_eq_div_mul]
  have splitIndex := Nat.mod_add_div ((leaf - p.start) / 2^level) 2
  rcases Nat.mod_two_eq_zero_or_one ((leaf - p.start) / 2^level) with parity | parity
  · simp [currentIsRight, Nat.testBit_eq_decide_div_mod_eq, parity] at *
    omega
  · simp [currentIsRight, Nat.testBit_eq_decide_div_mod_eq, parity] at *
    omega

/-- All sibling indices read on a shape-valid path, exactly once and in order. -/
theorem accepted_sibling_reads {count leaf h len : Nat} {p : Mountain}
    (hc : Supported count) (hs : shape count leaf h len = some p) :
    siblingReads count h = List.range len := by
  obtain ⟨hm, _, hh, hn⟩ := verifier_geometry hc |>.mp hs
  have bit := (mountain_bounds hm).1
  subst h
  subst len
  exact sibling_reads_exact bit

theorem accepted_bounds {count leaf h len : Nat} {p : Mountain}
    (hc : Supported count) (hs : shape count leaf h len = some p) :
    p.stop ≤ count ∧ h < 64 ∧ 0 < peakCount count ∧ peakCount count ≤ 64 ∧ len ≤ 126 := by
  obtain ⟨hm, _, hh, hn⟩ := verifier_geometry hc |>.mp hs
  obtain ⟨bit, _, stop⟩ := mountain_bounds hm
  have total : span (heights count width) = count :=
    (span_heights count width).trans (Nat.mod_eq_of_lt hc)
  have heightBound := (mem_heights.mp bit).1
  have countBound := length_heights_le count width
  have nonempty := otherPeaks_length bit
  simp only [total, Nat.zero_add] at stop
  unfold width at heightBound countBound
  have countBound' : peakCount count ≤ 64 := countBound
  omega

example : shape 0 0 0 0 = none := by decide
example : shape (2^64 - 1) 0 63 126 = some ⟨63, 0⟩ := by decide
example : shape (2^64 - 1) (2^64 - 2) 0 63 = some ⟨0, 2^64 - 2⟩ := by decide
example : shape (2^63 + 1) (2^63) 0 0 = none := by decide
example : shape (2^63 + 1) (2^63) 0 2 = none := by decide

#print axioms partition
#print axioms unique_mountain
#print axioms verifier_geometry
#print axioms offset_and_orientation
#print axioms child_index
#print axioms accepted_sibling_reads
#print axioms accepted_bounds

end Inv26
