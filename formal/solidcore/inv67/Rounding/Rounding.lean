import Passive.Passive

namespace Inv67.Rounding
open Inv66 Inv07.Current Portfolio

-- The price of the surviving units changes by the prefix division's remainder.
-- Multiplying through both positive denominators retains that remainder exactly.
theorem residual_floor (a n w u : Nat) (cut : u < w) (cap : a ≤ w - u) :
    let v := u * n / w
    let old := a * n / w
    let next := a * (n - v) / (w - u)
    old ≤ next ∧ next ≤ old + 1 := by
  let v := u * n / w
  have hw : 0 < w := by omega
  have hrest : 0 < w - u := by omega
  have hv : v ≤ n := floor_le _ _ _ (by omega)
  have divEq := Nat.div_add_mod (u*n) w
  change w * v + u*n % w = u*n at divEq
  have price : (n-v)*w = n*(w-u) + u*n%w := by
    rw [Nat.sub_mul, Nat.mul_sub, Nat.mul_comm v w, Nat.mul_comm n u]
    have capU := Nat.mul_le_mul_right n (Nat.le_of_lt cut)
    rw [Nat.mul_comm w n] at capU
    omega
  have joined : a*(n-v)*w = a*n*(w-u) + a*(u*n%w) := by
    rw [Nat.mul_assoc, price, Nat.mul_add, ← Nat.mul_assoc]
  have low := Nat.div_mul_le_self (a*n) w
  have high := (Nat.div_lt_iff_lt_mul hw).mp (Nat.lt_succ_self (a*n/w))
  have small : a*(u*n%w) < w*(w-u) :=
    Nat.lt_of_le_of_lt (Nat.mul_le_mul_right _ cap)
      (by rw [Nat.mul_comm w]; exact Nat.mul_lt_mul_of_pos_left (Nat.mod_lt _ hw) hrest)
  change a*n/w ≤ a*(n-v)/(w-u) ∧ a*(n-v)/(w-u) ≤ a*n/w+1
  constructor
  · apply (Nat.le_div_iff_mul_le hrest).mpr
    apply Nat.le_of_mul_le_mul_right _ hw
    rw [Nat.mul_right_comm (a*n/w), joined]
    exact Nat.le_trans (Nat.mul_le_mul_right _ low) (Nat.le_add_right _ _)
  · apply Nat.lt_succ_iff.mp
    apply (Nat.div_lt_iff_lt_mul hrest).mpr
    apply Nat.lt_of_mul_lt_mul_right
    calc
      a*(n-v)*w < (a*n/w+1)*w*(w-u) + w*(w-u) := by
        rw [joined]
        exact Nat.add_lt_add (Nat.mul_lt_mul_of_pos_right high hrest) small
      _ = (a*n/w+1+1)*(w-u)*w := by
        rw [Nat.mul_right_comm (a*n/w+1+1), Nat.add_mul (a*n/w+1) 1, Nat.one_mul, Nat.add_mul]
        rw [Nat.add_mul _ w]

private theorem frozen_floor (f n w u : Nat) (hu : 0 < u) (hw : 0 < w) :
    (f * (u*n/w/scale) / u) * scale ≤ f*n/w := by
  apply (Nat.le_div_iff_mul_le hw).mpr
  apply Nat.le_of_mul_le_mul_right _ hu
  let p := u*n/w/scale
  have hp : p*scale*w ≤ u*n :=
    Nat.le_trans (Nat.mul_le_mul_right w (Nat.div_mul_le_self ..)) (Nat.div_mul_le_self ..)
  calc
    (f*p/u)*scale*w*u = ((f*p/u)*u)*scale*w := by ac_rfl
    _ ≤ f*p*scale*w := Nat.mul_le_mul_right _ (Nat.mul_le_mul_right _ (Nat.div_mul_le_self ..))
    _ ≤ f*n*u := by
      simpa only [Nat.mul_zero, Nat.zero_add, Nat.mul_assoc, Nat.mul_comm u n] using Nat.mul_le_mul_left f hp

structure Ledger where
  rise : Nat
  savings : Nat

