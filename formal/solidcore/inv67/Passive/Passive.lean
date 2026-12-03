import PooledQuote.Correspondence

namespace Inv67.Passive
open Inv66 Inv07.Current Portfolio

private theorem claims_le (qs : List Question) (wf : ∀ q ∈ qs, q.WellFormed) : claims qs ≤ units qs := by
  induction qs with
  | nil => exact Nat.le_refl _
  | cons q qs ih =>
    exact Nat.add_le_add (floor_le _ _ _ (wf q (by simp)).1) (ih (fun r hr => wf _ (by simp [hr])))

private theorem claims_zero (qs : List Question) (empty : ∀ q ∈ qs, q.held = 0) : claims qs = 0 := by
  induction qs with
  | nil => rfl
  | cons q qs ih =>
    change q.held * q.units / q.supply + claims qs = 0
    simp [empty q (by simp), ih (fun r hr => empty _ (by simp [hr]))]

private theorem scale_pos : 0 < scale := by decide

/-- The pro-rata floor using gross cash is covered by the actor's scaled
    net claim plus at most the single book remainder. -/
theorem gross_claim (b : Book) (valid : b.WellFormed) :
    claims b.questions * b.cash / b.weight ≤ b.openingAllowance := by
  let c := claims b.questions
  have fit : c ≤ b.weight := Nat.le_trans (claims_le _ valid.2.1) valid.2.2.1
  by_cases zero : b.weight = 0
  · simp [zero]
  have hw := Nat.pos_of_ne_zero zero
  have backed : b.cash * scale = b.net + b.carry := by
    unfold Book.net netCash
    have := valid.2.2.2.2.1
    omega
  apply (Nat.le_div_iff_mul_le scale_pos).mpr
  change c * b.cash / b.weight * scale ≤ c * b.net / b.weight + b.carry
  rw [← Nat.add_mul_div_left (c * b.net) b.carry hw]
  apply (Nat.le_div_iff_mul_le hw).mpr
  calc
    c * b.cash / b.weight * scale * b.weight =
      c * b.cash / b.weight * b.weight * scale := Nat.mul_right_comm ..
    _ ≤ c * b.cash * scale := Nat.mul_le_mul_right _ (Nat.div_mul_le_self ..)
    _ = c * b.net + c * b.carry := by rw [Nat.mul_assoc, backed, Nat.mul_add]
    _ ≤ c * b.net + b.weight * b.carry := Nat.add_le_add_left (Nat.mul_le_mul_right _ fit) _

/-- Includes individually queried mature-but-unreserved active claims. Each
    question reads the same endpoint; a virtual reserve is local to that read. -/
theorem active_quotes (b : Book) (valid : b.WellFormed) (mature : Question → Bool) :
    (b.questions.map fun q => PublicQuote.activeCash b q (mature q)).sum ≤ b.openingAllowance := by
  apply Nat.le_trans _ (gross_claim b valid)
  have subtotal (qs : List Question) (wf : ∀ q ∈ qs, q.WellFormed) :
      (qs.map fun q => PublicQuote.activeCash b q (mature q)).sum ≤ claims qs * b.cash / b.weight := by
    induction qs with
    | nil => simp [claims]
    | cons q qs ih =>
      have head := PublicQuote.active_cap b q (wf q (by simp)) (mature q)
      have tail := ih (fun r hr => wf _ (by simp [hr]))
      apply Nat.le_trans (Nat.add_le_add head tail)
      change _ ≤ (q.claim + claims qs) * b.cash / b.weight
      rw [Nat.add_mul]
      by_cases zero : b.weight = 0
      · simp [zero]
      apply (Nat.le_div_iff_mul_le (Nat.pos_of_ne_zero zero)).mpr
      rw [Nat.add_mul]
      exact Nat.add_le_add (Nat.div_mul_le_self ..) (Nat.div_mul_le_self ..)
  exact subtotal _ valid.2.1

def budget (s : PooledRun.State) :=
  s.active.openingAllowance + (s.tranches.map fun t => t.pool.budget).sum

