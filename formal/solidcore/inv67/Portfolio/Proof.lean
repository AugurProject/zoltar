import Portfolio.Model

namespace Inv67.Portfolio

open Inv66

private theorem sum_claims_le (qs : List Question)
    (valid : ∀ q ∈ qs, q.WellFormed) : claims qs ≤ units qs := by
  induction qs with
  | nil => decide
  | cons q qs ih =>
    have head := floor_le q.units q.supply q.held (valid q (by simp)).1
    have tail := ih (fun x hx => valid x (by simp [hx]))
    change q.claim + claims qs ≤ q.units + units qs
    exact Nat.add_le_add head tail

private theorem claims_replace (b : Book) (left right : List Question) (q : Question)
    (a : Account) (selected : b.questions = left ++ q :: right) :
    claims (replace b left q right a).questions = claims left + a.claim + claims right ∧
    claims b.questions = claims left + q.claim + claims right := by
  simp [replace, selected, claims, List.sum_append_nat, Question.claim, Account.claim, Nat.add_assoc]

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

-- The actor's accounting covers the listed questions. A question outside
-- that set can contribute to book weight, and its weight is never spent.
theorem Step.keeps_unlisted_weight {b z : Book} {d p : Nat} (step : Step b d p z) :
    z.weight - units z.questions = b.weight - units b.questions := by
  cases step with
  | mint left right q deposit selected valid positive shares emptyTarget =>
    let a := b.account q
    let m := afterMint a d
    let credit := (mintQuote d a.weight a.net a.question a.supply).2
    change b.weight + credit - units (replace b left q right m).questions = _
    have newUnits : units (replace b left q right m).questions =
        units left + (q.units + credit) + units right := by
      simp [units, replace, m, afterMint, a, Book.account, credit,
        List.sum_append_nat, Nat.add_assoc]
    rw [newUnits]
    simp only [selected, units, List.map_append, List.map_cons, List.sum_append_nat,
      List.sum_cons]
    omega
  | redeem left right q shares selected valid positive owned =>
    let a := b.account q
    let result := afterBurn a shares
    let burned := redeemed q.units q.supply shares
    change b.weight - burned - units (replace b left q right result.2).questions = _
    have qvalid := valid.2.1 q (by simp [selected])
    have bookCap := valid.2.2.1
    have cap : burned ≤ q.units := by
      rw [show burned = shares * q.units / q.supply from
        redeemed_eq q.units q.supply shares qvalid.2]
      exact floor_le _ _ _ (by have := qvalid.1; omega)
    have newUnits : units (replace b left q right result.2).questions =
        units left + (q.units - burned) + units right := by
      simp [units, replace, result, afterBurn, a, Book.account, burned,
        List.sum_append_nat, Nat.add_assoc]
    rw [newUnits]
    simp only [selected, units, List.map_append, List.map_cons, List.sum_append_nat,
      List.sum_cons] at bookCap ⊢
    omega

-- Each addend of aggregateQuote is the ordinary quote for this
-- question's held shares, with the shared book denominator and cash.
theorem question_quote_source (b : Book) (q : Question) (valid : b.WellFormed)
    (member : q ∈ b.questions) :
    (b.account q).quote = if q.held = 0 then 0 else
      let burned := redeemed q.units q.supply q.held
      if burned = 0 then 0 else if burned = b.weight then b.cash
      else burned * b.net / (b.weight * scale) := by
  have qvalid := valid.2.1 q member
  have unitCap : q.units ≤ units b.questions := by
    obtain ⟨left, right, eq⟩ := List.append_of_mem member
    rw [eq]
    simp [units, List.sum_append_nat]
    omega
  exact Inv67.quote_source (b.account q)
    ⟨qvalid.1, Nat.le_trans unitCap valid.2.2.1, qvalid.2,
      valid.2.2.2.1, valid.2.2.2.2.1, valid.2.2.2.2.2.1⟩