def ledger (a f n w u : Nat) : Ledger :=
  let v := u*n/w
  let prior := a*n/w
  let next := a*(n-v)/(w-u)
  let frozen := f*(v/scale)/u
  ⟨next-prior, (a+f)*n/w-prior-frozen*scale⟩

theorem split_identity (a f n w u : Nat) (cut : u < w) (hu : 0 < u) (cap : a ≤ w-u) :
    let v := u*n/w
    let l := ledger a f n w u
    l.rise ≤ 1 ∧ a*(n-v)/(w-u) + (f*(v/scale)/u)*scale + l.savings =
      (a+f)*n/w + l.rise := by
  have hw : 0 < w := by omega
  obtain ⟨lo, hi⟩ := residual_floor a n w u cut cap
  have frozen := frozen_floor f n w u hu hw
  have join : a*n/w + f*n/w ≤ (a+f)*n/w := by
    apply (Nat.le_div_iff_mul_le hw).mpr
    rw [Nat.add_mul, Nat.add_mul]
    exact Nat.add_le_add (Nat.div_mul_le_self ..) (Nat.div_mul_le_self ..)
  dsimp only [ledger]
  omega

private def reserveAt (b : Book) (u : Nat) (qs rs : List Question) : Book × PooledFrozen.Pool :=
  let result := reservation ⟨b.cash, b.escrow, b.carry, b.weight⟩ u true true
  let active := result.1
  (⟨active.cash, active.fees, active.remainder, active.units,
    if active.units = 0 then 1 else b.targetNum,
    if active.units = 0 then 1 else b.targetDen, qs⟩, ⟨result.2, rs⟩)

private theorem source_reserve (b : Book) (c : PooledRun.Checkpoint) (qs rs : List Question) :
    PooledRun.reserve b c qs rs = reserveAt b c.reservedUnits qs rs := rfl

private theorem reserve_fields (b : Book) (u : Nat) (qs rs : List Question)
    (wf : b.WellFormed) (cut : u < b.weight) :
    let z := reserveAt b u qs rs
    let v := u*b.net/b.weight
    z.1.net = b.net-v ∧ z.1.weight = b.weight-u ∧ z.1.questions = qs ∧
    z.2.questions = rs ∧ z.2.tranche.units = u ∧ z.2.tranche.cash = v/scale ∧
    z.1.carry = (carry b.carry (v%scale)).2 := by
  have bal := (funded_release b.cash b.escrow b.carry u b.weight wf.2.2.2.2.1 cut).2.2.2.2
  simp only [reserveAt, reservation, release, if_neg (Nat.ne_of_lt cut), Bool.and_self, if_true]
  refine ⟨?_, trivial, trivial, trivial, trivial, ?_, ?_⟩
  · change netCash _ _ = _
    rw [← scaled_eq]
    change netCash (b.cash - (carry b.carry (scaledValue u b.net b.weight % scale)).1 -
      scaledValue u b.net b.weight / scale) (carry b.carry (scaledValue u b.net b.weight % scale)).2 +
      scaledValue u b.net b.weight = b.net at bal
    exact Nat.eq_sub_of_add_eq bal
  · rw [← scaled_eq]; rfl
  · rw [← scaled_eq]; rfl

private theorem claims_fit (qs : List Question) (wf : ∀ q ∈ qs, q.WellFormed) : claims qs ≤ units qs := by
  induction qs with
  | nil => exact Nat.le_refl _
  | cons q qs ih =>
    exact Nat.add_le_add (floor_le _ _ _ (wf q (by simp)).1) (ih (fun r hr => wf _ (by simp [hr])))

/-- Exact scaled balance on every funded proper prefix, including positive
    surviving holdings, nonzero opening cash, and arbitrary other holders. -/
