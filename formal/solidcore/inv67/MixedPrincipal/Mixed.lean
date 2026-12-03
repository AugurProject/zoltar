import PooledQuote.Correspondence

namespace Inv67.MixedPrincipal
open Inv66 Inv07.Current Portfolio

def passive (q : Question) := q.units - q.claim

def principal (k : Nat → Nat) (qs : List Question) := (qs.map (fun q => k q.id)).sum

def Allocated (k : Nat → Nat) (b : Book) : Prop :=
  ∀ q ∈ b.questions, k q.id = 0 ∨
    0 < b.weight ∧ k q.id * scale * b.weight ≤ passive q * b.net

private theorem mint_claim (a : Account) (deposit : Nat)
    (h : a.held ≤ a.supply) (empty : a.supply = 0 → a.question = 0) :
    (afterMint a deposit).claim ≤
      a.claim + (mintQuote deposit a.weight a.net a.question a.supply).2 := by
  let s := (mintQuote deposit a.weight a.net a.question a.supply).1
  let c := (mintQuote deposit a.weight a.net a.question a.supply).2
  change (a.held + s) * (a.question + c) / (a.supply + s) ≤ a.claim + c
  by_cases ht : 0 < a.supply
  · have price := (existing_mint deposit a.weight a.net a.question a.supply ht).2.1
    change a.question * (a.supply + s) ≤ (a.question + c) * a.supply at price
    have bound := residual a.question a.supply a.held (a.question + c) (a.supply + s)
      (a.held + s) h (by omega) ht (by omega) (by omega) price
    unfold Account.claim
    omega
  · have zero := empty (by omega)
    rw [zero, Nat.zero_add]
    exact Nat.le_trans (floor_le _ _ _ (by omega)) (Nat.le_add_left _ _)

private theorem burn_claim (a : Account) (shares : Nat)
    (h : a.held ≤ a.supply) (owned : shares ≤ a.held) (positive : 0 < shares) :
    (afterBurn a shares).2.claim + redeemed a.question a.supply shares ≤ a.claim := by
  let burned := redeemed a.question a.supply shares
  change (a.held - shares) * (a.question - burned) / (a.supply - shares) + burned ≤ a.claim
  by_cases isPartial : shares < a.supply
  · obtain ⟨cap, price, _⟩ := partial_redemption a.question a.supply shares isPartial
    change burned ≤ a.question at cap
    have bound := residual a.question a.supply a.held (a.question - burned) (a.supply - shares)
      (a.held - shares) h (by omega) (by omega) (by omega) (by omega) price
    unfold Account.claim
    omega
  · have eq : shares = a.supply := by omega
    have held : a.held = a.supply := by omega
    by_cases zero : a.supply = 0
    · omega
    · simp [eq, held, burned, Account.claim, last_question_burn,
        Nat.mul_comm a.supply, Nat.mul_div_cancel _ (Nat.pos_of_ne_zero zero)]

theorem mint_passive (a : Account) (d : Nat) (wf : a.held ≤ a.supply)
    (empty : a.supply = 0 → a.question = 0) :
    a.question - a.claim ≤ (afterMint a d).question - (afterMint a d).claim := by
  have bound := mint_claim a d wf empty
  change _ ≤ (a.question + (mintQuote d a.weight a.net a.question a.supply).2) - _
  omega

theorem burn_passive (a : Account) (s : Nat) (wf : a.held ≤ a.supply) (owned : s ≤ a.held)
    (pos : 0 < s) : a.question - a.claim ≤ (afterBurn a s).2.question - (afterBurn a s).2.claim := by
  have bound := burn_claim a s wf owned pos
  change _ ≤ (a.question - redeemed a.question a.supply s) - _
  omega

private theorem scale_pos : 0 < scale := by decide

private theorem reprice (n w nn ww x xx k : Nat) (hw : 0 < w)
    (hp : w * nn ≥ ww * n) (hu : x ≤ xx) (bound : k*w ≤ x*n) : k*ww ≤ xx*nn := by
  apply Nat.le_of_mul_le_mul_right (c := w) _ hw
  calc
    k*ww*w = k*w*ww := by ac_rfl
    _ ≤ x*n*ww := Nat.mul_le_mul_right _ bound
    _ = x*(ww*n) := by ac_rfl
    _ ≤ x*(w*nn) := Nat.mul_le_mul_left _ hp
    _ = x*nn*w := by ac_rfl
    _ ≤ xx*nn*w := Nat.mul_le_mul_right _ (Nat.mul_le_mul_right _ hu)

