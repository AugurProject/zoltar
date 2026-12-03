import MixedPrincipal.Mixed
import OriginIndex.Origin

namespace Inv67.AggregatePrincipal
open Inv66 Portfolio
open Reservation (State)

def outside (b : Book) := b.weight - claims b.questions
def excluded (s : State) := s.active.escrow + Deposits.frozenCash s
private theorem scale_pos : 0 < scale := by decide

private theorem fits (b : Book) (wf : b.WellFormed) : claims b.questions ≤ b.weight := by
  apply Nat.le_trans _ wf.2.2.1
  suffices h : ∀ qs : List Question, (∀ q ∈ qs, q.WellFormed) → claims qs ≤ units qs from h _ wf.2.1
  intro qs
  induction qs with
  | nil => simp [claims,units]
  | cons q qs ih =>
    intro h
    exact Nat.add_le_add (floor_le _ _ _ (h q (by simp)).1) (ih (fun x hx => h _ (by simp [hx])))

private theorem ordinary_stock (step : Portfolio.Step b d p z) : outside b ≤ outside z := by
  have formula (b : Book) (l r : List Question) (q : Question) (a : Account)
      (sel : b.questions = l ++ q :: r) (wf : b.WellFormed)
      (localFit : q.units - q.claim ≤ a.question - a.claim) (cap : a.claim ≤ a.question)
      (weight : b.weight + a.question = a.weight + q.units) :
      outside b ≤ outside (replace b l q r a) := by
    have old := floor_le q.units q.supply q.held (wf.2.1 q (by simp [sel])).1
    change q.claim ≤ q.units at old
    have pre : claims b.questions = claims l + q.claim + claims r := by
      simp [sel,claims,List.sum_append_nat,Nat.add_assoc]
    have post : claims (replace b l q r a).questions = claims l + a.claim + claims r := by
      simp [replace,claims,Question.claim,Account.claim,List.sum_append_nat,Nat.add_assoc]
    unfold outside
    rw [pre,post]
    change _ ≤ a.weight - _
    omega
  cases step with
  | mint l r q deposit sel wf _ _ _ =>
    let a := b.account q
    let m := afterMint a d
    have valid := wf.2.1 q (by simp [sel])
    apply formula _ _ _ _ m sel wf (MixedPrincipal.mint_passive a d valid.1 valid.2)
    · apply floor_le
      change q.held + _ ≤ q.supply + _
      exact Nat.add_le_add_right valid.1 _
    · change b.weight + (q.units + _) = b.weight + _ + q.units
      omega
  | redeem l r q shares sel wf pos owned =>
    let a := b.account q
    let m := (afterBurn a shares).2
    have valid := wf.2.1 q (by simp [sel])
    apply formula _ _ _ _ m sel wf (MixedPrincipal.burn_passive a shares valid.1 owned pos)
    · apply floor_le
      exact Nat.sub_le_sub_right valid.1 _
    · have hq : q.units ≤ b.weight := by
        have h := wf.2.2.1
        simp [sel, units, List.sum_append_nat] at h
        omega
      have hb : redeemed q.units q.supply shares ≤ q.units := by
        rw [redeemed_eq _ _ _ valid.2]; exact floor_le _ _ _ (by have := valid.1; omega)
      change b.weight + (q.units - redeemed q.units q.supply shares) = b.weight - redeemed q.units q.supply shares + q.units
      omega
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


private theorem ordinary_carry (step : Portfolio.Step b d p z) (positive : 0 < z.weight) :
    b.escrow*scale + b.carry ≤ z.escrow*scale + z.carry := by
  have split (cash rem dust : Nat) :
      cash*scale + rem ≤ (cash + (carry rem dust).1)*scale + (carry rem dust).2 := by
    have eq := Nat.div_add_mod (rem+dust) scale
    rw [Nat.mul_comm scale] at eq
    simp only [carry,Nat.add_mul]
    omega
  cases step with
  | mint => exact split _ _ _
  | redeem l r q shares sel wf pos owned =>
    let burned := redeemed q.units q.supply shares
    change 0 < b.weight - burned at positive
    have ne : burned ≠ b.weight := by omega
    change b.escrow*scale+b.carry ≤
      (b.escrow+(if burned = b.weight then (0,0) else carry b.carry _).1)*scale +
      (if burned = b.weight then (0,0) else carry b.carry _).2
    rw [if_neg ne]
    exact split _ _ _