theorem observed_budget (e : PooledQuote.Endpoint s) (valid : s.Valid)
    (reads : PooledQuote.Observations e cash) : PooledQuote.observedSum s cash ≤ budget s := by
  rw [PooledQuote.observed_total e valid reads]
  apply Nat.add_le_add (active_quotes s.active valid.1 e.mature)
  have pools (ts : List PooledRun.Tranche) (wf : ∀ t ∈ ts, t.pool.WellFormed) :
      (ts.map fun t => t.pool.quotes).sum ≤ (ts.map fun t => t.pool.budget).sum := by
    induction ts with
    | nil => exact Nat.le_refl _
    | cons t ts ih =>
      exact Nat.add_le_add (PooledFrozen.quotes_le_budget _ (wf _ (by simp)))
        (ih fun r hr => wf _ (by simp [hr]))
  exact pools _ valid.2

private theorem pool_cash (b : Book) (u : Nat) :
    (release ⟨b.cash, b.escrow, b.carry, b.weight⟩ u true true).1 * b.weight ≤ u * b.cash := by
  by_cases full : u = b.weight
  · simp [release, full, Nat.mul_comm]
  · have hn : b.net ≤ b.cash * scale := Nat.sub_le ..
    let amount := scaledValue u b.net b.weight
    simp only [release, if_neg full, Bool.and_self]
    change amount / scale * b.weight ≤ u * b.cash
    apply Nat.le_of_mul_le_mul_right _ scale_pos
    calc
      amount / scale * b.weight * scale = amount / scale * scale * b.weight := Nat.mul_right_comm ..
      _ ≤ amount * b.weight := Nat.mul_le_mul_right _ (Nat.div_mul_le_self ..)
      _ ≤ u * b.net := by simp only [amount, scaled_eq]; exact Nat.div_mul_le_self ..
      _ ≤ u * b.cash * scale := by rw [Nat.mul_assoc]; exact Nat.mul_le_mul_left _ hn

/-- A reservation may round both the unit conversion and the cash transfer.
    When every remaining active claim is zero, its new allowance is zero
    and the frozen budget fits the old actor allowance for any opening cash. -/
private theorem move_claims_data (b active : Book) (pool : PooledFrozen.Pool) (u : Nat)
    (valid : b.WellFormed) (post : active.WellFormed) (poolValid : pool.WellFormed)
    (moves : claims active.questions = 0) (same : claims b.questions = claims pool.questions)
    (hu : 0 < u) (fit : u ≤ b.weight) (poolUnits : pool.tranche.units = u)
    (price : pool.tranche.cash * b.weight ≤ u * b.cash) :
    active.openingAllowance + pool.budget ≤ b.openingAllowance := by
  have residual : active.openingAllowance = 0 := by
    simp only [Book.openingAllowance, Book.potential, Book.value, moves, Nat.zero_mul, Nat.zero_div,
      Nat.zero_add, Nat.div_eq_of_lt post.2.2.2.1]
  rw [residual, Nat.zero_add, (PooledFrozen.budget_source pool poolValid).1, poolUnits]
  apply Nat.le_trans _ (gross_claim b valid)
  rw [same]
  let x := claims pool.questions
  change x * pool.tranche.cash / u ≤ x * b.cash / b.weight
  apply (Nat.le_div_iff_mul_le (by omega)).mpr
  apply Nat.le_of_mul_le_mul_right _ hu
  calc
    x * pool.tranche.cash / u * b.weight * u = x * pool.tranche.cash / u * u * b.weight := Nat.mul_right_comm ..
    _ ≤ x * pool.tranche.cash * b.weight := Nat.mul_le_mul_right _ (Nat.div_mul_le_self ..)
    _ ≤ x * b.cash * u := by
      simpa only [Nat.mul_assoc, Nat.mul_comm b.cash] using Nat.mul_le_mul_left x price

