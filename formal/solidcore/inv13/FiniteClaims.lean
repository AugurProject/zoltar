import Init

namespace Inv13Finite

set_option maxHeartbeats 150000

/-- Sum each question's already rounded contribution over the finite catalogue. -/
def sum : {n : Nat} → (Fin n → Nat) → Nat
  | 0, _ => 0
  | n + 1, f => f 0 + sum (fun i : Fin n => f i.succ)

private theorem sum_zero (n : Nat) : sum (fun _ : Fin n => 0) = 0 := by
  induction n with
  | zero => rfl
  | succ n ih => simp [sum, ih]

private theorem sum_add {n : Nat} (f g : Fin n → Nat) :
    sum (fun i => f i + g i) = sum f + sum g := by
  induction n with
  | zero => rfl
  | succ n ih => simp only [sum, ih]; omega

theorem sum_mono {n : Nat} {f g : Fin n → Nat} (pointwise : ∀ i, f i ≤ g i) :
    sum f ≤ sum g := by
  induction n with
  | zero => exact Nat.le_refl 0
  | succ n ih =>
    exact Nat.add_le_add (pointwise 0) (ih (fun i => pointwise i.succ))

private theorem sum_single {n : Nat} (q : Fin n) (d : Nat) :
    sum (fun i => if i = q then d else 0) = d := by
  induction n with
  | zero => exact Fin.elim0 q
  | succ n ih =>
    refine Fin.cases ?_ (fun j => ?_) q
    · simp [sum, Fin.succ_ne_zero, sum_zero]
    · simp [sum, ih, Ne.symm (Fin.succ_ne_zero _)]

structure Snapshot (n : Nat) where
  neutral : Nat
  total : Nat
  units : Fin n → Nat
  supply : Fin n → Nat
  totalPositive : 0 < total
  supplyPositive : ∀ i, 0 < supply i

structure Claim (n : Nat) where
  question : Fin n
  shares : Nat

structure Ledger (n : Nat) where
  recovered : Fin n → Nat
  recoveredUnits : Nat
  paid : Nat

def initial (n : Nat) : Ledger n := ⟨fun _ => 0, 0, 0⟩

def rounded {n : Nat} (s : Snapshot n) (i : Fin n) (x : Nat) : Nat :=
  s.units i * x / s.supply i

def cumulative {n : Nat} (s : Snapshot n) (x : Fin n → Nat) : Nat :=
  sum (fun i => rounded s i (x i))

def cashAt {n : Nat} (s : Snapshot n) (units : Nat) : Nat :=
  s.neutral * units / s.total

def catalogue {n : Nat} (s : Snapshot n) (x : Fin n → Nat) : Nat :=
  s.neutral * sum (fun i => s.units i * x i / s.supply i) / s.total

/-- Order matches cumulativeShare(amount, fromPosition, toPosition, total). -/
def delta (amount fromPosition toPosition total : Nat) : Nat :=
  amount * toPosition / total - amount * fromPosition / total

def bump {n : Nat} (x : Fin n → Nat) (c : Claim n) (i : Fin n) : Nat :=
  if i = c.question then x i + c.shares else x i

def unitsFor {n : Nat} (s : Snapshot n) (x : Fin n → Nat) (c : Claim n) : Nat :=
  delta (s.units c.question) (x c.question) (x c.question + c.shares) (s.supply c.question)

def step {n : Nat} (s : Snapshot n) (a : Ledger n) (c : Claim n) : Ledger n :=
  let next := a.recoveredUnits + unitsFor s a.recovered c
  ⟨bump a.recovered c, next, a.paid + delta s.neutral a.recoveredUnits next s.total⟩

def run {n : Nat} (s : Snapshot n) (claims : List (Claim n)) : Ledger n :=
  claims.foldl (step s) (initial n)

def Tracks {n : Nat} (s : Snapshot n) (a : Ledger n) : Prop :=
  a.recoveredUnits = cumulative s a.recovered ∧ a.paid = catalogue s a.recovered

theorem cumulative_bump {n : Nat} (s : Snapshot n) (x : Fin n → Nat) (c : Claim n) :
    cumulative s (bump x c) = cumulative s x + unitsFor s x c := by
  have monotone : rounded s c.question (x c.question) ≤
      rounded s c.question (x c.question + c.shares) :=
    Nat.div_le_div_right (Nat.mul_le_mul_left _ (Nat.le_add_right _ _))
  have pointwise (i : Fin n) :
      rounded s i (bump x c i) =
        rounded s i (x i) + (if i = c.question then unitsFor s x c else 0) := by
    by_cases h : i = c.question
    · subst i
      simpa [bump, unitsFor, delta, rounded] using (Nat.add_sub_of_le monotone).symm
    · simp [bump, h]
  simp only [cumulative, pointwise, sum_add, sum_single]

theorem initial_tracks {n : Nat} (s : Snapshot n) : Tracks s (initial n) := by
  simp [Tracks, initial, cumulative, catalogue, rounded, sum_zero]