private theorem row_move (k w n ww nn x xx : Nat) (hw : 0 < w) (price : w*nn ≥ ww*n)
    (hu : x ≤ xx) (cap : xx ≤ ww)
    (old : k = 0 ∨ 0 < w ∧ k*scale*w ≤ x*n) :
    k = 0 ∨ 0 < ww ∧ k*scale*ww ≤ xx*nn := by
  rcases old with zero | ⟨_,bound⟩
  · exact Or.inl zero
  by_cases zero : k = 0
  · exact Or.inl zero
  have pos := Nat.mul_pos (Nat.mul_pos (Nat.pos_of_ne_zero zero) scale_pos) hw
  have hx : 0 < x := by
    apply Nat.pos_of_ne_zero
    intro h
    simp [h] at bound
    omega
  exact Or.inr ⟨by omega, reprice n w nn ww x xx (k*scale) hw price hu bound⟩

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

private theorem ordinary_rows (step : Portfolio.Step b d p z) :
    (∀ y ∈ z.questions, ∃ x ∈ b.questions, y.id = x.id ∧ passive x ≤ passive y) ∧
    principal k z.questions = principal k b.questions := by
  have replace_rows (b : Book) (l r : List Question) (q : Question) (a : Account)
      (sel : b.questions = l ++ q :: r) (hu : passive q ≤ a.question - a.claim) :
      (∀ y ∈ (replace b l q r a).questions, ∃ x ∈ b.questions, y.id = x.id ∧ passive x ≤ passive y) ∧
      principal k (replace b l q r a).questions = principal k b.questions := by
    refine ⟨?_, by simp [principal, replace, sel]⟩
    intro y member
    change y ∈ l ++ _ :: r at member
    rcases List.mem_append.mp member with h | h
    · exact ⟨y, by simp [sel,h],rfl,Nat.le_refl _⟩
    rcases List.mem_cons.mp h with rfl | h
    · exact ⟨q, by simp [sel],rfl,hu⟩
    · exact ⟨y, by simp [sel,h],rfl,Nat.le_refl _⟩
  cases step with
  | mint l r q deposit sel valid _ _ _ =>
    have wf := valid.2.1 q (by simp [sel])
    exact replace_rows _ _ _ _ _ sel (mint_passive (b.account q) d wf.1 wf.2)
  | redeem l r q shares sel valid pos owned =>
    have wf := valid.2.1 q (by simp [sel])
    exact replace_rows _ _ _ _ _ sel (burn_passive (b.account q) shares wf.1 owned pos)

private theorem qcap {b : Book} (wf : b.WellFormed) (h : q ∈ b.questions) : passive q ≤ b.weight :=
  Nat.le_trans (Nat.sub_le ..) (account_valid wf h).2.1

theorem ordinary_principal (step : Portfolio.Step b d p z) (post : z.WellFormed)
    (alloc : Allocated k b) : Allocated k z ∧ principal k z.questions = principal k b.questions := by
  obtain ⟨rows,ids⟩ := ordinary_rows (k := k) step
  refine ⟨?_,ids⟩
  intro y hy
  obtain ⟨x,hx,id,unitsLe⟩ := rows y hy
  rw [id]
  by_cases hw : 0 < b.weight
  · have price := ordinary_price (n := b.net) (w := b.weight) step hw (by simp [Nat.mul_comm])
    rw [Nat.mul_comm z.net] at price
    exact row_move _ _ _ _ _ _ _ hw price unitsLe (qcap post hy) (alloc x hx)
  rcases alloc x hx with eq | ⟨h,_⟩
  · exact Or.inl eq
  · contradiction


private theorem split_units (qs : List Question) (wf : ∀ q ∈ qs, q.WellFormed) :
    (qs.map passive).sum + claims qs = units qs := by
  induction qs with
  | nil => rfl
  | cons q qs ih =>
    have head : q.claim ≤ q.units := floor_le _ _ _ (wf q (by simp)).1
    have tail := ih (fun x hx => wf _ (by simp [hx]))
    change (q.units-q.claim + (qs.map passive).sum) + (q.claim + claims qs) = q.units + units qs
    omega