-- Expose the reserve's unit operand before reducing its source 256-bit prefix.
private def reserveAt (b : Book) (u : Nat) (qs rs : List Question) : Book × PooledFrozen.Pool :=
  let result := reservation ⟨b.cash, b.escrow, b.carry, b.weight⟩ u true true
  let active := result.1
  (⟨active.cash, active.fees, active.remainder, active.units,
    if active.units = 0 then 1 else b.targetNum,
    if active.units = 0 then 1 else b.targetDen, qs⟩, ⟨result.2, rs⟩)

private theorem source_reserve (b : Book) (c : PooledRun.Checkpoint) (qs rs : List Question) :
    PooledRun.reserve b c qs rs = reserveAt b c.reservedUnits qs rs := rfl

private theorem reserve_fields (b : Book) (u : Nat) (qs rs : List Question) :
    let z := reserveAt b u qs rs
    z.1.questions = qs ∧ z.2.questions = rs ∧ z.2.tranche.units = u ∧
    z.2.tranche.cash * b.weight ≤ u * b.cash := ⟨rfl, rfl, rfl, pool_cash b u⟩

theorem move_claims (b : Book) (c : PooledRun.Checkpoint) (cohort remaining : List Question)
    (valid : b.WellFormed) (selected : c.Selects b cohort remaining)
    (post : (PooledRun.reserve b c remaining cohort).1.WellFormed)
    (moves : claims remaining = 0) :
    let result := PooledRun.reserve b c remaining cohort
    result.1.openingAllowance + result.2.budget ≤ b.openingAllowance := by
  have split : claims b.questions = claims cohort + claims remaining := by
    simpa [claims, List.sum_append_nat] using (selected.partition.map Question.claim).sum_nat
  have splitUnits : units b.questions = units cohort + units remaining := by
    simpa [units, List.sum_append_nat] using (selected.partition.map Question.units).sum_nat
  have fit : c.reservedUnits ≤ b.weight := by
    rw [selected.weight]
    exact Nat.le_trans (Nat.le_add_right _ _) (splitUnits ▸ valid.2.2.1)
  have wf := (PooledRun.reserve_accounting valid selected).1
  rw [source_reserve] at post wf ⊢
  obtain ⟨aq, fq, fu, cash⟩ := reserve_fields b c.reservedUnits remaining cohort
  exact move_claims_data _ _ _ _ valid post wf (aq ▸ moves)
    (by rw [fq, split, moves, Nat.add_zero]) selected.positive fit fu cash

private theorem split_exact (b : Book) (u raw : Nat) (qs rs : List Question)
    (wf : b.WellFormed) (partialWeight : u < b.weight)
    (exactCash : u * b.net = raw * scale * b.weight) :
    let z := reserveAt b u qs rs
    z.1.net * b.weight = b.net * z.1.weight ∧ z.1.carry = b.carry ∧
    z.2.tranche.cash * scale * b.weight = z.2.tranche.units * b.net := by
  have hw : 0 < b.weight := by omega
  have value : scaledValue u b.net b.weight = raw * scale := by
    rw [scaled_eq, exactCash, Nat.mul_div_cancel _ hw]
  have rem : carry b.carry (scaledValue u b.net b.weight % scale) = (0, b.carry) := by
    rw [value, Nat.mul_mod_left, carry, Nat.add_zero, Nat.div_eq_of_lt wf.2.2.2.1, Nat.mod_eq_of_lt wf.2.2.2.1]
  have releaseNet := (funded_release b.cash b.escrow b.carry u b.weight wf.2.2.2.2.1 partialWeight).2.2.2.2
  change netCash (b.cash - (carry b.carry (scaledValue u b.net b.weight % scale)).1 -
    scaledValue u b.net b.weight / scale) (carry b.carry (scaledValue u b.net b.weight % scale)).2 +
    scaledValue u b.net b.weight = b.net at releaseNet
  rw [rem, value, Nat.mul_div_cancel _ scale_pos] at releaseNet
  have price := congrArg (· * b.weight) releaseNet
  dsimp only at price
  rw [Nat.add_mul, ← exactCash] at price
  have outputs : (release ⟨b.cash, b.escrow, b.carry, b.weight⟩ u true true) =
      (raw, ⟨b.cash - 0 - raw, b.escrow + 0, b.carry, b.weight - u⟩) := by
    simp only [release, if_neg (Nat.ne_of_lt partialWeight), Bool.and_self]
    change (scaledValue u b.net b.weight / scale, _) = _
    rw [value, Nat.mul_div_cancel _ scale_pos]
    unfold Book.net at rem value
    rw [value] at rem
    simp only [ActiveBook.net, rem, value, Nat.mul_div_cancel _ scale_pos]
  dsimp only [reserveAt, reservation]
  rw [outputs]
  change netCash (b.cash - 0 - raw) b.carry * b.weight = b.net * (b.weight - u) ∧
    b.carry = b.carry ∧ raw * scale * b.weight = u * b.net
  rw [Nat.mul_sub, Nat.mul_comm b.net u]
  exact ⟨by omega, rfl, exactCash.symm⟩

