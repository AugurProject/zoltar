import AggregatePrincipal.Aggregate

namespace Inv67.RealizedPrincipal
open Inv66 Portfolio
open Reservation (State)

/-- Cumulative excluded fee cash includes amounts collected out of storage by
    Services. A collection changes the location of that cash, not this total. -/
def cash (s : State) := s.active.escrow + Deposits.frozenCash s
def withCarry (s : State) := cash s * scale + s.active.carry

structure Receipt where
  units : Nat
  release : Nat
  dust : Nat
  lastCarry : Nat
  deriving Inhabited

def earned (receipt : Receipt) := receipt.release + receipt.dust

private theorem scale_pos : 0 < scale := by decide

private theorem combine (fees frozen rem dust : Nat) :
    (fees+frozen)*scale + rem + dust =
      (fees+(carry rem dust).1+frozen)*scale+(carry rem dust).2 := by
  have split := Nat.div_add_mod (rem+dust) scale
  rw [Nat.mul_comm scale] at split
  simp only [carry,Nat.add_mul]
  omega

private theorem ordinary_cash (step : Portfolio.Step b d p z) (wf : b.WellFormed) (last : z.WellFormed) :
    z.cash+z.escrow+p = b.cash+b.escrow+d := by
  have v : (⟨b,[]⟩ : Combined.State).Valid := by
    simpa [Combined.State.Valid,Combined.State.questionIds] using And.intro wf wf.1
  have h := (Combined.Step.ordinary step).accounting v last
  simpa [Combined.State.cash] using h.2.1

def mintReceipt (b : Book) (q : Question) (d : Nat) : Receipt :=
  let c := (mintQuote d b.weight b.net q.units q.supply).2
  ⟨0,0,mintDust d b.weight b.net c,0⟩

def burnReceipt (b : Book) (q : Question) (s : Nat) : Receipt :=
  let u := redeemed q.units q.supply s
  if u = b.weight then ⟨0,0,0,b.carry⟩
  else ⟨0,0,scaledValue u b.net b.weight % scale,0⟩

def cutReceipt (b : Book) (q : Question) : Receipt :=
  ⟨q.units,scaledValue q.units b.net b.weight,0,0⟩

