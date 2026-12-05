import PooledQuote.Correspondence

set_option maxRecDepth 1024

namespace Inv67.PassivePrincipal
open Inv66 Inv07.Current Portfolio

/-- Units of permanently active questions outside the actor's and checkpoint's lists. -/
def outside (b : Book) := b.weight - units b.questions

private theorem account_valid {b : Book} {q : Question} (v : b.WellFormed) (h : q ∈ b.questions) : (b.account q).WellFormed := by
  obtain ⟨l,r,eq⟩ := List.append_of_mem h
  have cap := v.2.2.1
  simp [eq, units, List.sum_append_nat] at cap
  exact ⟨(v.2.1 q h).1, by change q.units ≤ b.weight; omega, (v.2.1 q h).2,
    v.2.2.2.1, v.2.2.2.2.1, v.2.2.2.2.2.1⟩

private theorem ordinary_price (step : Portfolio.Step b d p z) (pos : 0 < b.weight)
    (funded : b.weight * n ≤ b.net * w) : z.weight * n ≤ z.net * w := by
  cases step with
  | mint l r q deposit sel valid positive shares _ =>
    exact (Inv67.Step.mint (b.account q) d positive shares
      (account_valid (q := q) valid (by simp [sel]))).keeps_funded (num := n) (den := w) funded (fun h => absurd h (Nat.ne_of_gt pos))
  | redeem l r q shares sel valid positive owned =>
    exact (Inv67.Step.redeem (b.account q) shares positive owned
      (account_valid (q := q) valid (by simp [sel]))).keeps_funded (num := n) (den := w) funded (fun h => absurd h (Nat.ne_of_gt pos))

private theorem price_step (aw bw an bn u v : Nat) (newW : aw + u = bw)
    (newN : an + v = bn) (hv : v*bw ≤ u*bn) : aw*bn ≤ an*bw := by
  have sumW := congrArg (· * bn) newW
  have sumN := congrArg (· * bw) newN
  simp only [Nat.add_mul] at sumW sumN
  rw [Nat.mul_comm bw bn] at sumW
  omega

private theorem release_fields (b : Book) (u : Nat) (valid : b.WellFormed) (cut : u < b.weight) :
    let a := (release ⟨b.cash,b.escrow,b.carry,b.weight⟩ u true true).2
    a.units = b.weight - u ∧ netCash a.cash a.remainder + scaledValue u b.net b.weight = b.net := by
  have balance := (funded_release b.cash b.escrow b.carry u b.weight
    valid.2.2.2.2.1 cut).2.2.2.2
  constructor
  · simp [release, Nat.ne_of_lt cut]
  · simpa [release, Nat.ne_of_lt cut, Book.net, carry] using balance

private theorem price_trans (aw bw an bn n w : Nat) (hw : 0 < bw)
    (price : aw * bn ≤ an * bw) (funded : bw * n ≤ bn * w) : aw*n ≤ an*w := by
  apply Nat.le_of_mul_le_mul_right (c := bw) _ hw
  calc
      aw * n * bw = (bw * n) * aw := by ac_rfl
      _ ≤ (bn * w) * aw := Nat.mul_le_mul_right _ funded
      _ = (aw * bn) * w := by ac_rfl
      _ ≤ (an * bw) * w := Nat.mul_le_mul_right _ price
      _ = an * w * bw := by ac_rfl

private def reserveBook (b : Book) (u : Nat) (qs : List Question) : Book :=
  let a := (reservation ⟨b.cash,b.escrow,b.carry,b.weight⟩ u true true).1
  ⟨a.cash,a.fees,a.remainder,a.units,if a.units = 0 then 1 else b.targetNum,
    if a.units = 0 then 1 else b.targetDen,qs⟩

private theorem source_book (b : Book) (c : PooledRun.Checkpoint) (qs rs : List Question) :
    (PooledRun.reserve b c qs rs).1 = reserveBook b c.reservedUnits qs := rfl