private theorem floor_ratio (x n d target w : Nat)
    (price : n * w ≤ target * d) : x * n / d * w ≤ x * target := by
  by_cases zero : d = 0
  · simp [zero]
  apply Nat.le_of_mul_le_mul_right _ (Nat.pos_of_ne_zero zero)
  calc
    x * n / d * w * d = x * n / d * d * w := Nat.mul_right_comm ..
    _ ≤ x * n * w := Nat.mul_le_mul_right _ (Nat.div_mul_le_self ..)
    _ ≤ x * target * d := by simpa only [Nat.mul_assoc] using Nat.mul_le_mul_left x price

private theorem priced_budget (b next : Book) (pool : PooledFrozen.Pool)
    (wf : pool.WellFormed) (hw : 0 < b.weight)
    (partition : claims b.questions = claims next.questions + claims pool.questions)
    (activePrice : next.net * b.weight = b.net * next.weight) (rem : next.carry = b.carry)
    (frozenPrice : pool.tranche.cash * scale * b.weight = pool.tranche.units * b.net) :
    next.openingAllowance + pool.budget ≤ b.openingAllowance := by
  let a := claims next.questions
  let f := claims pool.questions
  have aa : next.value * b.weight ≤ a * b.net := floor_ratio _ _ _ _ _ (Nat.le_of_eq activePrice)
  have ff : pool.budget * scale * b.weight ≤ f * b.net := by
    have prod : pool.tranche.cash * (scale * b.weight) ≤ b.net * pool.tranche.units := by
      rw [← Nat.mul_assoc, frozenPrice, Nat.mul_comm]
      exact Nat.le_refl _
    have bound := floor_ratio f _ _ _ _ prod
    simpa only [Nat.mul_assoc, (PooledFrozen.budget_source pool wf).1, f] using bound
  have combine : next.value + pool.budget * scale ≤ b.value := by
    apply (Nat.le_div_iff_mul_le hw).mpr
    rw [Nat.add_mul, partition, Nat.add_mul]
    exact Nat.add_le_add aa ff
  apply (Nat.le_div_iff_mul_le scale_pos).mpr
  rw [Nat.add_mul]
  have active := Nat.div_mul_le_self next.potential scale
  change next.openingAllowance * scale ≤ next.value + next.carry at active
  unfold Book.potential
  omega

theorem exact_reservation (b : Book) (c : PooledRun.Checkpoint) (qs rs : List Question)
    (valid : b.WellFormed) (selected : c.Selects b rs qs) (partialWeight : c.reservedUnits < b.weight)
    (exactCash : ∃ raw, c.reservedUnits * b.net = raw * scale * b.weight) :
    let result := PooledRun.reserve b c qs rs
    result.1.openingAllowance + result.2.budget ≤ b.openingAllowance := by
  obtain ⟨raw, exactValue⟩ := exactCash
  rw [source_reserve]
  obtain ⟨active, rem, frozen⟩ := split_exact b _ raw qs rs valid partialWeight exactValue
  have wf := (PooledRun.reserve_accounting valid selected).1
  rw [source_reserve] at wf
  apply priced_budget b _ _ wf (Nat.zero_lt_of_lt partialWeight) _ active rem frozen
  obtain ⟨aq, fq, _, _⟩ := reserve_fields b c.reservedUnits qs rs
  rw [aq, fq, Nat.add_comm]
  simpa [claims, List.sum_append_nat] using (selected.partition.map Question.claim).sum_nat

