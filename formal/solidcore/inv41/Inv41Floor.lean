import Inv41Ceiling

namespace Inv41

inductive Patricia where
  | leaf (item : Entry)
  | branch (representative split : Nat) (left right : Patricia)

namespace Patricia

def entries : Patricia → List Entry
  | .leaf item => [item]
  | .branch _ _ left right => right.entries ++ left.entries

def last : Patricia → Entry
  | .leaf item => item
  | .branch _ _ _ right => right.last

abbrev outside (representative probe split : Nat) : Prop :=
  representative ^^^ probe ≠ 0 ∧ split + 1 ≤ (representative ^^^ probe).log2

def floor (probe : Nat) : Patricia → Option Entry
  | .leaf item => if item.stamp ≤ probe then some item else none
  | .branch representative split left right =>
    if outside representative probe split then
      if probe < representative then none else some right.last
    else if probe.testBit split then
      (right.floor probe).or (some left.last)
    else left.floor probe

def floorWord (probe : Nat) : Patricia → Nat
  | .leaf item => if item.stamp ≤ probe then item.value else 0
  | .branch representative split left right =>
    if outside representative probe split then
      if probe < representative then 0 else right.last.value
    else if probe.testBit split then
      let value := right.floorWord probe
      if value = 0 then left.last.value else value
    else left.floorWord probe

inductive Valid : Patricia → Prop where
  | leaf (e : Entry) : Valid (.leaf e)
  | branch {rep split : Nat} {left right : Patricia} :
      Valid left → Valid right →
      (∀ e ∈ left.entries, e.stamp / 2^split = 2 * (rep / 2^(split + 1))) →
      (∀ e ∈ right.entries, e.stamp / 2^split = 2 * (rep / 2^(split + 1)) + 1) →
      Valid (.branch rep split left right)

private theorem div_lt {a b d : Nat} (h : a / d < b / d) : a < b :=
  Nat.lt_of_not_ge (fun ge => Nat.not_lt_of_ge (Nat.div_le_div_right ge) h)

private theorem outside_iff (rep probe split : Nat) :
    outside rep probe split ↔ rep / 2^(split + 1) ≠ probe / 2^(split + 1) := by
  have pow : 0 < 2^(split + 1) := Nat.two_pow_pos _
  have xorZero (a b : Nat) : a ^^^ b = 0 ↔ a = b := by
    constructor
    · intro h
      have z := congrArg (· ^^^ b) h
      simpa [Nat.xor_assoc] using z
    · rintro rfl
      simp
  have high : 2^(split + 1) ≤ rep ^^^ probe ↔
      ¬ ((rep ^^^ probe) / 2^(split + 1) = 0) := by
    have low := Nat.div_lt_iff_lt_mul (x := rep ^^^ probe) (y := 1) pow
    rw [Nat.one_mul] at low
    exact not_lt.symm.trans (not_congr (low.symm.trans Nat.lt_one_iff))
  change outside rep probe split ↔ ¬ (rep / 2^(split + 1) = probe / 2^(split + 1))
  rw [← not_congr (xorZero (rep / 2^(split + 1)) (probe / 2^(split + 1))),
    ← Nat.xor_div_two_pow, ← high]
  by_cases z : rep ^^^ probe = 0
  · simp [outside, z, Nat.not_le_of_lt pow]
  · have log := Nat.log2_lt z (k := split + 1)
    simp only [outside]
    omega

private theorem coarse {key rep split : Nat} {side : Nat} (small : side < 2)
    (h : key / 2^split = 2 * (rep / 2^(split + 1)) + side) :
    key / 2^(split + 1) = rep / 2^(split + 1) := by
  calc
    key / 2^(split + 1) = key / 2^split / 2 := by rw [Nat.div_div_eq_div_mul, Nat.pow_succ]
    _ = _ := by rw [h]; omega

private theorem probe_side {probe rep split : Nat}
    (inside : ¬ outside rep probe split) :
    probe / 2^split = 2 * (rep / 2^(split + 1)) + (if probe.testBit split then 1 else 0) := by
  have same : probe / 2^(split + 1) = rep / 2^(split + 1) :=
    (Classical.not_not.mp (fun h => inside ((outside_iff _ _ _).mpr h))).symm
  have half : probe / 2^split / 2 = rep / 2^(split + 1) := by
    rwa [Nat.div_div_eq_div_mul, ← Nat.pow_succ]
  rw [Nat.testBit_eq_decide_div_mod_eq]
  split <;> simp_all <;> omega