private theorem pool_allocation (qs : List Question) (alloc : ∀ q ∈ qs,
    k q.id = 0 ∨ 0 < w ∧ k q.id*scale*w ≤ passive q*n) :
    principal k qs * (scale*w) ≤ (qs.map passive).sum * n := by
  induction qs with
  | nil => simp [principal]
  | cons q qs ih =>
    have single : k q.id * (scale*w) ≤ passive q*n := by
      rcases alloc q (by simp) with eq | ⟨_,h⟩
      · simp [eq]
      · simpa [Nat.mul_assoc] using h
    change (k q.id + principal k qs) * _ ≤ (passive q + _) * n
    rw [Nat.add_mul,Nat.add_mul]
    exact Nat.add_le_add single (ih (fun x hx => alloc _ (by simp [hx])))

/-- A pooled transfer floors gross cash. Its actor budget floors again.
    The excluded raw cash still covers every integer principal jointly
    backed by the passive units before transfer. -/
theorem frozen_principal (u n den pf af K C budget : Nat) (hu : 0 < u) (hd : 0 < den)
    (weights : pf + af ≤ u) (principalCap : K*den ≤ pf*n)
    (cashFloor : u*n < (C+1)*den) (actor : budget*u ≤ af*C) : budget + K ≤ C := by
  by_cases zero : pf = 0
  · have K0 : K = 0 := by
      rw [zero,Nat.zero_mul] at principalCap
      by_cases h : K = 0
      · exact h
      · have := Nat.mul_pos (Nat.pos_of_ne_zero h) hd; omega
    rw [K0,Nat.add_zero]
    apply Nat.le_of_mul_le_mul_right (c := u) _ hu
    exact Nat.le_trans actor (by rw [Nat.mul_comm C]; exact Nat.mul_le_mul_right _ (by omega))
  have mark : K*u < pf*(C+1) := by
    apply Nat.lt_of_mul_lt_mul_right
    calc
      K*u*den = K*den*u := by ac_rfl
      _ ≤ pf*n*u := Nat.mul_le_mul_right _ principalCap
      _ = pf*(u*n) := by ac_rfl
      _ < pf*((C+1)*den) := Nat.mul_lt_mul_of_pos_left cashFloor (Nat.pos_of_ne_zero zero)
      _ = pf*(C+1)*den := by ac_rfl
  have cap := Nat.mul_le_mul_right C weights
  rw [Nat.add_mul] at cap
  rw [Nat.mul_add, Nat.mul_one] at mark
  have strict : (budget+K)*u < (C+1)*u := by
    rw [Nat.add_mul,Nat.add_mul,Nat.one_mul,Nat.mul_comm C u]
    omega
  have := Nat.lt_of_mul_lt_mul_right strict
  omega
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


private def project (b : Book) (u : Nat) (qs rs : List Question) : Book × PooledFrozen.Pool :=
  let r := reservation ⟨b.cash,b.escrow,b.carry,b.weight⟩ u true true
  let a := r.1
  (⟨a.cash,a.fees,a.remainder,a.units,if a.units = 0 then 1 else b.targetNum,
    if a.units = 0 then 1 else b.targetDen,qs⟩, ⟨r.2,rs⟩)

private theorem projected (b : Book) (c : PooledRun.Checkpoint) (qs rs : List Question) :
    PooledRun.reserve b c qs rs = project b c.reservedUnits qs rs := rfl

private theorem reserve_fields (b : Book) (u : Nat) (qs rs : List Question)
    (wf : b.WellFormed) (hu : 0 < u) (fit : u ≤ b.weight) :
    let z := project b u qs rs
    z.1.weight * b.net ≤ b.weight * z.1.net ∧
    u*b.net < (z.2.tranche.cash+1)*(scale*b.weight) := by
  let z := project b u qs rs
  have hw : 0 < b.weight := by omega
  by_cases full : u = b.weight
  · have zero : z.1.weight = 0 := by simp [z,project,reservation,release,full]
    have cash : z.2.tranche.cash = b.cash := by simp [z,project,reservation,release,full]
    refine ⟨by rw [zero,Nat.zero_mul]; exact Nat.zero_le _, ?_⟩
    have cap : b.net ≤ b.cash*scale := Nat.sub_le ..
    have strict : b.net < (b.cash+1)*scale := by
      rw [Nat.add_mul,Nat.one_mul]
      have := scale_pos
      omega
    rw [cash,full,Nat.mul_comm b.weight b.net,← Nat.mul_assoc]
    exact Nat.mul_lt_mul_of_pos_right strict hw
  · have cut : u < b.weight := Nat.lt_of_le_of_ne fit full
    let v := scaledValue u b.net b.weight
    obtain ⟨weight,net⟩ := release_fields b u wf cut
    change z.1.weight = b.weight - u at weight
    change z.1.net + v = b.net at net
    have hv : v*b.weight ≤ u*b.net := by
      simpa [v, scaled_eq] using Nat.div_mul_le_self (u*b.net) b.weight
    have price := price_step z.1.weight b.weight z.1.net b.net u v
      (by rw [weight]; exact Nat.sub_add_cancel fit) net hv
    refine ⟨by simpa [Nat.mul_comm b.weight] using price, ?_⟩
    have cash : z.2.tranche.cash = (u*b.net)/(scale*b.weight) := by
      simp only [z,project,reservation,release,if_neg full,Bool.and_self,if_true]
      change scaledValue u b.net b.weight / scale = _
      rw [scaled_eq,Nat.div_div_eq_div_mul,Nat.mul_comm b.weight scale]
    rw [cash]
    exact (Nat.div_lt_iff_lt_mul (Nat.mul_pos scale_pos hw)).mp (Nat.lt_succ_self _)