theorem full_moves {b : Book} {c : PooledRun.Checkpoint} {rs qs : List Question} (valid : b.WellFormed) (sel : c.Selects b rs qs)
    (full : c.reservedUnits = b.weight) : claims qs = 0 := by
  have split : units b.questions = units rs + units qs := by
    simpa [units, List.sum_append_nat] using (sel.partition.map Question.units).sum_nat
  have cap := valid.2.2.1
  have u := sel.weight
  have actor := claims_le qs (fun q hq => valid.2.1 q
    (sel.partition.mem_iff.mpr (List.mem_append_right _ hq)))
  omega

/-- Each constructor keeps the corresponding PooledRun operation. A checkpoint
    crossing both sides with nonzero actor claims must have an exact raw cut. -/
inductive Step : PooledRun.State → Nat → Nat → PooledRun.State → Prop where
  | ordinary : Portfolio.Step s.active d p b → Step s d p {s with active := b}
  | freeze (c : PooledRun.Checkpoint) (cohort remaining : List Question) (id : Nat)
      (selected : c.Selects s.active cohort remaining)
      (fresh : id ≠ 0 ∧ id ∉ s.tranches.map PooledRun.Tranche.id)
      (covered : claims remaining = 0 ∨
        ∃ raw, c.reservedUnits * s.active.net = raw * scale * s.active.weight) :
      Step s 0 0 ⟨(PooledRun.reserve s.active c remaining cohort).1,
        ⟨id, (PooledRun.reserve s.active c remaining cohort).2⟩ :: s.tranches⟩
  | burn (left right : List PooledRun.Tranche) (t : PooledRun.Tranche) (next : PooledFrozen.Pool)
      (selected : s.tranches = left ++ t :: right) (burn : PooledFrozen.Step t.pool paid next) :
      Step s 0 paid {s with tranches := left ++ {t with pool := next} :: right}

theorem Step.source (step : Step s d p z) : PooledRun.Step s d p z := by
  cases step with
  | ordinary h => exact .ordinary h
  | freeze c rs qs id choice fresh _ => exact .freeze c rs qs id choice fresh
  | burn left right t next choice burn => exact .burn left right t next choice burn

theorem Step.bound (step : Step s d p z) (valid : s.Valid) (post : z.active.WellFormed) :
    p + budget z ≤ budget s + d := by
  cases step with
  | ordinary h =>
    have bound := h.potential_bound
    have rounded := Nat.div_le_div_right (c := scale) bound
    rw [Nat.add_mul_div_right _ _ scale_pos, Nat.add_mul_div_right _ _ scale_pos] at rounded
    simp only [budget, Book.openingAllowance]
    omega
  | freeze c rs qs id choice fresh covered =>
    have fit : c.reservedUnits ≤ s.active.weight := by
      have split : units s.active.questions = units rs + units qs := by
        simpa [units, List.sum_append_nat] using (choice.partition.map Question.units).sum_nat
      rw [choice.weight]
      exact Nat.le_trans (Nat.le_add_right _ _) (split ▸ valid.1.2.2.1)
    have bound : let r := PooledRun.reserve s.active c qs rs
        r.1.openingAllowance + r.2.budget ≤ s.active.openingAllowance := by
      rcases covered with moved | price
      · exact move_claims _ _ _ _ valid.1 choice post moved
      · by_cases full : c.reservedUnits = s.active.weight
        · exact move_claims _ _ _ _ valid.1 choice post (full_moves valid.1 choice full)
        · exact exact_reservation _ _ _ _ valid.1 choice (Nat.lt_of_le_of_ne fit full) price
    simp only [budget, List.map_cons, List.sum_cons, Nat.zero_add, Nat.add_zero, ← Nat.add_assoc]
    exact Nat.add_le_add_right bound _
  | burn left right t next choice burn =>
    have bound := (burn.accounting (valid.2 t (by simp [choice]))).2.2
    simp only [budget, choice, List.map_append, List.map_cons, List.sum_append_nat, List.sum_cons,
      Nat.add_zero]
    omega