theorem partial_reserve (b : Book) (c : PooledRun.Checkpoint) (qs rs : List Question)
    (wf : b.WellFormed) (sel : c.Selects b rs qs) (cut : c.reservedUnits < b.weight) :
    let z := PooledRun.reserve b c qs rs
    let l := ledger (claims qs) (claims rs) b.net b.weight c.reservedUnits
    l.rise ≤ 1 ∧ z.1.potential + z.2.budget*scale + l.savings + b.carry =
      b.potential + l.rise + z.1.carry := by
  have valid := (PooledRun.reserve_accounting wf sel).1
  have claimsSum : claims b.questions = claims rs + claims qs := by
    simpa [claims, List.sum_append_nat] using (sel.partition.map Question.claim).sum_nat
  have unitsSum : units b.questions = units rs + units qs := by
    simpa [units, List.sum_append_nat] using (sel.partition.map Question.units).sum_nat
  have cap := claims_fit qs (fun q h => wf.2.1 q (sel.partition.mem_iff.mpr (List.mem_append_right _ h)))
  have cap' : claims qs ≤ b.weight - c.reservedUnits := by
    have := wf.2.2.1
    rw [sel.weight]
    omega
  have balance := split_identity (claims qs) (claims rs) b.net b.weight c.reservedUnits cut sel.positive cap'
  rw [source_reserve] at valid ⊢
  obtain ⟨net, weight, aq, fq, fu, cash, _⟩ := reserve_fields b c.reservedUnits qs rs wf cut
  have raw := (PooledFrozen.budget_source _ valid).1
  rw [fq, fu, cash] at raw
  dsimp only
  refine ⟨balance.1, ?_⟩
  rw [Book.potential, Book.value, net, weight, aq, raw, Book.potential, Book.value, claimsSum, Nat.add_comm (claims rs)]
  have := balance.2
  omega

/-- The extra active potential charged by a proper cut is bounded by the
    fractional raw-unit dust plus one scaled unit before floor savings. -/
theorem partial_charge (b : Book) (c : PooledRun.Checkpoint) (qs rs : List Question)
    (wf : b.WellFormed) (sel : c.Selects b rs qs) (cut : c.reservedUnits < b.weight) :
    let z := PooledRun.reserve b c qs rs
    let l := ledger (claims qs) (claims rs) b.net b.weight c.reservedUnits
    l.rise + z.1.carry ≤ b.carry + (c.reservedUnits*b.net/b.weight)%scale + 1 := by
  have rise := (partial_reserve b c qs rs wf sel cut).1
  rw [source_reserve]
  have next := (reserve_fields b c.reservedUnits qs rs wf cut).2.2.2.2.2.2
  dsimp only
  rw [next]
  unfold carry
  have bound := Nat.mod_le (b.carry + (c.reservedUnits*b.net/b.weight)%scale) scale
  omega

attribute [local irreducible] PooledRun.reserve PooledRun.Checkpoint.reservedUnits
def scaled (k : Nat) (s : PooledRun.State) : Nat :=
  s.active.potential + (s.tranches.map fun t => t.pool.budget).sum * k

-- Only a newly reserved proper prefix contributes entries to these counters.
-- Carry is stored separately so successive positive and negative changes cancel.
inductive Entries : PooledRun.State → Nat → Nat → PooledRun.State → Nat → Nat → Prop where
  | ordinary : Portfolio.Step s.active d p b → Entries s d p {s with active := b} 0 0
  | freeze (c : PooledRun.Checkpoint) (qs rs : List Question) (id : Nat)
      (sel : c.Selects s.active rs qs) (cut : c.reservedUnits < s.active.weight) :
      Entries s 0 0 ⟨(PooledRun.reserve s.active c qs rs).1, ⟨id, (PooledRun.reserve s.active c qs rs).2⟩ :: s.tranches⟩
        ((ledger (claims qs) (claims rs) s.active.net s.active.weight c.reservedUnits).rise + (PooledRun.reserve s.active c qs rs).1.carry)
        ((ledger (claims qs) (claims rs) s.active.net s.active.weight c.reservedUnits).savings + s.active.carry)
  | full (c : PooledRun.Checkpoint) (qs rs : List Question) (id : Nat)
      (sel : c.Selects s.active rs qs) (whole : c.reservedUnits = s.active.weight) :
      Entries s 0 0 ⟨(PooledRun.reserve s.active c qs rs).1, ⟨id, (PooledRun.reserve s.active c qs rs).2⟩ :: s.tranches⟩ 0 0
  | burn (left right : List PooledRun.Tranche) (t : PooledRun.Tranche) (next : PooledFrozen.Pool)
      (selected : s.tranches = left ++ t :: right) (burn : PooledFrozen.Step t.pool paid next) :
      Entries s 0 paid {s with tranches := left ++ {t with pool := next} :: right} 0 0