private theorem reserve_rows (b : Book) (u : Nat) (rs qs : List Question)
    (perm : b.questions.Perm (rs ++ qs)) (weight : u = units rs) (pos : 0 < u) (wf : b.WellFormed)
    (validPool : (project b u qs rs).2.WellFormed)
    (post : (project b u qs rs).1.WellFormed) (alloc : Allocated k b) :
    let z := project b u qs rs
    Allocated k z.1 ∧ z.2.budget + principal k rs ≤ z.2.tranche.cash ∧
      principal k b.questions = principal k rs + principal k qs := by
  have split : units b.questions = units rs + units qs := by
    simpa [units,List.sum_append_nat] using (perm.map Question.units).sum_nat
  have fit : u ≤ b.weight := weight ▸ Nat.le_trans
    (split ▸ Nat.le_add_right _ _) wf.2.2.1
  have hw := Nat.lt_of_lt_of_le pos fit
  let z := project b u qs rs
  obtain ⟨price,cash⟩ := reserve_fields b u qs rs wf pos fit
  refine ⟨?_,?_,?_⟩
  · intro y hy
    change y ∈ qs at hy
    have old := alloc y (perm.mem_iff.mpr (List.mem_append_right _ hy))
    exact row_move _ _ _ _ _ _ _ hw price (Nat.le_refl _) (qcap post hy) old
  · have validQ (x) (hx : x ∈ rs) := wf.2.1 x (perm.mem_iff.mpr (List.mem_append_left _ hx))
    have marks := pool_allocation rs (fun x hx => alloc x (perm.mem_iff.mpr (List.mem_append_left _ hx)))
    have actor := (PooledFrozen.budget_source z.2 validPool).1
    change z.2.budget = claims rs * z.2.tranche.cash / u at actor
    have unitsFit : (rs.map passive).sum + claims rs ≤ u := by simp [split_units rs validQ,weight]
    exact frozen_principal _ _ _ _ _ _ _ _ pos (Nat.mul_pos scale_pos hw) unitsFit marks cash
      (by rw [actor]; exact Nat.div_mul_le_self ..)
  · simpa [principal,List.sum_append_nat] using (perm.map (fun q => k q.id)).sum_nat

theorem reserve_principal (b : Book) (c : PooledRun.Checkpoint) (rs qs : List Question)
    (sel : c.Selects b rs qs) (wf : b.WellFormed)
    (post : (PooledRun.reserve b c qs rs).1.WellFormed) (alloc : Allocated k b) :
    let z := PooledRun.reserve b c qs rs
    Allocated k z.1 ∧ z.2.budget + principal k rs ≤ z.2.tranche.cash ∧
      principal k b.questions = principal k rs + principal k qs := by
  have validPool := (PooledRun.reserve_accounting wf sel).1
  rw [projected] at validPool post ⊢
  exact reserve_rows _ _ _ _ sel.partition sel.weight sel.positive wf validPool post alloc