private theorem reserve_payment (s : State) (l r : List Question) (q : Question)
    (view : Maturity.State) (t : Maturity.Clock) (sel : s.active.questions = l ++ q :: r)
    (wf : s.WellFormed) (acc : view.account = s.active.account q) (pos : 0 < q.units) :
    let z := Reservation.applyCheckpoint s l r q (Maturity.reserve (Maturity.advance view t))
    withCarry z = withCarry s + (cutReceipt s.active q).release ∧
      Deposits.bookCash z = Deposits.bookCash s := by
  let b := s.active
  let z := Reservation.applyCheckpoint s l r q (Maturity.reserve (Maturity.advance view t))
  let v := scaledValue q.units b.net b.weight
  have cap : q.units ≤ b.weight := by
    have h := wf.1.2.2.1
    simp [sel,units,List.sum_append_nat] at h
    change q.units ≤ s.active.weight
    omega
  by_cases full : q.units = b.weight
  · have hw : 0 < b.weight := by omega
    have value : v = b.net := by simp [v,scaled_eq,full,Nat.mul_comm b.weight,Nat.mul_div_cancel _ hw]
    have backing : b.net+b.carry = b.cash*scale := Nat.sub_add_cancel wf.1.2.2.2.2.1
    have raw : cash z = cash s + b.cash := by
      simp [cash,Deposits.frozenCash,z,Reservation.applyCheckpoint,Maturity.reserve,
        Maturity.advance,acc,Book.account,show q.units = s.active.weight from full,b]
      ac_rfl
    have zero : z.active.carry = 0 ∧ z.active.cash = 0 := by
      simp [z,Reservation.applyCheckpoint,Maturity.reserve,Maturity.advance,acc,Book.account,
        show q.units = s.active.weight from full]
    constructor
    · change cash z*scale + z.active.carry = cash s*scale + b.carry + v
      rw [zero.1,Nat.add_zero,raw,Nat.add_mul,value,Nat.add_assoc,Nat.add_comm b.carry,backing]
    · change z.active.cash+z.active.escrow+Deposits.frozenCash z =
        b.cash + b.escrow + Deposits.frozenCash s
      rw [Nat.add_assoc,Nat.add_assoc,zero.2,Nat.zero_add]
      exact raw.trans (Nat.add_comm ..)
  · have cut := Nat.lt_of_le_of_ne cap full
    let paid := v/scale
    let moved := (carry b.carry (v%scale)).1
    let next := (carry b.carry (v%scale)).2
    have release :=  funded_release b.cash b.escrow b.carry q.units b.weight wf.1.2.2.2.2.1 cut
    have raw : cash z = cash s + moved + paid := by
      simp [cash,Deposits.frozenCash,z,Reservation.applyCheckpoint,Maturity.reserve,
        Maturity.advance,acc,Book.account,show q.units ≠ s.active.weight from full,b,v,paid,moved,Account.net,Book.net]
      ac_rfl
    have rem : z.active.carry = next ∧ z.active.cash = b.cash-moved-paid := by
      simp [z,Reservation.applyCheckpoint,Maturity.reserve,Maturity.advance,acc,Book.account,
        show q.units ≠ s.active.weight from full,b,v,paid,moved,next,Account.net,Book.net]
    have link : moved*scale+next = b.carry + v%scale  := release.2.2.1
    have split := Nat.div_add_mod v scale
    rw [Nat.mul_comm scale] at split
    change paid*scale+v%scale = v at split
    have join (old E rem' m p val dust newC : Nat) (ex : E = old+m+p)
        (eq : m*scale+newC = rem'+dust) (sp : p*scale+dust = val) :
        E*scale+newC = old*scale+rem'+val := by rw [ex,Nat.add_mul,Nat.add_mul]; omega
    constructor
    · change cash z*scale + z.active.carry = cash s*scale+b.carry+v
      rw [rem.1]
      exact join _ _ _ _ _ _ _ _ raw link split
    · have h : moved + paid ≤ b.cash  := release.1
      change z.active.cash+z.active.escrow+Deposits.frozenCash z =
        b.cash + b.escrow + Deposits.frozenCash s
      rw [Nat.add_assoc,Nat.add_assoc,rem.2]
      change _ + cash z = b.cash + cash s
      rw [raw]
      omega

/-- Each constructor fixes the receipt from its own pre-write operands. -/
inductive Entries : State → Nat → Nat → Nat → State → Receipt → Prop where
  | mint (s : State) (l r : List Question) (q : Question) (deposit : Nat)
      (sel : s.active.questions = l ++ q :: r) (wf : s.active.WellFormed) (pos : 0 < deposit)
      (shares : 0 < (mintQuote deposit s.active.weight s.active.net q.units q.supply).1)
      (target : s.active.weight = 0 → s.active.targetNum ≤ s.active.targetDen) :
      Entries s deposit 0 0
        {s with active := replace s.active l q r (afterMint (s.active.account q) deposit)}
        (mintReceipt s.active q deposit)
  | burn (s : State) (l r : List Question) (q : Question) (shares : Nat)
      (sel : s.active.questions = l ++ q :: r) (wf : s.active.WellFormed) (pos : 0 < shares) (own : shares ≤ q.held) :
      Entries s 0 (afterBurn (s.active.account q) shares).1 0
        {s with active := replace s.active l q r (afterBurn (s.active.account q) shares).2}
        (burnReceipt s.active q shares)
  | cut (s : State) (l r : List Question) (q : Question) (view : Maturity.State) (t : Maturity.Clock)
      (sel : s.active.questions = l ++ q :: r) (wf : s.WellFormed) (empty : q.held = 0)
      (acc : view.account = s.active.account q) (clock : t.Valid view) (free : view.frozenCash = none)
      (mature : Maturity.mature view t = true) (pos : q.units ≠ 0) :
      Entries s 0 0 (Reservation.charge s.active q) (Reservation.applyCheckpoint s l r q (Reservation.zeroBurn view t))
        (cutReceipt s.active q)

theorem Entries.actual_price (e : Entries s d p r z a) :
    a.release = scaledValue a.units s.active.net s.active.weight := by
  cases e with
  | mint => simp [mintReceipt,scaledValue]
  | burn _ _ q shares =>
    by_cases last : redeemed q.units q.supply shares = s.active.weight <;>
      simp [burnReceipt,last,scaledValue]
  | cut => rfl

private theorem same_frozen (s : State) (b : Book) (d p : Nat)
    (raw : b.cash + b.escrow + p = s.active.cash+s.active.escrow+d) :
    Deposits.bookCash {s with active := b} + p = Deposits.bookCash s + d := by
  change b.cash+b.escrow+Deposits.frozenCash s+p = s.active.cash+s.active.escrow+Deposits.frozenCash s+d
  omega

private theorem Entries.balance (e : Entries s d p r z a) (post : z.WellFormed) :
    withCarry z + a.lastCarry = withCarry s + earned a ∧
    Deposits.bookCash z + p = Deposits.bookCash s + d := by
  cases e with
  | mint l rr q deposit sel wf pos shares target =>
    have step := Portfolio.Step.mint s.active l rr q d sel wf pos shares target
    have cashPaid := ordinary_cash step wf post.1
    refine ⟨?_,?_⟩
    · let dust := (mintReceipt s.active q d).dust
      change ((s.active.escrow + (carry s.active.carry dust).1 + Deposits.frozenCash s)*scale +
        (carry s.active.carry dust).2) + 0 = withCarry s + (0+dust)
      rw [Nat.add_zero,Nat.zero_add]
      exact (combine _ _ _ _).symm
    · exact same_frozen _ _ _ _ cashPaid
  | burn l rr q shares sel wf pos own =>
    have step := Portfolio.Step.redeem s.active l rr q shares sel wf pos own
    have cashPaid := ordinary_cash step wf post.1
    refine ⟨?_,?_⟩
    · let u := redeemed q.units q.supply shares
      by_cases last : u = s.active.weight
      · simp [withCarry,cash,Deposits.frozenCash,burnReceipt,earned,replace,afterBurn,Book.account,
          show redeemed q.units q.supply shares = s.active.weight from last]
      · simp only [withCarry,cash,Deposits.frozenCash,burnReceipt,earned,replace,afterBurn,Book.account,
          show redeemed q.units q.supply shares ≠ s.active.weight from last,if_false,Nat.zero_add,Nat.add_zero]
        exact (combine _ _ _ _).symm
    · exact same_frozen _ _ _ _ cashPaid
  | cut l rr q view t sel wf empty acc clk free mature pos =>
    have qpos : view.account.question ≠ 0 := by simpa [acc,Book.account] using pos
    rw [Reservation.zeroBurn_reserves view t free mature qpos]
    obtain ⟨flow,raw⟩ := reserve_payment _ l rr q view t sel wf acc (Nat.pos_of_ne_zero pos)
    change _ + 0 = _ + ((cutReceipt s.active q).release + 0) ∧ _ + 0 = _ + 0
    simp only [Nat.add_zero]
    exact ⟨flow,raw⟩

inductive History (o : State) : Nat → Nat → Nat → State → Nat → Nat → Nat → Prop where
  | start : o.WellFormed → History o 0 0 0 o 0 0 0
  | next : History o d p r s releases dust paidCarry → Entries s di po rc z a → z.WellFormed →
      History o (d+di) (p+po) (r+rc) z (releases+a.release) (dust+a.dust) (paidCarry+a.lastCarry)

theorem annotate (run : Reservation.Run o d p r z) :
    ∃ releases dust paidCarry, History o d p r z releases dust paidCarry := by
  induction run with
  | nil wf => exact ⟨0,0,0,.start wf⟩
  | snoc _ step post ih =>
    obtain ⟨_,_,_,history⟩ := ih
    cases step with
    | ordinary z d p a =>
      cases a with
      | mint l rr q deposit sel wf pos shares target =>
        exact ⟨_,_,_,history.next (.mint _ l rr q _ sel wf pos shares target) post⟩
      | redeem l rr q shares sel wf pos owned =>
        exact ⟨_,_,_,history.next (.burn _ l rr q shares sel wf pos owned) post⟩
    | reserveZeroBurn l rr q view t sel wf held acc clk free mature pos =>
      exact ⟨_,_,_,history.next (.cut _ l rr q view t sel wf held acc clk free mature pos) post⟩

theorem History.accounting (h : History o d p r z releases dust paidCarry) :
    o.WellFormed ∧ z.WellFormed ∧
      withCarry z + paidCarry = withCarry o + releases + dust ∧
      Deposits.bookCash z + p = Deposits.bookCash o + d := by
  induction h with
  | start wf => exact ⟨wf,wf,by simp,by simp⟩
  | next _ step wf ih =>
    obtain ⟨first,_,flow,raw⟩ := ih
    obtain ⟨added,changeCash⟩ := step.balance wf
    unfold earned at added
    exact ⟨first,wf,by omega,by omega⟩

private theorem floor_cash (s : State) : Deposits.bookCash s = s.active.cash+cash s := by
  simp [Deposits.bookCash,cash,Nat.add_assoc]

/-- At a whole-cash endpoint, this condition on actual reserve receipts,
    dust and carry paid by earlier last redemptions is necessary and sufficient. -/
theorem whole_cash_iff (h : History o d p r z releases dust paidCarry)
    (entire : z.quote = z.active.cash) :
    p + z.quote ≤ d ↔ o.active.net + paidCarry ≤ releases + dust := by
  obtain ⟨first,last,flow,raw⟩ := h.accounting
  rw [floor_cash,floor_cash] at raw
  unfold withCarry at flow
  have net : o.active.net+o.active.carry = o.active.cash*scale := Nat.sub_add_cancel first.1.2.2.2.2.1
  have small := last.1.2.2.2.1
  rw [entire]
  constructor
  · intro noProfit
    have rawFloor : o.active.cash+cash o ≤ cash z := by omega
    have scaled := Nat.mul_le_mul_right scale rawFloor
    rw [Nat.add_mul,← net] at scaled
    omega
  · intro floor
    suffices other : o.active.cash+cash o ≤ cash z by omega
    apply Nat.le_of_lt_succ
    apply Nat.lt_of_mul_lt_mul_right
    calc
      (o.active.cash+cash o)*scale ≤ cash z*scale + z.active.carry := by
        rw [Nat.add_mul,← net]; omega
      _ < (cash z+1)*scale := by rw [Nat.add_mul,Nat.one_mul]; omega

private theorem quote_active (z : State) (wf : z.WellFormed) : z.quote = z.active.aggregateQuote := by
  have zero := List.map_congr_left (l := z.frozen) (g := fun _ => 0)
    (f := fun entry => Maturity.frozenQuote entry.2 entry.1.units entry.1.claim)
    (fun entry he => by simp [Question.claim,wf.2.1 entry he,Maturity.frozenQuote])
  simp [State.quote,zero,List.map_const']

/-- Effective scaled passive backing, including gains at the actual current index. -/
def passiveNet (b : Book) := b.net - b.value

private theorem value_fits (b : Book) (wf : b.WellFormed) : b.value ≤ b.net := by
  apply floor_le
  apply Nat.le_trans _ wf.2.2.1
  suffices h : ∀ qs : List Question, (∀ q ∈ qs, q.WellFormed) → claims qs ≤ units qs from h _ wf.2.1
  intro qs
  induction qs with
  | nil => simp [claims,units]
  | cons q qs ih =>
    intro h
    exact Nat.add_le_add (floor_le _ _ _ (h q (by simp)).1) (ih (fun x hx => h _ (by simp [hx])))

private theorem partial_quote (b : Book) (noneLast : ∀ q ∈ b.questions, q.claim ≠ b.weight) :
    b.aggregateQuote*scale ≤ b.value := by
  by_cases zero : b.weight = 0
  · have all0 := List.map_congr_left (l := b.questions) (g := fun _ => 0)
      (fun q hq => show (b.account q).quote = 0 by
        change (if q.claim = 0 then 0 else if q.claim = b.weight then b.cash else _ ) = _
        rw [if_neg (noneLast q hq)]
        simp [Account.value,Book.account,zero])
    simp [Book.aggregateQuote,all0,List.map_const']
  apply (Nat.le_div_iff_mul_le (Nat.pos_of_ne_zero zero)).mpr
  suffices h : ∀ qs : List Question, (∀ q ∈ qs, q.claim ≠ b.weight) →
      (qs.map (fun q => (b.account q).quote)).sum*scale*b.weight ≤ claims qs*b.net from h _ noneLast
  intro qs
  induction qs with
  | nil => simp [claims]
  | cons q qs ih =>
    intro h
    have head : (b.account q).quote*scale*b.weight ≤ q.claim*b.net := by
      change (if q.claim = 0 then 0 else if q.claim = b.weight then b.cash else
        q.claim*b.net/b.weight/scale)*scale*b.weight ≤ _
      rw [if_neg (h q (by simp))]
      by_cases zero : q.claim = 0
      · simp [zero]
      rw [if_neg zero]
      exact Nat.le_trans (Nat.mul_le_mul_right _ (Nat.div_mul_le_self ..)) (Nat.div_mul_le_self ..)
    have tail := ih (fun x hx => h _ (by simp [hx]))
    change ((b.account q).quote + _)*scale*b.weight ≤ (q.claim+claims qs)*b.net
    rw [Nat.add_mul,Nat.add_mul,Nat.add_mul]
    exact Nat.add_le_add head tail

theorem realized_bound (h : History o d p r z releases dust paidCarry)
    (budget : o.active.net + paidCarry + z.active.carry <
        releases + dust + passiveNet z.active + scale ∨
      ((∀ q ∈ z.active.questions, q.claim ≠ z.active.weight) ∧
        o.active.net + paidCarry < releases + dust + passiveNet z.active + scale)) :
    p + z.quote ≤ d := by
  obtain ⟨first,last,flow,raw⟩ := h.accounting
  rw [floor_cash,floor_cash] at raw
  unfold withCarry at flow
  have oldNet : o.active.net+o.active.carry = o.active.cash*scale := Nat.sub_add_cancel first.1.2.2.2.2.1
  have newNet : z.active.net+z.active.carry = z.active.cash*scale := Nat.sub_add_cancel last.1.2.2.2.2.1
  have split : passiveNet z.active+z.active.value = z.active.net := Nat.sub_add_cancel (value_fits _ last.1)
  have scaled := congrArg (· * scale) raw
  simp only [Nat.add_mul] at scaled
  have qa := quote_active z last
  rw [qa]
  apply Nat.le_of_lt_succ
  apply Nat.lt_of_mul_lt_mul_right
  change (p+z.active.aggregateQuote)*scale < (d+1)*scale
  rw [Nat.add_mul,Nat.add_mul,Nat.one_mul]
  rcases budget with full | ⟨noneLast,shared⟩
  · have hq := aggregate_quote_bound z.active last.1
    unfold Book.potential at hq
    omega
  · have hq := partial_quote z.active noneLast
    omega

/-- The sum of the opening numerator remainders is bounded by the
    removed unit weight times the opening index's excess over an integer. -/
private theorem remainder_weight (b : Book) (cuts : List Nat) (k excess : Nat)
    (rate : b.net = k*b.weight+excess) :
    AggregatePrincipal.remainder b cuts ≤ cuts.sum*excess := by
  induction cuts with
  | nil => simp [AggregatePrincipal.remainder]
  | cons u us ih =>
    have rem : u*b.net%b.weight ≤ u*excess := by
      rw [rate,Nat.mul_add,← Nat.mul_assoc,Nat.mul_comm (u*k) b.weight,Nat.add_comm,
        Nat.add_mul_mod_self_left]
      exact Nat.mod_le ..
    change u*b.net%b.weight + AggregatePrincipal.remainder b us ≤ (u+us.sum)*excess
    rw [Nat.add_mul]
    exact Nat.add_le_add rem ih

/-- No limit on the number of cuts while a positive amount of opening
    passive weight remains and the opening excess over an integer index
    is at most one raw cash unit, measured over the entire opening book. -/
theorem surviving_near_integer (run : Reservation.Run o d p r z)
    (empty : ∀ q ∈ o.active.questions, q.held = 0)
    (remain : (AggregatePrincipal.removed o z).sum < o.active.weight)
    (k excess : Nat) (rate : o.active.net = k*o.active.weight+excess)
    (small : excess ≤ scale) : p + z.quote ≤ d := by
  apply AggregatePrincipal.deposits_of_remainder run empty ∘ Or.inr
  refine ⟨remain,?_⟩
  have bound := remainder_weight _ (AggregatePrincipal.removed o z) k excess rate
  calc
    _ ≤ _ := bound
    _ ≤ (AggregatePrincipal.removed o z).sum*scale := Nat.mul_le_mul_left _ small
    _ < o.active.weight*scale := Nat.mul_lt_mul_of_pos_right remain scale_pos
    _ = _ := Nat.mul_comm ..

private theorem opening_valid (run : Reservation.Run o d p r z) : o.WellFormed := by
  induction run with
  | nil wf => exact wf
  | snoc _ _ _ ih => exact ih

/-- A repair to an integer target k sets cash to the raw ceiling of its
    scaled requirement; hence net backing lies less than one raw unit above kW. -/
theorem integral_target_repair (run : Reservation.Run o d p r z)
    (empty : ∀ q ∈ o.active.questions, q.held = 0)
    (remain : (AggregatePrincipal.removed o z).sum < o.active.weight) (k : Nat)
    (target : o.active.targetNum = k*o.active.targetDen)
    (repaired : o.active.cash = ceilDiv
      (ceilDiv (o.active.weight*o.active.targetNum) o.active.targetDen + o.active.carry) scale) :
    p + z.quote ≤ d := by
  have den := (opening_valid run).1.2.2.2.2.2.2.1
  have required : ceilDiv (o.active.weight*o.active.targetNum) o.active.targetDen = k*o.active.weight := by
    rw [target,← Nat.mul_assoc,Nat.mul_comm o.active.weight k]
    simp [ceilDiv,Nat.mul_div_cancel _ den]
  rw [required] at repaired
  have bounds := ceilBounds (k*o.active.weight+o.active.carry) scale scale_pos
  rw [← repaired] at bounds
  let excess := o.active.net-k*o.active.weight
  have rate : o.active.net = k*o.active.weight+excess := by
    change o.active.cash*scale-o.active.carry = k*o.active.weight+
      (o.active.cash*scale-o.active.carry-k*o.active.weight)
    omega
  apply surviving_near_integer run empty remain k excess rate
  change o.active.cash*scale-o.active.carry-k*o.active.weight ≤ scale
  omega

private theorem seal_excess (C W rem u S : Nat) (partialCut : u < W)
    (parentEq : W+rem = C*S) : (C-u/S)*S = W-u+(rem+u%S) := by
  have split := Nat.div_add_mod u S
  rw [Nat.mul_comm S] at split
  rw [Nat.sub_mul]
  omega

/-- A newly funded child of an origin source after a partial bulk seal.
    The funding cap and a successful child funding read coincide at the
    source raw cash, and a fresh child remainder slot is zero. -/
theorem funded_origin_child (run : Reservation.Run o d p r z)
    (empty : ∀ q ∈ o.active.questions, q.held = 0)
    (remain : (AggregatePrincipal.removed o z).sum < o.active.weight)
    (parent : OriginIndex.Book) (origin : OriginIndex.OpenHistory parent)
    (sealedUnits : Nat) (partialCut : sealedUnits < parent.weight)
    (cap : o.active.cash ≤ parent.cash - sealedUnits/scale)
    (targetNum : o.active.targetNum = (parent.cash-sealedUnits/scale)*scale)
    (targetDen : o.active.targetDen = o.active.weight)
    (inherited : o.active.weight = parent.weight - sealedUnits) (freshCarry : o.active.carry = 0)
    (headroom : parent.remainder+sealedUnits%scale ≤ scale) :
    p + z.quote ≤ d := by
  have parentEq := (OriginIndex.reachable_exact origin).1
  change parent.weight+parent.remainder = parent.cash*scale at parentEq
  have threshold := (opening_valid run).1.2.2.2.2.2.2.2
  rw [targetNum,targetDen,Nat.mul_comm o.active.weight] at threshold
  have positive : 0 < o.active.weight := Nat.lt_of_le_of_lt (Nat.zero_le _) remain
  have funded := Nat.le_of_mul_le_mul_right threshold positive
  have freshNet : o.active.net = o.active.cash*scale := by simp [Book.net,netCash,freshCarry]
  rw [freshNet] at funded
  have cashAtThreshold := Nat.le_antisymm cap (Nat.le_of_mul_le_mul_right funded scale_pos)
  apply surviving_near_integer run empty remain 1 (parent.remainder+sealedUnits%scale) _ headroom
  simp only [Book.net,netCash,freshCarry,Nat.sub_zero,cashAtThreshold,inherited,Nat.one_mul]
  exact seal_excess _ _ _ _ _ partialCut parentEq

/-- The measured source releases and dust already cover the opening net cash
    and all carry paid on past last-unit exits. No restriction on future
    endpoint routing, the number of cuts, or integrality of either index. -/
theorem receipts_cover_opening (h : History o d p r z releases dust paidCarry)
    (covered : o.active.net+paidCarry ≤ releases+dust) : p + z.quote ≤ d := by
  apply realized_bound h ∘ Or.inl
  have carry := h.accounting.2.1.1.2.2.2.1
  omega

#print axioms Entries.actual_price
#print axioms annotate
#print axioms History.accounting
#print axioms whole_cash_iff
#print axioms realized_bound
#print axioms receipts_cover_opening
#print axioms surviving_near_integer
#print axioms integral_target_repair
#print axioms funded_origin_child
end Inv67.RealizedPrincipal