private theorem reserve_price (b : Book) (u : Nat) (qs rs : List Question)
    (valid : b.WellFormed) (perm : b.questions.Perm (rs ++ qs)) (hu : u = units rs) (pos : 0 < outside b)
    (funded : b.weight * n ≤ b.net * w) :
    let a := reserveBook b u qs
    outside a = outside b ∧ a.weight * n ≤ a.net * w := by
  let a := reserveBook b u qs
  have part : units b.questions = units rs + units qs := by
    simpa [units, List.sum_append_nat] using (perm.map Question.units).sum_nat
  have ho : units b.questions < b.weight := by unfold outside at pos; omega
  have cut : u < b.weight := hu ▸ Nat.lt_of_le_of_lt (part ▸ Nat.le_add_right _ _) ho
  have hw : 0 < b.weight := Nat.lt_of_le_of_lt (Nat.zero_le _) cut
  let v := scaledValue u b.net b.weight
  obtain ⟨hweight,hnet⟩ := release_fields b u valid cut
  change a.weight = b.weight - u at hweight
  change a.net + v = b.net at hnet
  have hv : v * b.weight ≤ u * b.net := by simpa [v, scaled_eq] using Nat.div_mul_le_self (u*b.net) b.weight
  have price := price_step a.weight b.weight a.net b.net u v
    (by rw [hweight]; exact Nat.sub_add_cancel (Nat.le_of_lt cut)) hnet hv
  refine ⟨?_, ?_⟩
  · change a.weight - units qs = b.weight - units b.questions
    rw [hweight, part, hu, Nat.sub_sub]
  · exact price_trans _ _ _ _ _ _ hw price funded

theorem protected_position (h : PooledRun.Run o d p z) (positive : 0 < outside o.active) :
    outside z.active = outside o.active ∧ z.active.weight * o.active.net ≤ z.active.net * o.active.weight := by
  induction h with
  | nil _ => exact ⟨rfl, by simp [Nat.mul_comm]⟩
  | snoc run step _ ih =>
    have pos : 0 < outside _ := ih.1 ▸ positive
    cases step with
    | ordinary step =>
      exact ⟨step.keeps_unlisted_weight.trans ih.1, ordinary_price step
        (by unfold outside at pos; omega) ih.2⟩
    | freeze c rs qs id sel _ =>
      obtain ⟨eq,price⟩ := reserve_price _ c.reservedUnits qs rs run.accounting.1.1 sel.partition sel.weight pos ih.2
      change outside (PooledRun.reserve _ c qs rs).1 = _ ∧ (PooledRun.reserve _ c qs rs).1.weight * _ ≤ (PooledRun.reserve _ c qs rs).1.net * _
      rw [source_book]
      exact ⟨eq.trans ih.1,price⟩
    | burn => exact ih

private theorem active_cap (b : Book) (mature : Question → Bool) (wf : b.WellFormed) :
    (b.questions.map fun q => PublicQuote.activeCash b q (mature q)).sum * b.weight ≤
      units b.questions * b.cash := by
  suffices h : ∀ qs : List Question, (∀ q ∈ qs, q.WellFormed) →
      (qs.map fun q => PublicQuote.activeCash b q (mature q)).sum * b.weight ≤ units qs * b.cash from
    h _ wf.2.1
  intro qs
  induction qs with
  | nil => simp [units]
  | cons q qs ih =>
    intro valid
    have qv := valid q (by simp)
    have price := PublicQuote.active_cap b q qv (mature q)
    have head := Nat.le_trans (Nat.mul_le_mul_right b.weight price) (Nat.div_mul_le_self ..)
    have fit : q.claim ≤ q.units := floor_le _ _ _ qv.1
    have tail := ih (fun x hx => valid x (by simp [hx]))
    change (_ + _) * b.weight ≤ (q.units + units qs) * b.cash
    rw [Nat.add_mul, Nat.add_mul]
    exact Nat.add_le_add (Nat.le_trans head (Nat.mul_le_mul_right _ fit)) tail

/-- An immutable opening principal in raw cash. The strict comparison licenses
    the ceiling required when the endpoint's actor claims are individually floored. -/