private theorem balance_step (step : PooledRun.Step s d p z) (valid : s.Valid)
    (post : z.active.WellFormed) (alloc : Allocated k s.active) :
    Allocated k z.active ∧ p + z.budget + principal k s.active.questions ≤
      s.budget + d + principal k z.active.questions := by
  have bal := (step.accounting valid post).2
  cases step with
  | ordinary step =>
    obtain ⟨next,eq⟩ := ordinary_principal step post alloc
    exact ⟨next, by simpa only [eq] using Nat.add_le_add_right bal (principal k s.active.questions)⟩
  | burn => exact ⟨alloc,Nat.add_le_add_right bal _⟩
  | freeze c rs qs id sel _ =>
    let r := PooledRun.reserve s.active c qs rs
    obtain ⟨next,kept,split⟩ := reserve_principal s.active c rs qs sel valid.1 post alloc
    obtain ⟨_,_,cash,escrow⟩ := PooledRun.reserve_accounting valid.1 sel
    change r.1.cash + r.1.escrow + r.2.tranche.cash = s.active.cash + s.active.escrow at cash
    change s.active.escrow ≤ r.1.escrow at escrow
    change r.2.budget + principal k rs ≤ r.2.tranche.cash at kept
    let pools := (s.tranches.map fun t => t.pool.budget).sum
    refine ⟨next, ?_⟩
    change 0 + (r.1.cash + (r.2.budget + pools)) + principal k s.active.questions ≤
      s.active.cash + pools + 0 + principal k qs
    omega

theorem balance_history (run : PooledRun.Run o d p z) (alloc : Allocated k o.active) :
    Allocated k z.active ∧ p + z.budget + principal k o.active.questions ≤
      o.budget + d + principal k z.active.questions := by
  induction run with
  | nil _ => exact ⟨alloc, by simp⟩
  | snoc run step post ih =>
    obtain ⟨next,bal⟩ := balance_step step run.accounting.1 post ih.1
    exact ⟨next,by have := ih.2; omega⟩