private theorem Valid.last_best {t : Patricia} (valid : Valid t) :
    t.last ∈ t.entries ∧ ∀ e ∈ t.entries, e.stamp ≤ t.last.stamp := by
  induction valid with
  | leaf => simp [entries, last]
  | branch _ _ left right _ ir =>
    simp only [entries, last]
    refine ⟨List.mem_append_left _ ir.1, ?_⟩
    intro e he
    rcases List.mem_append.mp he with h | h
    · exact ir.2 _ h
    · exact Nat.le_of_lt (div_lt (by rw [left _ h, right _ ir.1]; omega))

theorem floor_best (probe : Nat) {t : Patricia} (valid : Valid t) :
    Floor probe t.entries (t.floor probe) := by
  induction valid with
  | leaf =>
    simp only [floor, entries]
    split <;> simp_all [Best]
  | @branch rep split left right vl vr leftSlots rightSlots il ir =>
    have lastRight := vr.last_best
    have lastLeft := vl.last_best
    have ordered : ∀ a ∈ right.entries, ∀ b ∈ left.entries, b.stamp ≤ a.stamp := by
      intro a ha b hb
      exact Nat.le_of_lt (div_lt (by rw [leftSlots b hb, rightSlots a ha]; omega))
    have bucket : ∀ e ∈ right.entries ++ left.entries,
        e.stamp / 2^(split + 1) = rep / 2^(split + 1) := by
      intro e he
      rcases List.mem_append.mp he with h | h
      · exact coarse (by decide : 1 < 2) (rightSlots e h)
      · exact coarse (by decide : 0 < 2) (by simpa using leftSlots e h)
    simp only [floor, entries]
    by_cases out : outside rep probe split
    · rw [ite_eq_left out]
      have different := (outside_iff _ _ _).mp out
      split
      · rename_i below
        intro e he
        have mono := Nat.div_le_div_right (c := 2^(split + 1)) (Nat.le_of_lt below)
        have lt : probe / 2^(split + 1) < e.stamp / 2^(split + 1) := by rw [bucket e he]; omega
        exact Nat.not_le_of_gt (div_lt lt)
      · rename_i above
        have mono := Nat.div_le_div_right (c := 2^(split + 1)) (Nat.le_of_not_gt above)
        have ok : ∀ e ∈ right.entries ++ left.entries, e.stamp ≤ probe := by
          intro e he
          apply Nat.le_of_lt (div_lt (d := 2^(split + 1)) _)
          rw [bucket e he]
          omega
        have mem := List.mem_append_left left.entries lastRight.1
        exact ⟨mem, ok _ mem, fun e he _ => (List.mem_append.mp he).elim
          (lastRight.2 e) (ordered _ lastRight.1 e)⟩
    · rw [ite_eq_right out]
      have route := probe_side out
      cases side : probe.testBit split with
      | false =>
        simp only [side, Bool.false_eq_true, ite_false] at route ⊢
        have miss : Floor probe right.entries none := by
          intro e he
          exact Nat.not_le_of_gt (div_lt (by rw [route, rightSlots e he]; omega))
        simpa [Option.or] using best_append miss il ordered
      | true =>
        simp only [side, ite_true] at route ⊢
        have ok : left.last.stamp ≤ probe :=
          Nat.le_of_lt (div_lt (by rw [route, leftSlots _ lastLeft.1]; omega))
        have best : Floor probe left.entries (some left.last) :=
          ⟨lastLeft.1, ok, fun e he _ => lastLeft.2 e he⟩
        exact best_append ir best ordered

theorem floor_word (probe : Nat) {tree : Patricia} (valid : Valid tree)
    (nonzero : ∀ e ∈ tree.entries, e.value ≠ 0) :
    tree.floorWord probe = word (tree.floor probe) := by
  induction valid with
  | leaf =>
    simp only [floorWord, floor]
    split <;> rfl
  | @branch rep split left right vl vr _ _ il ir =>
    have leftNZ : ∀ e ∈ left.entries, e.value ≠ 0 :=
      fun e he => nonzero e (List.mem_append_right _ he)
    have rightNZ : ∀ e ∈ right.entries, e.value ≠ 0 :=
      fun e he => nonzero e (List.mem_append_left _ he)
    simp only [floorWord, floor, il leftNZ, ir rightNZ]
    split
    · split <;> rfl
    · split
      · have best := floor_best probe vr
        cases selected : right.floor probe with
        | none => simp [word, Option.or]
        | some e =>
          rw [selected] at best
          simp [word, Option.or, rightNZ e best.1]
      · rfl

end Patricia

end Inv41