theorem Step.potential_bound {b z : Book} {d p : Nat} (step : Step b d p z) :
    z.potential + p * scale ≤ b.potential + d * scale := by
  cases step with
  | mint left right q deposit selected valid positive shares emptyTarget =>
    let a := b.account q
    let m := afterMint a d
    let z := replace b left q right m
    let credit := (mintQuote d a.weight a.net a.question a.supply).2
    let dust := mintDust d a.weight a.net credit
    have qvalid := valid.2.1 q (by simp [selected])
    have oldCap := Nat.le_trans (sum_claims_le b.questions valid.2.1) valid.2.2.1
    obtain ⟨newClaims, oldClaims⟩ := claims_replace b left right q m selected
    have localCap := mint_claim a d qvalid.1 qvalid.2
    change m.claim ≤ q.claim + credit at localCap
    have newBound : claims z.questions ≤ claims b.questions + credit := by
      change claims z.questions = _ at newClaims
      omega
    have weight : z.weight = b.weight + credit := rfl
    have newCap : claims z.questions ≤ z.weight := by omega
    change z.potential + 0 * scale ≤ b.potential + d * scale
    by_cases hw : 0 < b.weight
    · have creditCap : credit ≤ purchased d a.weight a.net := by
        by_cases ht : a.supply = 0
        · simp [credit, mintQuote, ht]
        · exact (existing_mint d a.weight a.net a.question a.supply
            (Nat.pos_of_ne_zero ht)).1
      have split := mint_dust d a.weight a.net credit hw creditCap
      obtain ⟨_, _, carrySplit, _, net⟩ :=
        mint_backing a.cash a.escrow a.carry d a.weight credit valid.2.2.2.2.1 hw creditCap
      change z.net = b.net + ceilDiv (credit * b.net) b.weight at net
      change (carry b.carry dust).1 * scale + z.carry = b.carry + dust at carrySplit
      change ceilDiv (credit * b.net) b.weight + dust = d * scale at split
      have price : b.net * z.weight ≤ z.net * b.weight := by
        have bound := (ceilBounds (credit * b.net) b.weight hw).1
        rw [weight, net, Nat.mul_add, Nat.add_mul, Nat.mul_comm b.net credit]
        omega
      have bound := residual b.net b.weight (claims b.questions) z.net z.weight
        (claims z.questions) oldCap newCap hw (by omega) (by omega) price
      change z.value + b.net ≤ b.value + z.net at bound
      unfold Book.potential
      omega
    · have zero : b.weight = 0 := by omega
      have cash := valid.2.2.2.2.2.1 zero
      have backed := valid.2.2.2.2.1
      have remZero : b.carry = 0 := by simpa [cash] using backed
      have rem : z.carry = 0 := by
        change (carry b.carry dust).2 = 0
        simp [dust, mintDust, show a.weight = 0 from zero, remZero, carry]
      have net : z.net = d * scale := by
        change netCash (b.cash + d - (carry b.carry dust).1) z.carry = _
        simp [dust, mintDust, show a.weight = 0 from zero, remZero, cash, carry, rem, netCash]
      have bound : z.value ≤ z.net := floor_le _ _ _ newCap
      unfold Book.potential
      omega
  | redeem left right q shares selected valid positive owned =>
    let a := b.account q
    let result := afterBurn a shares
    let z := replace b left q right result.2
    let burned := redeemed q.units q.supply shares
    let released := scaledValue burned b.net b.weight
    have qvalid := valid.2.1 q (by simp [selected])
    have oldCap := Nat.le_trans (sum_claims_le b.questions valid.2.1) valid.2.2.1
    obtain ⟨newClaims, oldClaims⟩ := claims_replace b left right q result.2 selected
    have localCap := burn_claim a shares qvalid.1 owned positive
    change result.2.claim + burned ≤ q.claim at localCap
    have newBound : claims z.questions + burned ≤ claims b.questions := by
      change claims z.questions = _ at newClaims
      omega
    have weight : z.weight = b.weight - burned := rfl
    change z.potential + result.1 * scale ≤ b.potential + 0 * scale
    have backed := valid.2.2.2.2.1
    by_cases last : burned = b.weight
    · have payout : result.1 = b.cash := by
        change (if burned = b.weight then b.cash else released / scale) = _
        simp [last]
      have rem : z.carry = 0 := by
        change (if burned = b.weight then (0, 0) else carry b.carry (released % scale)).2 = 0
        simp [last]
      have owns : claims b.questions = b.weight := by omega
      have value : b.value = b.net := by
        by_cases zero : b.weight = 0
        · simp [Book.value, Book.net, netCash, zero, valid.2.2.2.2.2.1 zero]
        · simp [Book.value, owns, Nat.mul_comm b.weight,
            Nat.mul_div_cancel _ (Nat.pos_of_ne_zero zero)]
      have zeroValue : z.value = 0 := by simp [Book.value, weight, last]
      simp only [Book.potential, payout, rem, zeroValue, value, Book.net, netCash]
      omega
    · have hb : burned < b.weight := by omega
      obtain ⟨_, _, carrySplit, _, net⟩ :=
        funded_release b.cash b.escrow b.carry burned b.weight backed hb
      have payout : result.1 = released / scale := by
        change (if burned = b.weight then b.cash else released / scale) = _
        simp [last]
      have rem : z.carry = (carry b.carry (released % scale)).2 := by
        change (if burned = b.weight then (0, 0) else carry b.carry (released % scale)).2 = _
        simp [last]
      have netChange : z.net + released = b.net := by
        change netCash (b.cash - (if burned = b.weight then (0, 0)
          else carry b.carry (released % scale)).1 - result.1) z.carry + released = b.net
        rw [if_neg last, payout, rem]
        exact net
      change (carry b.carry (released % scale)).1 * scale +
        (carry b.carry (released % scale)).2 = b.carry + released % scale at carrySplit
      have price : b.net * z.weight ≤ z.net * b.weight := by
        rw [weight, show z.net = b.net - released by omega, Nat.mul_sub, Nat.sub_mul]
        have bound : released * b.weight ≤ burned * b.net := by
          simp only [released, scaled_eq]
          exact Nat.div_mul_le_self _ _
        rw [Nat.mul_comm b.net burned]
        omega
      have bound := residual b.net b.weight (claims b.questions) z.net z.weight
        (claims z.questions) oldCap (by omega) (by omega) (by omega) (by omega) price
      change z.value + b.net ≤ b.value + z.net at bound
      have split := Nat.div_add_mod released scale
      rw [Nat.mul_comm scale] at split
      simp only [Book.potential, payout, rem]
      omega