private theorem active_principal (b : Book) (mature : Question → Bool) (wf : b.WellFormed)
    (alloc : Allocated k b) :
    (b.questions.map fun q => PublicQuote.activeCash b q (mature q)).sum + principal k b.questions ≤ b.cash := by
  let qa (qs : List Question) := (qs.map fun q => PublicQuote.activeCash b q (mature q)).sum
  have cap (qs : List Question) (valid : ∀ q ∈ qs, q.WellFormed) :
      qa qs * b.weight ≤ claims qs * b.cash := by
    induction qs with
    | nil => simp [qa,claims]
    | cons q qs ih =>
      have price := PublicQuote.active_cap b q (valid q (by simp)) (mature q)
      have head := Nat.le_trans (Nat.mul_le_mul_right b.weight price) (Nat.div_mul_le_self ..)
      have tail := ih (fun x hx => valid _ (by simp [hx]))
      change (PublicQuote.activeCash b q (mature q) + qa qs)*b.weight ≤ (q.claim + claims qs)*b.cash
      rw [Nat.add_mul,Nat.add_mul]
      exact Nat.add_le_add head tail
  by_cases zero : b.weight = 0
  · have all0 : ∀ q ∈ b.questions, k q.id = 0 := by
      intro q h; rcases alloc q h with h | ⟨h,_⟩ <;> omega
    have eq := List.map_congr_left (l := b.questions) (g := fun _ => 0) all0
    have budget := PublicQuote.common_backing (⟨b,[]⟩ : Combined.State)
      (by simpa [Combined.State.Valid,Combined.State.questionIds] using And.intro wf wf.1) mature
    simpa [PublicQuote.total,Combined.State.cash,Combined.State.excluded,principal,eq,List.map_const'] using budget
  have hw := Nat.pos_of_ne_zero zero
  have unitsFit : (b.questions.map passive).sum + claims b.questions ≤ b.weight := by
    rw [split_units b.questions wf.2.1]; exact wf.2.2.1
  have price := pool_allocation b.questions alloc
  have netCap : b.net ≤ b.cash*scale := Nat.sub_le ..
  have larger : b.net < (b.cash+1)*scale := by
    rw [Nat.add_mul,Nat.one_mul]; have := scale_pos; omega
  apply frozen_principal _ b.net (scale*b.weight) _ _ _ _ _ hw (Nat.mul_pos scale_pos hw)
    unitsFit price _ (cap _ wf.2.1)
  rw [← Nat.mul_assoc,Nat.mul_comm b.weight b.net]
  exact Nat.mul_lt_mul_of_pos_right larger hw

private theorem endpoint_principal (e : PooledQuote.Endpoint s) (reads : PooledQuote.Observations e cash)
    (wf : s.Valid) (alloc : Allocated k s.active) :
    PooledQuote.observedSum s cash + principal k s.active.questions ≤ s.budget := by
  rw [PooledQuote.observed_total e wf reads]
  have active := active_principal _ e.mature wf.1 alloc
  have frozen (ts : List PooledRun.Tranche) (v : ∀ t ∈ ts, t.pool.WellFormed) :
      (ts.map fun t => t.pool.quotes).sum ≤ (ts.map fun t => t.pool.budget).sum := by
    induction ts with
    | nil => exact Nat.le_refl _
    | cons t ts ih =>
      exact Nat.add_le_add (PooledFrozen.quotes_le_budget _ (v t (by simp)))
        (ih fun x hx => v _ (by simp [hx]))
  have pools := frozen _ wf.2
  unfold PooledQuote.total PooledRun.State.budget
  omega

theorem principal_bound (run : PooledRun.Run o d p z) (alloc : Allocated k o.active)
    (empty : ∀ t ∈ o.tranches, ∀ q ∈ t.pool.questions, q.held = 0)
    (e : PooledQuote.Endpoint z) (reads : PooledQuote.Observations e cash) :
    p + PooledQuote.observedSum z cash + principal k o.active.questions ≤ o.active.cash + d := by
  obtain ⟨next,bal⟩ := balance_history run alloc
  have ending := endpoint_principal e reads run.accounting.1 next
  have initial : o.budget = o.active.cash := by
    have zeros := List.map_congr_left (l := o.tranches) (g := fun _ => 0) (fun t ht => by
      have zero := List.map_congr_left (l := t.pool.questions) (g := fun _ => 0)
        (fun q hq => show q.claim = 0 by simp [Question.claim, empty t ht q hq])
      show t.pool.budget = 0
      simp [PooledFrozen.Pool.budget, claims, zero, List.map_const', withdraw])
    simp [PooledRun.State.budget, zeros, List.map_const']
  rw [initial] at bal
  omega

theorem deposits_only (run : PooledRun.Run o d p z) (alloc : Allocated k o.active)
    (cover : o.active.cash ≤ principal k o.active.questions)
    (empty : ∀ t ∈ o.tranches, ∀ q ∈ t.pool.questions, q.held = 0)
    (e : PooledQuote.Endpoint z) (reads : PooledQuote.Observations e cash) :
    p + PooledQuote.observedSum z cash ≤ d := by
  have := principal_bound run alloc empty e reads
  omega

/-- Exact whole-raw opening allocations exhaust a fully listed, zero-carry
    opening book. The actor can subsequently share and freeze those questions. -/
theorem whole_raw_opening (k : Nat → Nat) (run : PooledRun.Run o d p z)
    (hw : 0 < o.active.weight) (listed : units o.active.questions = o.active.weight)
    (carryZero : o.active.carry = 0)
    (emptyActive : ∀ q ∈ o.active.questions, q.held = 0)
    (exactCash : ∀ q ∈ o.active.questions,
      k q.id * (scale*o.active.weight) = q.units * o.active.net)
    (emptyFrozen : ∀ t ∈ o.tranches, ∀ q ∈ t.pool.questions, q.held = 0)
    (e : PooledQuote.Endpoint z) (reads : PooledQuote.Observations e cash) :
    p + PooledQuote.observedSum z cash ≤ d := by
  have allocated : Allocated k o.active := by
    intro q h
    apply Or.inr
    refine ⟨hw,?_⟩
    simp [passive, Question.claim, emptyActive _ h,Nat.mul_assoc,exactCash _ h]
  have sum (qs : List Question) (exactRows : ∀ q ∈ qs,
      k q.id * (scale*o.active.weight) = q.units * o.active.net) :
      principal k qs * (scale*o.active.weight) = units qs * o.active.net := by
    induction qs with
    | nil => simp [principal,units]
    | cons q qs ih =>
      change (k q.id + principal k qs)*_ = (q.units + units qs)*_
      rw [Nat.add_mul,Nat.add_mul,exactRows q (by simp),ih (fun x hx => exactRows _ (by simp [hx]))]
  have total := sum _ exactCash
  rw [listed, show o.active.net = o.active.cash*scale by simp [Book.net,netCash,carryZero]] at total
  have gross : o.active.weight*(o.active.cash*scale) = o.active.cash*(scale*o.active.weight) := by ac_rfl
  rw [gross] at total
  exact deposits_only run allocated (Nat.le_of_mul_le_mul_right (Nat.le_of_eq total.symm)
    (Nat.mul_pos scale_pos hw)) emptyFrozen e reads

#print axioms mint_passive
#print axioms burn_passive
#print axioms ordinary_principal
#print axioms frozen_principal
#print axioms reserve_principal
#print axioms balance_history
#print axioms principal_bound
#print axioms deposits_only
#print axioms whole_raw_opening
end Inv67.MixedPrincipal