private theorem full_zero (b : Book) (qs rs : List Question) :
    (reserveAt b b.weight qs rs).1.potential = 0 := by
  simp [reserveAt, reservation, release, Book.potential, Book.value]

private theorem ordinary_add (a b p d f : Nat) (h : a+p ≤ b+d) : a+f+p ≤ b+f+d := by omega
private theorem freeze_add (a f save c b rise next prior : Nat)
    (h : a+f+save+c = b+rise+next) : a+(f+prior)+(save+c) ≤ b+prior+(rise+next) := by omega
private theorem pool_sub (a left post right paid old : Nat) (h : paid+post ≤ old) :
    a+(left+(post+right))+paid ≤ a+(left+(old+right)) := by omega
private theorem chain (a b c d p gain save d' p' gain' save' : Nat)
    (h : b+p+save ≤ a+d+gain) (step : c+p'+save' ≤ b+d'+gain') :
    c+(p+p')+(save+save') ≤ a+(d+d')+(gain+gain') := by omega

theorem Entries.bound (k : Nat) (hk : k = scale) (e : Entries s d p z up down) (valid : s.Valid) (post : z.active.WellFormed) :
    scaled k z + p*k + down ≤ scaled k s + d*k + up := by
  cases e with
  | ordinary step =>
    have := step.potential_bound
    rw [← hk] at this
    simp only [scaled, Nat.add_zero]
    exact ordinary_add _ _ _ _ _ this
  | freeze c qs rs id sel cut =>
    have := (partial_reserve s.active c qs rs valid.1 sel cut).2
    rw [← hk] at this
    simp only [scaled, List.map_cons, List.sum_cons, Nat.add_mul, Nat.zero_mul, Nat.add_zero]
    exact freeze_add _ _ _ _ _ _ _ _ this
  | full c qs rs id sel whole =>
    have bound := Passive.move_claims s.active c rs qs valid.1 sel post (Passive.full_moves valid.1 sel whole)
    dsimp only at bound
    have zero : (PooledRun.reserve s.active c qs rs).1.potential = 0 := by
      rw [source_reserve, whole]
      exact full_zero ..
    unfold Book.openingAllowance at bound
    rw [zero, Nat.zero_div, Nat.zero_add] at bound
    have cash := (Nat.le_div_iff_mul_le (show 0 < scale by decide)).mp bound
    rw [← hk] at cash
    simp only [scaled, zero, Nat.zero_add, List.map_cons, List.sum_cons, Nat.add_mul,
      Nat.zero_mul, Nat.add_zero]
    exact Nat.add_le_add_right cash _
  | burn left right t next selected burn =>
    have cash := Nat.mul_le_mul_right k (burn.accounting (valid.2 t (by simp [selected]))).2.2
    simp only [scaled, selected, List.map_append, List.map_cons, List.sum_append_nat, List.sum_cons,
      Nat.add_mul, Nat.zero_mul, Nat.add_zero] at cash ⊢
    exact pool_sub _ _ _ _ _ _ cash

inductive History (opening : PooledRun.State) : Nat → Nat → PooledRun.State → Nat → Nat → Prop where
  | start : opening.Valid → History opening 0 0 opening 0 0
  | next : History opening d p s up down → PooledRun.Step s deposit paid z →
      z.active.WellFormed → Entries s deposit paid z gain saving →
      History opening (d+deposit) (p+paid) z (up+gain) (down+saving)