theorem principal_bound (run : PooledRun.Run o d p z) (positive : 0 < outside o.active)
    (backed : k * scale * o.active.weight < outside o.active * o.active.net)
    (empty : ∀ t ∈ o.tranches, ∀ q ∈ t.pool.questions, q.held = 0)
    (e : PooledQuote.Endpoint z) (reads : PooledQuote.Observations e cash) :
    p + PooledQuote.observedSum z cash + (k+1) ≤ o.active.cash + d := by
  obtain ⟨same,price⟩ := protected_position run positive
  have wf := run.accounting.1
  have zw : 0 < z.active.weight := by unfold outside at same positive; omega
  have netCap : z.active.net ≤ z.active.cash * scale := Nat.sub_le ..
  have priced : k * z.active.weight < outside z.active * z.active.cash := by
    have h := calc
      (k * z.active.weight) * (scale * o.active.weight) =
          (k * scale * o.active.weight) * z.active.weight := by ac_rfl
      _ < (outside o.active * o.active.net) * z.active.weight := Nat.mul_lt_mul_of_pos_right backed zw
      _ = outside o.active * (z.active.weight * o.active.net) := by ac_rfl
      _ ≤ outside o.active * (z.active.net * o.active.weight) := Nat.mul_le_mul_left _ price
      _ ≤ outside o.active * ((z.active.cash * scale) * o.active.weight) :=
        Nat.mul_le_mul_left _ (Nat.mul_le_mul_right _ netCap)
      _ = (outside z.active * z.active.cash) * (scale * o.active.weight) := by rw [same]; ac_rfl
    exact Nat.lt_of_mul_lt_mul_right h
  let qa := (z.active.questions.map fun q => PublicQuote.activeCash z.active q (e.mature q)).sum
  have qaBound := active_cap z.active e.mature wf.1
  change qa * z.active.weight ≤ _ at qaBound
  have partition : units z.active.questions + outside z.active = z.active.weight :=
    Nat.add_sub_of_le wf.1.2.2.1
  have both := Nat.add_lt_add_of_le_of_lt qaBound priced
  rw [← Nat.add_mul, ← Nat.add_mul, partition, Nat.mul_comm z.active.weight] at both
  have gap := Nat.lt_of_mul_lt_mul_right both
  have frozen (ts : List PooledRun.Tranche) (v : ∀ t ∈ ts, t.pool.WellFormed) :
      (ts.map fun t => t.pool.quotes).sum ≤ (ts.map fun t => t.pool.budget).sum := by
    induction ts with
    | nil => exact Nat.le_refl _
    | cons t ts ih =>
      exact Nat.add_le_add (PooledFrozen.quotes_le_budget _ (v t (by simp)))
        (ih fun x hx => v _ (by simp [hx]))
  have init : o.budget = o.active.cash := by
    have zeros := List.map_congr_left (l := o.tranches) (g := fun _ => 0) (fun t ht => by
      have zero := List.map_congr_left (l := t.pool.questions) (g := fun _ => 0)
        (fun q hq => show q.claim = 0 by simp [Question.claim, empty t ht q hq])
      show t.pool.budget = 0
      simp [PooledFrozen.Pool.budget, claims, zero, List.map_const', withdraw])
    simp [PooledRun.State.budget, zeros, List.map_const']
  have total := run.accounting.2
  rw [init] at total
  unfold PooledRun.State.budget at total
  rw [PooledQuote.observed_total e wf reads]
  change p + (qa + _) + _ ≤ _
  have pools := frozen _ wf.2
  omega

theorem deposits_only (run : PooledRun.Run o d p z) (positive : 0 < outside o.active)
    (principal : (o.active.cash-1) * scale * o.active.weight < outside o.active * o.active.net)
    (empty : ∀ t ∈ o.tranches, ∀ q ∈ t.pool.questions, q.held = 0)
    (e : PooledQuote.Endpoint z) (reads : PooledQuote.Observations e cash) :
    p + PooledQuote.observedSum z cash ≤ d := by
  have := principal_bound run positive principal empty e reads
  omega

/-- All opening active weight belongs to the untouched passive questions.
    Other questions may acquire any admissible units and undergo arbitrary pooled cuts. -/
theorem all_opening_weight_passive (run : PooledRun.Run o d p z)
    (fresh : units o.active.questions = 0)
    (empty : ∀ t ∈ o.tranches, ∀ q ∈ t.pool.questions, q.held = 0)
    (e : PooledQuote.Endpoint z) (reads : PooledQuote.Observations e cash) :
    p + PooledQuote.observedSum z cash ≤ d := by
  by_cases zero : o.active.cash = 0
  · exact PooledQuote.deposits_bound run zero empty e reads
  have valid : o.Valid := by
    clear e reads
    induction run with
    | nil v => exact v
    | snoc _ _ _ ih => exact ih
  have hw : 0 < o.active.weight := Nat.pos_of_ne_zero (fun h => zero (valid.1.2.2.2.2.2.1 h))
  have eq : outside o.active = o.active.weight := by simp [outside, fresh]
  have low : (o.active.cash-1)*scale < o.active.net := by
    have split : (o.active.cash-1)*scale + scale = o.active.cash*scale := by
      rw [← Nat.succ_mul, Nat.succ_eq_add_one, Nat.sub_one_add_one zero]
    have carry := valid.1.2.2.2.1
    unfold Book.net netCash
    omega
  apply deposits_only run (eq ▸ hw) _ empty e reads
  rw [eq, Nat.mul_comm o.active.weight]
  exact Nat.mul_lt_mul_of_pos_right low hw

#print axioms protected_position
#print axioms principal_bound
#print axioms deposits_only
#print axioms all_opening_weight_passive
end Inv67.PassivePrincipal