inductive History (opening : PooledRun.State) : Nat → Nat → PooledRun.State → Prop where
  | start : opening.Valid → History opening 0 0 opening
  | next : History opening d p s → Step s added paid z → z.active.WellFormed →
      History opening (d + added) (p + paid) z

theorem History.accounted (h : History opening d p z) :
    PooledRun.Run opening d p z ∧ p + budget z ≤ d + budget opening := by
  induction h with
  | start wf => exact ⟨.nil wf, Nat.le_refl _⟩
  | next _ step wf ih =>
    have change := step.bound ih.1.accounting.1 wf
    exact ⟨.snoc ih.1 step.source wf, by have := ih.2; omega⟩

private theorem History.initial (h : History opening d p z) : opening.Valid := by
  induction h with
  | start wf => exact wf
  | next _ _ _ ih => exact ih

theorem deposits_only (h : History opening d p z)
    (empty : ∀ q ∈ opening.active.questions, q.held = 0)
    (frozen : ∀ t ∈ opening.tranches, ∀ q ∈ t.pool.questions, q.held = 0)
    (e : PooledQuote.Endpoint z) (reads : PooledQuote.Observations e cash) :
    p + PooledQuote.observedSum z cash ≤ d := by
  have initial := h.initial
  have active : opening.active.openingAllowance = 0 := by
    simp only [Book.openingAllowance, Book.potential, Book.value, claims_zero _ empty, Nat.zero_mul,
      Nat.zero_div, Nat.zero_add, Nat.div_eq_of_lt initial.1.2.2.2.1]
  have pools : (opening.tranches.map fun t => t.pool.budget) = opening.tranches.map (fun _ => 0) := by
    apply List.map_congr_left
    intro t ht
    rw [(PooledFrozen.budget_source _ (initial.2 t ht)).1, claims_zero _ (frozen t ht), Nat.zero_mul, Nat.zero_div]
  obtain ⟨run, bound⟩ := h.accounted
  have zero : budget opening = 0 := by simp [budget, active, pools, List.map_const']
  have endpoint := observed_budget e run.accounting.1 reads
  omega

/-- A positive shared position before and after the raw-exact cut. Each
    question has one actor share and one share held by somebody else. -/
example :
    let a : Question := ⟨1, 2, 2, 1⟩
    let b : Question := ⟨2, 2, 2, 1⟩
    let book : Book := ⟨20, 0, 0, 4, 1, 1, [a, b]⟩
    let c : PooledRun.Checkpoint := ⟨0, 2, 2, 0, 0, 2, 0, fun k => if k = 1 then 1 else 0, fun _ => 0⟩
    let result := PooledRun.reserve book c [b] [a]
    book.openingAllowance = 10 ∧ result.1.openingAllowance = 5 ∧
    result.2.budget = 5 ∧ result.2.tranche.cash = 10 := by decide

end Inv67.Passive

#print axioms Inv67.Passive.gross_claim
#print axioms Inv67.Passive.active_quotes
#print axioms Inv67.Passive.observed_budget
#print axioms Inv67.Passive.move_claims
#print axioms Inv67.Passive.exact_reservation
#print axioms Inv67.Passive.full_moves
#print axioms Inv67.Passive.Step.source
#print axioms Inv67.Passive.Step.bound
#print axioms Inv67.Passive.History.accounted
#print axioms Inv67.Passive.deposits_only