/-- Cash outside all actor positions, in both escrow and the actual frozen
    entries, together with the sub-unit carry that has not yet crossed a raw boundary. -/
def scaledExcluded (s : State) := excluded s * scale + s.active.carry

private theorem price_step (aw bw an bn u v : Nat) (newW : aw + u = bw)
    (newN : an + v = bn) (hv : v*bw ≤ u*bn) : aw*bn ≤ bw*an := by
  have sumW := congrArg (· * bn) newW
  have sumN := congrArg (· * bw) newN
  simp only [Nat.add_mul] at sumW sumN
  rw [Nat.mul_comm bw bn] at sumW
  rw [Nat.mul_comm bw an]
  omega

private theorem flows (old new rem rem' val dust moved paid : Nat)
    (raw : new = old + moved + paid)
    (join : moved*scale+rem' = rem+dust) (split : paid*scale+dust = val) :
    old*scale + rem + val ≤ new*scale+rem' := by
  rw [raw,Nat.add_mul,Nat.add_mul]
  omega

private theorem freeze_fields (s : State) (l r : List Question) (q : Question)
    (view : Maturity.State) (t : Maturity.Clock) (sel : s.active.questions = l ++ q :: r)
    (wf : s.WellFormed) (held : q.held = 0) (acc : view.account = s.active.account q)
    (positive : 0 < q.units) :
    let b := s.active
    let z := Reservation.applyCheckpoint s l r q (Maturity.reserve (Maturity.advance view t))
    let v := scaledValue q.units b.net b.weight
    outside b ≤ outside z.active + q.units ∧
      z.active.weight*b.net ≤ b.weight*z.active.net ∧
      scaledExcluded s + v ≤ scaledExcluded z ∧ z.frozen.length = s.frozen.length + 1 := by
  let b := s.active
  let z := Reservation.applyCheckpoint s l r q (Maturity.reserve (Maturity.advance view t))
  let v := scaledValue q.units b.net b.weight
  have weight : z.active.weight = b.weight-q.units := by
    simp [z,Reservation.applyCheckpoint,Maturity.reserve,Maturity.advance,acc,Book.account,b]
  have same : claims z.active.questions = claims b.questions := by
    change claims (l ++ r) = claims s.active.questions
    simp [sel,claims,Question.claim,held,List.sum_append_nat]
  have cap : q.units ≤ b.weight := by
    have h := wf.1.2.2.1
    simp [sel,units,List.sum_append_nat] at h
    change q.units ≤ s.active.weight
    omega
  have stock : outside b ≤ outside z.active + q.units := by unfold outside; rw [same,weight]; omega
  refine ⟨stock,?_,?_,rfl⟩
  · change z.active.weight*b.net ≤ b.weight*z.active.net
    by_cases full : q.units = b.weight
    · rw [weight,full,Nat.sub_self,Nat.zero_mul]; exact Nat.zero_le _
    have cut := Nat.lt_of_le_of_ne cap full
    have net := (funded_release b.cash b.escrow b.carry q.units b.weight wf.1.2.2.2.2.1 cut).2.2.2.2
    have eq : z.active.net + v = b.net := by
      simpa [z,v,b,Reservation.applyCheckpoint,Maturity.reserve,Maturity.advance,acc,Book.account,
        Account.net,Book.net,show q.units ≠ s.active.weight from full,carry] using net
    have hv : v*b.weight ≤ q.units*b.net := by simpa [v,scaled_eq] using Nat.div_mul_le_self (q.units*b.net) b.weight
    exact price_step _ _ _ _ _ _ (by rw [weight,Nat.sub_add_cancel cap]) eq hv
  · by_cases full : q.units = b.weight
    · have hw : 0 < b.weight := by omega
      have val : v = b.net := by simp [v,scaled_eq,full,Nat.mul_comm b.weight,Nat.mul_div_cancel _ hw]
      have eq : b.net+b.carry = b.cash*scale := Nat.sub_add_cancel wf.1.2.2.2.2.1
      have raw : excluded z = excluded s + b.cash := by
        simp [excluded,Deposits.frozenCash,z,Reservation.applyCheckpoint,Maturity.reserve,
          Maturity.advance,acc,Book.account,show q.units = s.active.weight from full,b]
        ac_rfl
      have rem : z.active.carry = 0 := by
        simp [z,Reservation.applyCheckpoint,Maturity.reserve,Maturity.advance,acc,Book.account,
          show q.units = s.active.weight from full]
      change excluded s*scale + b.carry + v ≤ excluded z*scale + z.active.carry
      rw [rem,Nat.add_zero,raw,Nat.add_mul,val,Nat.add_assoc,Nat.add_comm b.carry,eq]
      exact Nat.le_refl _
    · have cut := Nat.lt_of_le_of_ne cap full
      have eq := (funded_release b.cash b.escrow b.carry q.units b.weight wf.1.2.2.2.2.1 cut).2.2.1
      change (carry b.carry (v%scale)).1*scale+(carry b.carry (v%scale)).2 = b.carry+v%scale at eq
      have split := Nat.div_add_mod v scale
      rw [Nat.mul_comm scale] at split
      change scaledExcluded s + v ≤ scaledExcluded z
      have raw : excluded z = excluded s + (carry b.carry (v%scale)).1 + v/scale := by
        simp [excluded,Deposits.frozenCash,z,Reservation.applyCheckpoint,Maturity.reserve,
          Maturity.advance,acc,Book.account,show q.units ≠ s.active.weight from full,b,v,Account.net,Book.net]
        ac_rfl
      have rem : z.active.carry = (carry b.carry (v%scale)).2 := by
        simp [z,Reservation.applyCheckpoint,Maturity.reserve,Maturity.advance,acc,Book.account,
          show q.units ≠ s.active.weight from full,b,v,Account.net,Book.net]
      unfold scaledExcluded
      rw [rem]
      exact flows _ _ _ _ _ _ _ _ raw eq split

-- The sum of the opening-index division remainders uses one fixed
-- denominator, even as the book's actual index and unit count change.
def remainder (b : Book) (cuts : List Nat) := (cuts.map fun u => u*b.net % b.weight).sum

private def openingRelease (b : Book) (cuts : List Nat) := (cuts.map fun u => u*b.net / b.weight).sum

private theorem floor_partition (b : Book) (cuts : List Nat) :
    cuts.sum*b.net = openingRelease b cuts*b.weight + remainder b cuts := by
  induction cuts with
  | nil => simp [openingRelease,remainder]
  | cons u us ih =>
    have eq := Nat.div_add_mod (u*b.net) b.weight
    rw [Nat.mul_comm b.weight] at eq
    change (u+us.sum)*b.net = (u*b.net/b.weight + openingRelease b us)*b.weight +
      (u*b.net%b.weight + remainder b us)
    rw [Nat.add_mul,Nat.add_mul,ih]
    omega

private theorem pass_price (nn ww n w base den : Nat) (hw : 0 < w)
    (price : ww*n ≤ w*nn) (old : w*base ≤ n*den) : ww*base ≤ nn*den := by
  apply Nat.le_of_mul_le_mul_right (c := w) _ hw
  calc
    ww*base*w = w*base*ww := by ac_rfl
    _ ≤ n*den*ww := Nat.mul_le_mul_right _ old
    _ = ww*n*den := by ac_rfl
    _ ≤ w*nn*den := Nat.mul_le_mul_right _ price
    _ = nn*den*w := by ac_rfl

private theorem release_lower (u n w base den : Nat) (hw : 0 < w) (hd : 0 < den)
    (price : w*base ≤ n*den) : u*base/den ≤ scaledValue u n w := by
  rw [scaled_eq]
  apply (Nat.le_div_iff_mul_le hw).mpr
  apply Nat.le_of_mul_le_mul_right (c := den) _ hd
  calc
    u*base/den*w*den = u*base/den*den*w := by ac_rfl
    _ ≤ u*base*w := Nat.mul_le_mul_right _ (Nat.div_mul_le_self ..)
    _ = u*(w*base) := by ac_rfl
    _ ≤ u*(n*den) := Nat.mul_le_mul_left _ price
    _ = u*n*den := by ac_rfl

private structure Live (o z : State) (cuts : List Nat) : Prop where
  positive : 0 < z.active.weight
  stock : o.active.weight ≤ outside z.active + cuts.sum
  price : z.active.weight*o.active.net ≤ z.active.net*o.active.weight
  external : scaledExcluded o + openingRelease o.active cuts ≤ scaledExcluded z

private def Safe (o z : State) (cuts : List Nat) : Prop :=
  remainder o.active cuts < o.active.weight → Deposits.bookCash o ≤ excluded z

private theorem principal_arithmetic (W n S C carry₀ ext₀ P U V D ext carry G : Nat)
    (stock : W ≤ P+U) (partition : U*n = V*W+D)
    (opening : C*S = n+carry₀) (flow : ext₀*S+carry₀+V ≤ ext*S+carry)
    (residual : P*n ≤ G*S*W) :
    (C+ext₀)*S*W ≤ (G+ext)*S*W + carry*W + D := by
  have units := Nat.mul_le_mul_right n stock
  rw [Nat.add_mul,partition] at units
  have cash := Nat.mul_le_mul_right W flow
  simp only [Nat.add_mul] at cash
  simp only [Nat.add_mul,opening]
  rw [Nat.mul_comm n W]
  omega

private theorem tight_principal (W n S C carry₀ ext₀ P U V D ext carry G : Nat)
    (stock : W ≤ P+U) (partition : U*n = V*W+D)
    (opening : C*S = n+carry₀) (flow : ext₀*S+carry₀+V ≤ ext*S+carry)
    (residual : P*n + carry*W ≤ G*S*W) :
    (C+ext₀)*S*W ≤ (G+ext)*S*W + D := by
  have units := Nat.mul_le_mul_right n stock
  rw [Nat.add_mul,partition] at units
  have cash := Nat.mul_le_mul_right W flow
  simp only [Nat.add_mul] at cash
  simp only [Nat.add_mul,opening]
  rw [Nat.mul_comm n W]
  omega

private theorem raw_compare (a b S W risk : Nat) (bound : a*S*W ≤ b*S*W+risk)
    (small : risk < S*W) : a ≤ b := by
  apply Nat.le_of_lt_succ
  apply Nat.lt_of_mul_lt_mul_right
  apply Nat.lt_of_mul_lt_mul_right
  change _ < (b+1)*S*W
  rw [Nat.add_mul,Nat.one_mul,Nat.add_mul]
  omega

private theorem raw_loss (W S carry loss : Nat) (hc : carry < S) (hl : loss < W) :
    carry*W+loss < S*W := by
  have eq := Nat.mul_le_mul_right W (show carry+1 ≤ S by omega)
  rw [Nat.add_mul,Nat.one_mul] at eq
  omega

private theorem cleared {o z : State} {cuts : List Nat} (wf : o.WellFormed) (last : z.WellFormed)
    (stock : o.active.weight ≤ cuts.sum)
    (flow : scaledExcluded o + openingRelease o.active cuts ≤ scaledExcluded z) : Safe o z cuts := by
  intro small
  have opening : o.active.cash*scale = o.active.net+o.active.carry :=
    (Nat.sub_add_cancel wf.1.2.2.2.2.1).symm
  have scaled := principal_arithmetic _ _ _ _ _ _ 0 _ _ _ _ _ 0
    (by simpa using stock) (floor_partition o.active cuts) opening flow (by simp)
  simp only [Nat.zero_add] at scaled
  have bound := raw_compare _ _ _ _ _ (by simpa only [Nat.add_assoc] using scaled)
    (raw_loss _ _ _ _ last.1.2.2.2.1 small)
  simpa [Deposits.bookCash,excluded,Nat.add_assoc] using bound

private inductive Status (o z : State) (cuts : List Nat) : Prop where
  | active : Live o z cuts → Status o z cuts
  | exhausted : o.active.weight ≤ cuts.sum → Safe o z cuts → Status o z cuts


def weights (s : State) := s.frozen.map fun entry => entry.1.units

private theorem reserve_status (o s z : State) (u : Nat) (wf : o.WellFormed) (last : z.WellFormed)
    (hw : 0 < o.active.weight) (previous : Status o s cuts) (monotone : excluded s ≤ excluded z)
    (stock : outside s.active ≤ outside z.active+u)
    (price : z.active.weight*s.active.net ≤ s.active.weight*z.active.net)
    (flow : scaledExcluded s + scaledValue u s.active.net s.active.weight ≤ scaledExcluded z) :
    Status o z (u::cuts) := by
  cases previous with
  | exhausted used safe =>
    apply Status.exhausted (by simp only [List.sum_cons]; omega)
    intro bound
    change u*o.active.net%o.active.weight + remainder o.active cuts < _ at bound
    exact Nat.le_trans (safe (by omega)) monotone
  | active live =>
    have units : o.active.weight ≤ outside z.active + (u::cuts).sum := by
      have := live.stock
      simp only [List.sum_cons]
      omega
    have base := release_lower u _ _ _ _ live.positive hw live.price
    have collected : scaledExcluded o + openingRelease o.active (u::cuts) ≤ scaledExcluded z := by
      change scaledExcluded o + (u*o.active.net/o.active.weight + openingRelease o.active cuts) ≤ _
      have := live.external
      omega
    by_cases hz : 0 < z.active.weight
    · exact .active ⟨hz,units,pass_price _ _ _ _ _ _ live.positive price live.price,collected⟩
    · have zero : outside z.active = 0 := by unfold outside; omega
      have used : o.active.weight ≤ (u::cuts).sum := by simpa [zero] using units
      exact .exhausted used (cleared wf last used collected)

private theorem annotate (run : Reservation.Run o d p r z)
    (empty : ∀ q ∈ o.active.questions, q.held = 0) (hw : 0 < o.active.weight) :
    ∃ cuts, weights z = cuts ++ weights o ∧ Status o z cuts := by
  have initial : o.WellFormed := by
    induction run with
    | nil wf => exact wf
    | snoc _ _ _ ih => exact ih
  induction run with
  | nil wf =>
    have zero := List.map_congr_left (l := o.active.questions) (g := fun _ => 0)
      (fun q hq => show q.claim = 0 by simp [Question.claim, empty _ hq])
    refine ⟨[],rfl,.active ⟨hw,?_,by simp [Nat.mul_comm],by simp [openingRelease]⟩⟩
    simp [outside,claims,zero,List.map_const']
  | @snoc s z d p r deposit payout cost run step wf ih =>
    obtain ⟨cuts,ids,prior⟩ := ih
    have monotone : excluded s ≤ excluded z := (Deposits.step_cash step).2
    cases step with
    | ordinary z d p actor =>
      refine ⟨cuts,ids,?_⟩
      cases prior with
      | exhausted used old => exact .exhausted used (fun h => Nat.le_trans (old h) monotone)
      | active live =>
        have stock := ordinary_stock actor
        by_cases nz : 0 < z.weight
        · have flow := ordinary_carry actor nz
          apply Status.active
          refine ⟨nz,Nat.le_trans live.stock (Nat.add_le_add_right stock _),
            ordinary_price actor live.positive live.price,?_⟩
          apply Nat.le_trans live.external
          simp only [scaledExcluded,excluded,Deposits.frozenCash,Nat.add_mul]
          omega
        · have drop : outside z = 0 := by unfold outside; omega
          have all := live.stock
          rw [drop] at stock
          have safe := cleared initial run.finite_potential.1 (by omega) live.external
          exact .exhausted (by omega) (fun h => Nat.le_trans (safe h) monotone)
    | reserveZeroBurn l rr q view t sel old held acc clk free mature pos =>
      have qpos : view.account.question ≠ 0 := by simpa [acc,Book.account] using pos
      rw [Reservation.zeroBurn_reserves view t free mature qpos] at wf monotone ⊢
      have fields := freeze_fields s l rr q view t sel old held acc (Nat.pos_of_ne_zero pos)
      refine ⟨q.units::cuts,?_,reserve_status _ _ _ q.units initial wf hw prior monotone
        fields.1 fields.2.1 fields.2.2.1⟩
      change q.units :: weights s = (q.units :: cuts) ++ weights o
      rw [ids]
      rfl

private theorem quote_active (z : State) (wf : z.WellFormed) : z.quote = z.active.aggregateQuote := by
  have zero := List.map_congr_left (l := z.frozen) (g := fun _ => 0)
    (f := fun entry => Maturity.frozenQuote entry.2 entry.1.units entry.1.claim)
    (fun entry he => by simp [Question.claim,wf.2.1 entry he,Maturity.frozenQuote])
  simp [State.quote,zero,List.map_const']

private theorem partial_quote (b : Book) (shared : 0 < outside b) :
    b.aggregateQuote*scale*b.weight ≤ claims b.questions*b.net := by
  suffices h : ∀ qs : List Question, claims qs < b.weight →
      (qs.map (fun q => (b.account q).quote)).sum*scale*b.weight ≤ claims qs*b.net from
    h _ (by unfold outside at shared; omega)
  intro qs
  induction qs with
  | nil => simp [claims]
  | cons q qs ih =>
    intro fit
    change q.claim + claims qs < b.weight at fit
    have ne : q.claim ≠ b.weight := by omega
    let x := q.claim*b.net/b.weight
    have head : (b.account q).quote*scale*b.weight ≤ q.claim*b.net := by
      change (if q.claim = 0 then 0 else if q.claim = b.weight then b.cash else x/scale)*scale*b.weight ≤ _
      rw [if_neg ne]
      by_cases zero : q.claim = 0
      · simp [zero]
      rw [if_neg zero]
      exact Nat.le_trans (Nat.mul_le_mul_right _ (Nat.div_mul_le_self ..)) (Nat.div_mul_le_self ..)
    have tail := ih (by omega)
    change ((b.account q).quote + _)*scale*b.weight ≤ (q.claim+claims qs)*b.net
    rw [Nat.add_mul,Nat.add_mul,Nat.add_mul]
    exact Nat.add_le_add head tail

private theorem complementary (w n cash carry a q S : Nat)
    (book : n+carry = cash*S) (cap : a ≤ w) (qq : q*S*w ≤ a*n+carry*w) :
    (w-a)*n ≤ (cash-q)*S*w := by
  have assets := congrArg (· * w) book
  change (n+carry)*w = cash*S*w at assets
  rw [Nat.add_mul,Nat.mul_comm n w] at assets
  have partition := Nat.sub_add_cancel cap
  have outside := congrArg (· * n) partition
  change (w-a+a)*n = w*n at outside
  rw [Nat.add_mul] at outside
  rw [Nat.sub_mul (n := cash),Nat.sub_mul (n := cash*S)]
  omega

private theorem complementary_tight (w n cash carry a q S : Nat)
    (book : n+carry = cash*S) (cap : a ≤ w) (qq : q*S*w ≤ a*n) :
    (w-a)*n+carry*w ≤ (cash-q)*S*w := by
  have assets := congrArg (· * w) book
  change (n+carry)*w = cash*S*w at assets
  rw [Nat.add_mul,Nat.mul_comm n w] at assets
  have outside := congrArg (· * n) (Nat.sub_add_cancel cap)
  change (w-a+a)*n = w*n at outside
  rw [Nat.add_mul] at outside
  rw [Nat.sub_mul (n := cash),Nat.sub_mul (n := cash*S)]
  omega

private theorem gap_price (P base n den w G carry : Nat) (hw : 0 < w)
    (price : w*base ≤ n*den) (gap : P*n+carry*w ≤ G*w) :
    P*base+carry*den ≤ G*den := by
  apply Nat.le_of_mul_le_mul_right (c := w) _ hw
  calc
    (P*base+carry*den)*w = P*(w*base)+carry*w*den := by rw [Nat.add_mul]; ac_rfl
    _ ≤ P*(n*den)+carry*w*den := Nat.add_le_add_right (Nat.mul_le_mul_left _ price) _
    _ = (P*n+carry*w)*den := by rw [Nat.add_mul]; ac_rfl
    _ ≤ G*w*den := Nat.mul_le_mul_right _ gap
    _ = G*den*w := by ac_rfl

private theorem gap_zero (P base n den w G : Nat) (hw : 0 < w)
    (price : w*base ≤ n*den) (gap : P*n ≤ G*w) : P*base ≤ G*den := by
  simpa only [Nat.zero_mul,Nat.add_zero] using
    gap_price P base n den w G 0 hw price (by simpa only [Nat.zero_mul,Nat.add_zero] using gap)

private theorem final_live (o z : State) (cuts : List Nat) (live : Live o z cuts)
    (first : o.WellFormed) (last : z.WellFormed) :
    (remainder o.active cuts < o.active.weight ∨
      (0 < outside z.active ∧ remainder o.active cuts < scale*o.active.weight)) →
    Deposits.bookCash o ≤ excluded z + (z.active.cash - z.quote) := by
  let b := z.active
  let W := o.active.weight
  let rem := remainder o.active cuts
  let Q := b.aggregateQuote
  have book : b.net+b.carry = b.cash*scale := Nat.sub_add_cancel last.1.2.2.2.2.1
  have opening : o.active.cash*scale = o.active.net+o.active.carry :=
    (Nat.sub_add_cancel first.1.2.2.2.2.1).symm
  have cap := fits b last.1
  intro criterion
  have numeric : o.active.cash + excluded o ≤ (b.cash-Q) + excluded z := by
    rcases criterion with small | ⟨shared,small⟩
    · have hq := aggregate_quote_bound b last.1
      change Q*scale ≤ claims b.questions*b.net/b.weight + b.carry at hq
      have total := Nat.mul_le_mul_right b.weight hq
      rw [Nat.add_mul] at total
      have floor := Nat.div_mul_le_self (claims b.questions*b.net) b.weight
      have qbound := Nat.le_trans total (Nat.add_le_add_right floor _)
      have gap := complementary _ _ _ _ _ _ _ book cap qbound
      have passive := gap_zero (outside b) o.active.net b.net W b.weight ((b.cash-Q)*scale)
        live.positive live.price gap
      have bound := principal_arithmetic _ _ _ _ _ _ _ _ _ _ _ _ _
        live.stock (floor_partition o.active cuts) opening live.external passive
      apply raw_compare _ _ _ _ (b.carry*W+rem) (by simpa [Nat.add_assoc] using bound)
      exact raw_loss _ _ _ _ last.1.2.2.2.1 small
    · have qbound := partial_quote b shared
      have gap := complementary_tight _ _ _ _ _ _ _ book cap qbound
      have passive := gap_price (outside b) _ _ _ _ ((b.cash-Q)*scale) b.carry live.positive live.price gap
      have bound := tight_principal _ _ _ _ _ _ _ _ _ _ _ _ _
        live.stock (floor_partition o.active cuts) opening live.external passive
      exact raw_compare _ _ _ _ _ bound small
  rw [quote_active _ last]
  simpa [Deposits.bookCash,excluded,Nat.add_assoc,Nat.add_left_comm,Nat.add_comm,b,Q] using numeric

/-- The newly created dedicated frozen entries, newest first. -/
def removed (o z : State) := (weights z).take ((weights z).length - (weights o).length)

theorem deposits_of_remainder (run : Reservation.Run o d p r z)
    (empty : ∀ q ∈ o.active.questions, q.held = 0)
    (criterion : remainder o.active (removed o z) < o.active.weight ∨
      ((removed o z).sum < o.active.weight ∧
        remainder o.active (removed o z) < scale*o.active.weight)) :
    p + z.quote ≤ d := by
  by_cases zero : o.active.weight = 0
  · exact Deposits.deposits_of_zero_opening_weight run zero
  have hw := Nat.pos_of_ne_zero zero
  have first : o.WellFormed := by
    clear criterion
    induction run with
    | nil wf => exact wf
    | snoc _ _ _ ih => exact ih
  obtain ⟨cuts,ids,status⟩ := annotate run empty hw
  have actual : removed o z = cuts := by simp [removed,ids]
  rw [actual] at criterion
  have wf := run.finite_potential.1
  cases status with
  | exhausted used safe =>
    rcases criterion with small | ⟨lt,_⟩
    · exact Deposits.deposits_of_opening_cash_covered run (safe small)
    · omega
  | active live =>
    have protectedCash := final_live o z cuts live first wf (by
      rcases criterion with small | ⟨lt,small⟩
      · exact Or.inl small
      · have := live.stock
        exact Or.inr ⟨by omega,small⟩)
    have cash := (Deposits.run_cash run).1
    have cap := Deposits.run_redemption_cash (Reservation.Run.nil wf)
    change z.active.cash + z.active.escrow + Deposits.frozenCash z + p ≤ Deposits.bookCash o+d at cash
    simp [Deposits.bookCash] at cap
    unfold excluded at protectedCash
    omega

private theorem one_sum (f : Nat → Nat) (w : Nat) (cuts : List Nat) (hw : 0 < w)
    (len : cuts.length ≤ 1) (cap : ∀ u, f u < w) : (cuts.map f).sum < w := by
  cases cuts with
  | nil => exact hw
  | cons u us =>
    have zero : us.length = 0 := by change us.length + 1 ≤ 1 at len; omega
    rw [List.length_eq_zero_iff.mp zero]
    simp only [List.map_cons,List.map_nil,List.sum_cons,List.sum_nil,Nat.add_zero]
    exact cap u

theorem single_cut (run : Reservation.Run o d p r z)
    (empty : ∀ q ∈ o.active.questions, q.held = 0)
    (atMostOne : (removed o z).length ≤ 1) : p + z.quote ≤ d := by
  by_cases zero : o.active.weight = 0
  · exact Deposits.deposits_of_zero_opening_weight run zero
  exact deposits_of_remainder run empty (.inl (one_sum _ _ _ (Nat.pos_of_ne_zero zero) atMostOne
    (fun u => Nat.mod_lt (u*o.active.net) (Nat.pos_of_ne_zero zero))))

private theorem remainder_count (b : Book) (cuts : List Nat) (hw : 0 < b.weight) :
    remainder b cuts ≤ cuts.length*b.weight ∧
      (cuts ≠ [] → remainder b cuts < cuts.length*b.weight) := by
  induction cuts with
  | nil => simp [remainder]
  | cons u us ih =>
    have head := Nat.mod_lt (u*b.net) hw
    have strict := Nat.add_lt_add_of_lt_of_le head ih.1
    change u*b.net%b.weight + remainder b us ≤ (us.length+1)*b.weight ∧
      (_ → u*b.net%b.weight + remainder b us < (us.length+1)*b.weight)
    rw [Nat.add_mul,Nat.one_mul,Nat.add_comm (us.length*b.weight)]
    exact ⟨Nat.le_of_lt strict,fun _ => strict⟩

theorem surviving_opening_units (run : Reservation.Run o d p r z)
    (empty : ∀ q ∈ o.active.questions, q.held = 0)
    (remain : (removed o z).sum < o.active.weight)
    (count : (removed o z).length ≤ scale) : p + z.quote ≤ d := by
  apply deposits_of_remainder run empty ∘ Or.inr
  refine ⟨remain,?_⟩
  have hw : 0 < o.active.weight := Nat.lt_of_le_of_lt (Nat.zero_le _) remain
  by_cases noneRemoved : removed o z = []
  · rw [noneRemoved]
    exact Nat.mul_pos scale_pos hw
  exact Nat.lt_of_lt_of_le ((remainder_count _ _ hw).2 noneRemoved) (Nat.mul_le_mul_right _ count)

theorem exact_releases (run : Reservation.Run o d p r z)
    (empty : ∀ q ∈ o.active.questions, q.held = 0)
    (integral : ∀ u ∈ removed o z, u*o.active.net % o.active.weight = 0) : p + z.quote ≤ d := by
  by_cases zero : o.active.weight = 0
  · exact Deposits.deposits_of_zero_opening_weight run zero
  have clear (us : List Nat) (h : ∀ u ∈ us, u*o.active.net%o.active.weight = 0) : remainder o.active us = 0 := by
    induction us with
    | nil => rfl
    | cons u us ih =>
      change u*o.active.net%o.active.weight + remainder o.active us = 0
      rw [h u (by simp),ih (fun x hx => h _ (by simp [hx]))]
  exact deposits_of_remainder run empty (.inl ((clear _ integral).symm ▸ Nat.pos_of_ne_zero zero))

theorem integral_opening (run : Reservation.Run o d p r z)
    (empty : ∀ q ∈ o.active.questions, q.held = 0) (k : Nat)
    (integral : o.active.net = k * o.active.weight) : p + z.quote ≤ d := by
  apply exact_releases run empty
  intro u _
  rw [integral,← Nat.mul_assoc,Nat.mul_mod_left]

theorem origin_opening (run : Reservation.Run o d p r z)
    (empty : ∀ q ∈ o.active.questions, q.held = 0)
    (origin : OriginIndex.OpenHistory ⟨o.active.cash,o.active.weight,o.active.carry⟩) :
    p + z.quote ≤ d := by
  have backing := (OriginIndex.reachable_exact origin).1
  change o.active.weight + o.active.carry = o.active.cash*scale at backing
  apply integral_opening run empty 1
  change o.active.cash*scale - o.active.carry = 1*o.active.weight
  omega

#print axioms deposits_of_remainder
#print axioms single_cut
#print axioms surviving_opening_units
#print axioms exact_releases
#print axioms integral_opening
#print axioms origin_opening
end Inv67.AggregatePrincipal