theorem step_tracks {n : Nat} (s : Snapshot n) (a : Ledger n) (c : Claim n)
    (tracked : Tracks s a) : Tracks s (step s a c) := by
  obtain ⟨unitEq, paidEq⟩ := tracked
  let next := a.recoveredUnits + unitsFor s a.recovered c
  have nextEq : next = cumulative s (bump a.recovered c) := by
    rw [cumulative_bump, ← unitEq]
  have monotone : cashAt s a.recoveredUnits ≤ cashAt s next :=
    Nat.div_le_div_right (Nat.mul_le_mul_left _ (Nat.le_add_right _ _))
  have oldPaid : a.paid = cashAt s a.recoveredUnits := by
    rw [paidEq, unitEq]
    rfl
  refine ⟨nextEq, ?_⟩
  change a.paid + (cashAt s next - cashAt s a.recoveredUnits) =
      cashAt s (cumulative s (bump a.recovered c))
  rw [oldPaid, Nat.add_sub_of_le monotone, nextEq]

theorem fold_tracks {n : Nat} (s : Snapshot n) (claims : List (Claim n))
    (a : Ledger n) (tracked : Tracks s a) : Tracks s (claims.foldl (step s) a) := by
  induction claims generalizing a with
  | nil => exact tracked
  | cons c rest ih => exact ih (step s a c) (step_tracks s a c tracked)

/-- Gross accepted shares of a question, in whatever order they occur. -/
def sharesOf {n : Nat} (q : Fin n) (claims : List (Claim n)) : Nat :=
  (claims.map fun c => if q = c.question then c.shares else 0).sum

theorem fold_shares {n : Nat} (s : Snapshot n) (claims : List (Claim n))
    (a : Ledger n) (q : Fin n) :
    (claims.foldl (step s) a).recovered q = a.recovered q + sharesOf q claims := by
  induction claims generalizing a with
  | nil => simp [sharesOf]
  | cons c rest ih =>
    rw [List.foldl_cons, ih]
    by_cases h : q = c.question <;> simp [step, bump, sharesOf, h, Nat.add_assoc]

theorem final_shares {n : Nat} (s : Snapshot n) (claims : List (Claim n)) (q : Fin n) :
    (run s claims).recovered q = sharesOf q claims := by
  rw [run, fold_shares]
  simp [initial]

theorem finite_claims {n : Nat} (s : Snapshot n) (claims : List (Claim n)) :
    (run s claims).recoveredUnits =
      sum (fun i => s.units i * (run s claims).recovered i / s.supply i) ∧
    (run s claims).paid =
      s.neutral * sum (fun i => s.units i * (run s claims).recovered i / s.supply i) / s.total :=
  fold_tracks s claims (initial n) (initial_tracks s)

theorem equal_final_vectors {n : Nat} (s : Snapshot n) (left right : List (Claim n))
    (same : ∀ i, (run s left).recovered i = (run s right).recovered i) :
    (run s left).recoveredUnits = (run s right).recoveredUnits ∧
    (run s left).paid = (run s right).paid := by
  obtain ⟨ul, pl⟩ := finite_claims s left
  obtain ⟨ur, pr⟩ := finite_claims s right
  simp only [ul, ur, pl, pr, same, and_self]

theorem equal_claim_totals {n : Nat} (s : Snapshot n) (left right : List (Claim n))
    (same : ∀ i, sharesOf i left = sharesOf i right) :
    (run s left).recoveredUnits = (run s right).recoveredUnits ∧
    (run s left).paid = (run s right).paid :=
  equal_final_vectors s left right (fun i => by rw [final_shares, final_shares, same i])

def paidNow {n : Nat} (s : Snapshot n) (a : Ledger n) (c : Claim n) : Nat :=
  delta s.neutral a.recoveredUnits (a.recoveredUnits + unitsFor s a.recovered c) s.total

-- The second question can collect the rounding unit, whichever question is second.
private def orderExample : Snapshot 2 :=
  ⟨1, 2, fun _ => 1, fun _ => 1, by decide, fun _ => by simp⟩

example :
    paidNow orderExample (initial 2) ⟨0, 1⟩ = 0 ∧
    paidNow orderExample (run orderExample [⟨1, 1⟩]) ⟨0, 1⟩ = 1 ∧
    (run orderExample [⟨0, 1⟩, ⟨1, 1⟩]).paid =
      (run orderExample [⟨1, 1⟩, ⟨0, 1⟩]).paid := by decide

private def splitExample : Snapshot 2 :=
  ⟨2, 2, fun _ => 1, fun _ => 2, by decide, fun _ => by simp⟩

-- Flooring each claim independently loses a unit on a split. Flooring
-- after combining fractional question weights instead gains a spurious unit.
example :
    (run splitExample [⟨0, 1⟩, ⟨0, 1⟩]).paid =
      (run splitExample [⟨0, 2⟩]).paid ∧
    (run splitExample [⟨0, 1⟩, ⟨0, 1⟩]).paid = 1 ∧
    (run splitExample [⟨0, 1⟩]).paid + (run splitExample [⟨0, 1⟩]).paid = 0 ∧
    (run splitExample [⟨0, 1⟩, ⟨1, 1⟩]).paid = 0 ∧
    (2 * ((1 * 1 + 1 * 1) / 2) / 2 : Nat) = 1 := by decide

end Inv13Finite