private theorem scaled_quotes (b : Book) (qs : List Question)
    (cap : claims qs ≤ b.weight) (backed : b.carry ≤ b.cash * scale) :
    (qs.map fun q => (b.account q).quote).sum * scale ≤
      claims qs * b.net / b.weight + if claims qs = b.weight then b.carry else 0 := by
  induction qs with
  | nil => simp
  | cons q qs ih =>
    let x := q.claim
    let y := claims qs
    change x + y ≤ b.weight at cap
    let tailQuote := (qs.map fun q => (b.account q).quote).sum
    change ((b.account q).quote + tailQuote) * scale ≤
      (x + y) * b.net / b.weight + if x + y = b.weight then b.carry else 0
    have head : (b.account q).quote =
        if x = 0 then 0 else if x = b.weight then b.cash else x * b.net / b.weight / scale :=
      rfl
    have tail : tailQuote * scale ≤ y * b.net / b.weight +
        (if y = b.weight then b.carry else 0) := ih (by omega)
    by_cases zero : x = 0
    · simpa [head, zero] using tail
    · by_cases last : x = b.weight
      · have tailZero : y = 0 := by omega
        have hw : 0 < b.weight := by omega
        simp only [tailZero, Nat.zero_mul, Nat.zero_div, if_neg (Nat.ne_of_lt hw),
          Nat.add_zero] at tail
        rw [head, if_neg zero, if_pos last, tailZero, Nat.add_zero, last, if_pos rfl,
          Nat.add_mul, Nat.mul_comm b.weight b.net, Nat.mul_div_cancel _ hw]
        unfold Book.net netCash
        omega
      · have hw : 0 < b.weight := by omega
        have notFull : y ≠ b.weight := by omega
        simp only [if_neg notFull, Nat.add_zero] at tail
        rw [head, if_neg zero, if_neg last, Nat.add_mul, Nat.add_mul x y, Nat.add_div hw]
        have headBound := Nat.div_mul_le_self (x * b.net / b.weight) scale
        omega

theorem aggregate_quote_bound (b : Book) (valid : b.WellFormed) :
    b.aggregateQuote * scale ≤ b.potential := by
  have cap := Nat.le_trans (sum_claims_le b.questions valid.2.1) valid.2.2.1
  have bound := scaled_quotes b b.questions cap valid.2.2.2.2.1
  unfold Book.aggregateQuote Book.potential Book.value
  split at bound <;> omega

theorem finite_potential {a z : Book} {d p : Nat} (run : Run a d p z) :
    z.WellFormed ∧ z.potential + p * scale ≤ a.potential + d * scale := by
  induction run with
  | nil valid => exact ⟨valid, by simp⟩
  | snoc _ step valid ih =>
    refine ⟨valid, ?_⟩
    have first := ih.2
    have next := step.potential_bound
    simp only [Nat.add_mul]
    omega

-- Integer accounting lets us divide the entire opening budget down.
-- The scaled bound still counts carry until a last release pays it.
theorem finite_redemption_bound {a z : Book} {d p : Nat}
    (run : Run a d p z) : p + z.aggregateQuote ≤ d + a.openingAllowance := by
  obtain ⟨valid, total⟩ := finite_potential run
  have quote := aggregate_quote_bound z valid
  have hs : 0 < scale := by decide
  have paid : p + z.aggregateQuote ≤ (a.potential + d * scale) / scale := by
    apply (Nat.le_div_iff_mul_le hs).2
    rw [Nat.add_mul]
    omega
  rw [Nat.add_mul_div_right _ _ hs] at paid
  simpa [Book.openingAllowance, Nat.add_comm] using paid

private theorem zero_claims (qs : List Question) (empty : ∀ q ∈ qs, q.held = 0) :
    claims qs = 0 := by
  induction qs with
  | nil => rfl
  | cons q qs ih =>
    have head := empty q (by simp)
    have tail := ih (fun x hx => empty x (by simp [hx]))
    change q.claim + claims qs = 0
    simp [Question.claim, head, tail]

theorem no_profit_zero_holdings {a z : Book} {d p : Nat} (run : Run a d p z)
    (empty : ∀ q ∈ a.questions, q.held = 0) : p + z.aggregateQuote ≤ d := by
  have valid : a.WellFormed := by
    induction run with
    | nil valid => exact valid
    | snoc _ _ _ ih => exact ih
  have carryLt := valid.2.2.2.1
  have allowance : a.openingAllowance = 0 := by
    simp [Book.openingAllowance, Book.potential, Book.value, zero_claims _ empty,
      Nat.div_eq_of_lt carryLt]
  simpa [allowance] using finite_redemption_bound run

#print axioms Step.keeps_unlisted_weight
#print axioms question_quote_source
#print axioms Step.potential_bound
#print axioms aggregate_quote_bound
#print axioms finite_redemption_bound
#print axioms no_profit_zero_holdings

end Inv67.Portfolio