theorem annotate (run : PooledRun.Run opening d p z) : ∃ up down, History opening d p z up down := by
  induction run with
  | nil valid => exact ⟨0, 0, .start valid⟩
  | @snoc _ _ s _ _ z run step post ih =>
    obtain ⟨_, _, h⟩ := ih
    obtain ⟨gain, saving, entry⟩ : ∃ g l, Entries s _ _ z g l := by
      cases step with
      | ordinary op => exact ⟨_, _, .ordinary op⟩
      | burn a b t n sel op => exact ⟨_, _, .burn a b t n sel op⟩
      | freeze c rs qs id sel fresh =>
        have unitsSum : units s.active.questions = units rs + units qs := by
          simpa [units, List.sum_append_nat] using (sel.partition.map Question.units).sum_nat
        have cap := run.accounting.1.1.2.2.1
        by_cases whole : c.reservedUnits = s.active.weight
        · exact ⟨_, _, .full c qs rs id sel whole⟩
        · apply Exists.intro _; apply Exists.intro _
          apply Entries.freeze c qs rs id sel
          have := sel.weight
          omega
    exact ⟨_, _, .next h step post entry⟩

theorem History.accounted (k : Nat) (hk : k = scale) (h : History o d p z up down) :
    z.Valid ∧ scaled k z + p*k + down ≤ scaled k o + d*k + up := by
  induction h with
  | start wf => exact ⟨wf, by simp⟩
  | next _ step post entry ih =>
    have := entry.bound k hk ih.1 post
    refine ⟨(step.accounting ih.1 post).1, ?_⟩
    rw [Nat.add_mul, Nat.add_mul]
    exact chain _ _ _ _ _ _ _ _ _ _ _ ih.2 this

theorem observed_scaled (k : Nat) (hk : k = scale) (e : PooledQuote.Endpoint s)
    (wf : s.Valid) (reads : PooledQuote.Observations e cash) :
    PooledQuote.observedSum s cash * k ≤ scaled k s := by
  have observed := Nat.mul_le_mul_right k (Passive.observed_budget e wf reads)
  unfold Passive.budget Book.openingAllowance at observed
  rw [← hk, Nat.add_mul] at observed
  exact Nat.le_trans observed (Nat.add_le_add_right (Nat.div_mul_le_self ..) _)

def endpointMargin (z : PooledRun.State) (cash : Nat → Nat) : Nat :=
  scaled scale z - PooledQuote.observedSum z cash * scale

private theorem close_raw (old up down post observed p d k : Nat)
    (accounted : post+p*k+down ≤ old+d*k+up) (reads : observed*k ≤ post)
    (margin : old+up < down+(post-observed*k)+k) : p+observed ≤ d := by
  apply Nat.lt_succ_iff.mp
  apply Nat.lt_of_mul_lt_mul_right (?_ : (p+observed)*k < d.succ*k)
  rw [Nat.add_mul, Nat.succ_mul]
  omega

/-- Raw-unit no-profit after all observed public quotes. Fractional terminal
    value which those reads cannot collect offsets the prefix rounding charges. -/
theorem endpoint_bound (h : History o d p z up down) (e : PooledQuote.Endpoint z)
    (reads : PooledQuote.Observations e cash)
    (headroom : scaled scale o + up < down + endpointMargin z cash + scale) :
    p + PooledQuote.observedSum z cash ≤ d := by
  obtain ⟨wf, bound⟩ := h.accounted scale rfl
  exact close_raw _ _ _ _ _ _ _ _ bound
    (observed_scaled scale rfl e wf reads) headroom

/-- An unconditional raw-unit ceiling after all operations and public reads. -/
theorem observed_upper (h : History o d p z up down) (e : PooledQuote.Endpoint z)
    (reads : PooledQuote.Observations e cash) :
    p + PooledQuote.observedSum z cash ≤ d +
      (scaled scale o + up - (down + endpointMargin z cash)) / scale := by
  generalize hk : scale = k at *
  have valid := (h.accounted k hk.symm).1
  have bal := (h.accounted k hk.symm).2
  have obs := observed_scaled k hk.symm e valid reads
  have margin : endpointMargin z cash = scaled k z - PooledQuote.observedSum z cash*k := by
    unfold endpointMargin
    rw [hk]
  rw [margin]
  have pos : 0 < k := hk ▸ (by decide : 0 < scale)
  rw [Nat.add_comm d, ← Nat.add_mul_div_right _ d pos]
  apply (Nat.le_div_iff_mul_le pos).mpr
  rw [Nat.add_mul]
  omega

private theorem empty_claims (qs : List Question) (empty : ∀ q ∈ qs, q.held = 0) : claims qs = 0 := by
  induction qs with
  | nil => rfl
  | cons q qs ih =>
    change q.held*q.units/q.supply + claims qs = 0
    simp [empty q (by simp), ih (fun r hr => empty r (by simp [hr]))]

theorem opening_scaled (o : PooledRun.State) (wf : o.Valid)
    (active : ∀ q ∈ o.active.questions, q.held = 0)
    (frozen : ∀ t ∈ o.tranches, ∀ q ∈ t.pool.questions, q.held = 0) :
    scaled scale o = o.active.carry := by
  have pools : o.tranches.map (fun t => t.pool.budget) = o.tranches.map (fun _ => 0) := by
    apply List.map_congr_left
    intro t ht
    rw [(PooledFrozen.budget_source _ (wf.2 t ht)).1, empty_claims _ (frozen t ht), Nat.zero_mul, Nat.zero_div]
  simp [scaled, Book.potential, Book.value, empty_claims _ active, pools, List.map_const']

/-- Each new tranche costs at most one raw unit of cumulative rounding.
    A frozen burn replaces its tranche in place. -/
theorem Entries.tranche_charge (e : Entries s d p z gain saving) (valid : s.Valid) :
    gain + s.tranches.length * scale ≤ saving + z.tranches.length * scale := by
  cases e with
  | ordinary step => simp
  | freeze c qs rs id sel cut =>
    have bound := partial_charge _ c qs rs valid.1 sel cut
    dsimp only at bound
    have rem := Nat.mod_lt (c.reservedUnits * s.active.net / s.active.weight) (by decide : 0 < scale)
    simp only [List.length_cons, Nat.succ_mul]
    omega
  | full c qs rs id sel whole => simp [Nat.succ_mul]
  | burn left right t next selected burn => simp [selected]

theorem History.tranche_charge (h : History o d p z up down) :
    up + o.tranches.length * scale ≤ down + z.tranches.length * scale := by
  induction h with
  | start valid => simp
  | next prior step post entry ih =>
    have := entry.tranche_charge (prior.accounted scale rfl).1
    omega

private theorem opening_valid (run : PooledRun.Run o d p z) : o.Valid := by
  induction run with
  | nil wf => exact wf
  | snoc _ _ _ ih => exact ih

/-- With no opening holdings, only the tranches actually added during the
    sequence can contribute to the raw-unit excess in the endpoint bound. -/
theorem tranche_bound (run : PooledRun.Run o d p z) (e : PooledQuote.Endpoint z)
    (reads : PooledQuote.Observations e cash)
    (active : ∀ q ∈ o.active.questions, q.held = 0)
    (frozen : ∀ t ∈ o.tranches, ∀ q ∈ t.pool.questions, q.held = 0) :
    p + PooledQuote.observedSum z cash ≤ d + (z.tranches.length - o.tranches.length) := by
  obtain ⟨up, down, h⟩ := annotate run
  have bal := (h.accounted scale rfl).2
  have valid := opening_valid run
  rw [opening_scaled o valid active frozen] at bal
  have tracked := h.tranche_charge
  have observed := observed_scaled scale rfl e (h.accounted scale rfl).1 reads
  have carryLt := valid.1.2.2.2.1
  unfold scale at *
  omega

end Inv67.Rounding

#print axioms Inv67.Rounding.residual_floor
#print axioms Inv67.Rounding.split_identity
#print axioms Inv67.Rounding.partial_reserve
#print axioms Inv67.Rounding.partial_charge
#print axioms Inv67.Rounding.annotate
#print axioms Inv67.Rounding.History.accounted
#print axioms Inv67.Rounding.observed_scaled
#print axioms Inv67.Rounding.endpoint_bound
#print axioms Inv67.Rounding.observed_upper
#print axioms Inv67.Rounding.opening_scaled
#print axioms Inv67.Rounding.Entries.tranche_charge
#print axioms Inv67.Rounding.History.tranche_charge
#print axioms Inv67.Rounding.tranche_bound
