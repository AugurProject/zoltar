import Inv66

namespace Inv67

open Inv66

theorem ceilBounds (n d : Nat) (hd : 0 < d) :
    n ≤ ceilDiv n d * d ∧ ceilDiv n d * d < n + d := by
  have split := Nat.div_add_mod n d
  have bound := Nat.mod_lt n hd
  rw [Nat.mul_comm d] at split
  unfold ceilDiv
  split <;> simp [Nat.add_mul] <;> omega

theorem ceilMin (n d k : Nat) (hd : 0 < d) (hk : n ≤ k * d) :
    ceilDiv n d ≤ k := by
  have bound := (ceilBounds n d hd).2
  apply Nat.le_of_not_gt
  intro opposite
  have h := Nat.mul_le_mul_right d (show k + 1 ≤ ceilDiv n d by omega)
  rw [Nat.add_mul, Nat.one_mul] at h
  omega

theorem mulRotate (a b c : Nat) : a * b * c = a * c * b := by
  simp [Nat.mul_assoc, Nat.mul_comm b c]

theorem ceilMonoRatio (r n w n' w' : Nat)
    (hw : 0 < w) (hw' : 0 < w') (price : n * w' ≤ n' * w) :
    ceilDiv (r * n) w ≤ ceilDiv (r * n') w' := by
  apply ceilMin _ _ _ hw
  apply Nat.le_of_mul_le_mul_right (c := w') _ hw'
  rw [mulRotate (ceilDiv (r * n') w') w w', Nat.mul_assoc r]
  exact Nat.le_trans (Nat.mul_le_mul_left r price) (by
    rw [← Nat.mul_assoc]
    exact Nat.mul_le_mul_right w (ceilBounds _ _ hw').1)

theorem floorComplement (n w x : Nat) (hx : x ≤ w) (hw : 0 < w) :
    x * n / w + ceilDiv ((w - x) * n) w = n := by
  let f := x * n / w
  have hf : f * w ≤ x * n := Nat.div_mul_le_self _ _
  have hf' : x * n < (f + 1) * w := by
    exact (Nat.div_lt_iff_lt_mul hw).mp (Nat.lt_succ_self f)
  have hfn : f ≤ n := Nat.le_of_mul_le_mul_right
    (Nat.le_trans hf (by simpa [Nat.mul_comm n w] using Nat.mul_le_mul_right n hx)) hw
  have eq : (w - x) * n + x * n = n * w := by
    rw [← Nat.add_mul, Nat.sub_add_cancel hx, Nat.mul_comm]
  have hsub : (n - f) * w + f * w = n * w := by
    rw [← Nat.add_mul, Nat.sub_add_cancel hfn]
  have upper := ceilMin ((w - x) * n) w (n - f) hw (by omega)
  have lower := (ceilBounds ((w - x) * n) w hw).1
  have lower' : n - f ≤ ceilDiv ((w - x) * n) w := by
    apply Nat.le_of_not_gt
    intro opposite
    have h := Nat.mul_le_mul_right w
      (show ceilDiv ((w - x) * n) w + 1 ≤ n - f by omega)
    rw [Nat.add_mul, Nat.one_mul] at h hf'
    omega
  change f + _ = n
  omega

-- At a weakly higher price, the same outside position retains at least
-- its previous ceiling allocation. The actor can use only the residual.
theorem residual (n w x n' w' x' : Nat)
    (hx : x ≤ w) (hx' : x' ≤ w') (hw : 0 < w) (hw' : 0 < w')
    (outside : w - x ≤ w' - x') (price : n * w' ≤ n' * w) :
    x' * n' / w' + n ≤ x * n / w + n' := by
  have old := floorComplement n w x hx hw
  have new := floorComplement n' w' x' hx' hw'
  have h := ceilMonoRatio (w - x) n w n' w' hw hw' price
  have h' := ceilMin ((w - x) * n') w' (ceilDiv ((w' - x') * n') w') hw'
    (Nat.le_trans (Nat.mul_le_mul_right n' outside) (ceilBounds _ _ hw').1)
  omega

theorem floor_le (n w x : Nat) (hx : x ≤ w) : x * n / w ≤ n := by
  by_cases hw : 0 < w
  · have := floorComplement n w x hx hw
    omega
  · simp [show w = 0 by omega]

theorem scaled_eq (x n w : Nat) : scaledValue x n w = x * n / w := by
  unfold scaledValue
  split
  · rename_i h
    simp at h
    rcases h with h | h <;> simp [h]
  · rfl

theorem redeemed_eq (q t b : Nat) (empty : t = 0 → q = 0) :
    redeemed q t b = b * q / t := by
  unfold redeemed
  split
  · subst b
    by_cases h : t = 0
    · simp [h, empty h]
    · rw [Nat.mul_comm, Nat.mul_div_cancel _ (Nat.pos_of_ne_zero h)]
  · rw [Nat.mul_comm]

structure Account where
  cash : Nat
  escrow : Nat
  carry : Nat
  weight : Nat
  question : Nat
  supply : Nat
  held : Nat

def Account.net (a : Account) : Nat := netCash a.cash a.carry

def Account.claim (a : Account) : Nat := a.held * a.question / a.supply

def Account.value (a : Account) : Nat := a.claim * a.net / a.weight

def Account.WellFormed (a : Account) : Prop :=
  a.held ≤ a.supply ∧ a.question ≤ a.weight ∧
  (a.supply = 0 → a.question = 0) ∧
  a.carry < scale ∧ a.carry ≤ a.cash * scale ∧
  (a.weight = 0 → a.cash = 0)

def Account.potential (countCarry : Bool) (a : Account) : Nat :=
  a.value + if countCarry then a.carry else 0

def Account.quote (a : Account) : Nat :=
  if a.claim = 0 then 0 else
    if a.claim = a.weight then a.cash else a.value / scale

def afterMint (a : Account) (deposit : Nat) : Account :=
  let s := (mintQuote deposit a.weight a.net a.question a.supply).1
  let c := (mintQuote deposit a.weight a.net a.question a.supply).2
  let (moved, next) := Inv66.carry a.carry (mintDust deposit a.weight a.net c)
  ⟨a.cash + deposit - moved, a.escrow + moved, next, a.weight + c,
    a.question + c, a.supply + s, a.held + s⟩

def afterBurn (a : Account) (shares : Nat) : Nat × Account :=
  let b := redeemed a.question a.supply shares
  let v := scaledValue b a.net a.weight
  let last := b = a.weight
  let paid := if last then a.cash else v / scale
  let (moved, next) := if last then (0, 0) else Inv66.carry a.carry (v % scale)
  (paid, ⟨a.cash - moved - paid, a.escrow + moved, next, a.weight - b,
    a.question - b, a.supply - shares, a.held - shares⟩)

private theorem claim_le_question (a : Account) (h : a.WellFormed) :
    a.claim ≤ a.question := floor_le _ _ _ h.1

private theorem mint_claim (a : Account) (deposit : Nat) (h : a.WellFormed) :
    (afterMint a deposit).claim ≤
      a.claim + (mintQuote deposit a.weight a.net a.question a.supply).2 := by
  let s := (mintQuote deposit a.weight a.net a.question a.supply).1
  let c := (mintQuote deposit a.weight a.net a.question a.supply).2
  change (a.held + s) * (a.question + c) / (a.supply + s) ≤ a.claim + c
  by_cases ht : 0 < a.supply
  · obtain ⟨_, price, _, _⟩ :=
      existing_mint deposit a.weight a.net a.question a.supply ht
    change a.question * (a.supply + s) ≤ (a.question + c) * a.supply at price
    have hh := h.1
    have r := residual a.question a.supply a.held (a.question + c) (a.supply + s)
      (a.held + s) hh (by omega) ht (by omega) (by omega) price
    unfold Account.claim
    omega
  · exact Nat.le_trans (floor_le _ _ _ (by have := h.1; omega)) (by
      have hq := h.2.2.1 (show a.supply = 0 by omega)
      omega)

private theorem burn_claim (a : Account) (shares : Nat) (h : a.WellFormed)
    (hs : shares ≤ a.held) :
    (afterBurn a shares).2.claim + redeemed a.question a.supply shares ≤ a.claim := by
  let b := redeemed a.question a.supply shares
  change (a.held - shares) * (a.question - b) / (a.supply - shares) + b ≤ a.claim
  by_cases ht : shares < a.supply
  · obtain ⟨cap, price, _, _, _⟩ := partial_redemption a.question a.supply shares ht
    change b ≤ a.question at cap
    have r := residual a.question a.supply a.held (a.question - b) (a.supply - shares)
      (a.held - shares) h.1 (by have := h.1; omega) (by omega) (by omega)
      (by have := h.1; omega) price
    unfold Account.claim
    omega
  · have eq : shares = a.supply := by have := h.1; omega
    have held : a.held = a.supply := by have := h.1; omega
    have hb : b = a.question := by simp [b, eq, last_question_burn]
    rw [eq, Nat.sub_self, Nat.div_zero, Nat.zero_add, hb, Account.claim, held]
    by_cases zero : a.supply = 0
    · simp [zero, h.2.2.1 zero]
    · simp [Nat.mul_comm a.supply, Nat.mul_div_cancel _ (Nat.pos_of_ne_zero zero)]

private theorem book_mint_price (n w c : Nat) (hw : 0 < w) :
    n * (w + c) ≤ (n + ceilDiv (c * n) w) * w := by
  have bound := (ceilBounds (c * n) w hw).1
  rw [Nat.mul_add, Nat.add_mul, Nat.mul_comm n c]
  omega

private theorem book_burn_price (n w b : Nat) :
    n * (w - b) ≤ (n - scaledValue b n w) * w := by
  have bound := Nat.div_mul_le_self (b * n) w
  rw [scaled_eq, Nat.mul_sub, Nat.sub_mul, Nat.mul_comm n b]
  omega

private theorem mint_credit_cap (a : Account) (deposit : Nat) :
    (mintQuote deposit a.weight a.net a.question a.supply).2 ≤
      purchased deposit a.weight a.net := by
  by_cases ht : a.supply = 0
  · simp [ht, mintQuote]
  · exact (existing_mint deposit a.weight a.net a.question a.supply
      (Nat.pos_of_ne_zero ht)).1

private theorem mint_preserves (count : Bool) (a : Account) (deposit : Nat)
    (h : a.WellFormed) :
    (afterMint a deposit).potential count ≤ a.potential count + deposit * scale := by
  let c := (mintQuote deposit a.weight a.net a.question a.supply).2
  let d := mintDust deposit a.weight a.net c
  let m := afterMint a deposit
  have ca := mint_claim a deposit h
  change m.claim ≤ a.claim + c at ca
  have xa : a.claim ≤ a.weight := Nat.le_trans (claim_le_question a h) h.2.1
  have xm : m.claim ≤ m.weight := by
    change m.claim ≤ a.weight + c
    omega
  by_cases hw : 0 < a.weight
  · have hc := mint_credit_cap a deposit
    have split := mint_dust deposit a.weight a.net c hw hc
    change ceilDiv (c * a.net) a.weight + d = deposit * scale at split
    obtain ⟨_, _, carrySplit, _, net⟩ :=
      mint_backing a.cash a.escrow a.carry deposit a.weight c h.2.2.2.2.1 hw hc
    change (carry a.carry d).1 * scale + m.carry = a.carry + d at carrySplit
    change m.net = a.net + ceilDiv (c * a.net) a.weight at net
    have price : a.net * m.weight ≤ m.net * a.weight := by
      rw [net]
      exact book_mint_price _ _ _ hw
    have v := residual a.net a.weight a.claim m.net m.weight m.claim xa xm hw
      (by change 0 < a.weight + c; omega)
      (by change a.weight - a.claim ≤ a.weight + c - m.claim; omega) price
    change m.value + a.net ≤ a.value + m.net at v
    change m.potential count ≤ a.potential count + deposit * scale
    cases count <;> simp only [Account.potential, Bool.false_eq_true, ↓reduceIte,
      Nat.add_zero] <;> omega
  · have zero : a.weight = 0 := by omega
    have cash := h.2.2.2.2.2 zero
    have rem := h.2.2.2.2.1
    rw [cash, Nat.zero_mul] at rem
    have remZero : a.carry = 0 := by omega
    have dm : d = 0 := by simp [d, mintDust, zero]
    have mc : m.carry = 0 := by
      change (carry a.carry d).2 = 0
      simp [carry, dm, remZero]
    have mn : m.net = deposit * scale := by
      change netCash (a.cash + deposit - (carry a.carry d).1) m.carry = _
      simp [cash, carry, dm, remZero, mc, netCash]
    have v := floor_le m.net m.weight m.claim xm
    change m.value ≤ m.net at v
    change m.potential count ≤ a.potential count + deposit * scale
    cases count <;> simp [Account.potential, mc] <;> omega

private theorem burn_preserves (count : Bool) (a : Account) (shares : Nat)
    (h : a.WellFormed) (hs : shares ≤ a.held)
    (lastCarry : redeemed a.question a.supply shares = a.weight →
      count = true ∨ a.carry = 0) :
    (afterBurn a shares).2.potential count + (afterBurn a shares).1 * scale ≤
      a.potential count := by
  let b := redeemed a.question a.supply shares
  let v := scaledValue b a.net a.weight
  let f := afterBurn a shares
  have cb := burn_claim a shares h hs
  change f.2.claim + b ≤ a.claim at cb
  have xa : a.claim ≤ a.weight := Nat.le_trans (claim_le_question a h) h.2.1
  by_cases last : b = a.weight
  · have eq : a.claim = a.weight := by omega
    have cash : a.net + a.carry = a.cash * scale := by
      unfold Account.net netCash
      have := h.2.2.2.2.1
      omega
    have val : a.value = a.net := by
      by_cases zero : a.weight = 0
      · have hc := h.2.2.2.2.2 zero
        simp [Account.value, zero, Account.net, netCash, hc]
      · simp [Account.value, eq, Nat.mul_comm a.weight,
          Nat.mul_div_cancel _ (Nat.pos_of_ne_zero zero)]
    have cr := lastCarry last
    have paid : f.1 = a.cash := by simp [f, afterBurn, ← last, b]
    have rem : f.2.carry = 0 := by simp [f, afterBurn, ← last, b]
    have fv : f.2.value = 0 := by simp [f, afterBurn, Account.value, ← last, b]
    change f.2.potential count + f.1 * scale ≤ a.potential count
    cases count <;> simp [Account.potential, paid, rem, fv, val] at * <;> omega
  · have hb : b < a.weight := by omega
    obtain ⟨_, _, carrySplit, _, net⟩ :=
      funded_release a.cash a.escrow a.carry b a.weight h.2.2.2.2.1 hb
    have paid : f.1 = v / scale := by simp [f, afterBurn, b, v, show redeemed a.question a.supply shares ≠ a.weight from last]
    have rem : f.2.carry = (carry a.carry (v % scale)).2 := by simp [f, afterBurn, b, last, v]
    have wn : f.2.weight = a.weight - b := rfl
    change netCash (a.cash - (carry a.carry (v % scale)).1 - v / scale)
      (carry a.carry (v % scale)).2 + v = a.net at net
    have nc : f.2.net + v = a.net := by
      simpa [f, afterBurn, Account.net, b, last, v, carry] using net
    change (carry a.carry (v % scale)).1 * scale + (carry a.carry (v % scale)).2 =
      a.carry + v % scale at carrySplit
    have price : a.net * f.2.weight ≤ f.2.net * a.weight := by
      rw [wn, show f.2.net = a.net - v by omega]
      exact book_burn_price _ _ _
    have bound := residual a.net a.weight a.claim f.2.net f.2.weight f.2.claim xa
      (by omega) (by omega) (by omega) (by omega) price
    change f.2.value + a.net ≤ a.value + f.2.net at bound
    have split := Nat.div_add_mod v scale
    rw [Nat.mul_comm scale] at split
    change f.2.potential count + f.1 * scale ≤ a.potential count
    cases count <;> simp [Account.potential, paid, rem] <;> omega

-- Other holders' shares in this question and other questions' backing
-- weight are unchanged by each projected operation.
def Account.shared (a : Account) : Prop :=
  a.held < a.supply ∨ a.question < a.weight

private theorem shared_claim (a : Account) (h : a.WellFormed) (shared : a.shared)
    (hw : 0 < a.weight) : a.claim < a.weight := by
  rcases shared with hs | hq
  · rw [Account.claim, ← redeemed_eq _ _ _ h.2.2.1]
    exact partial_release_is_nonlast _ _ _ _ hs h.2.1 hw
  · exact Nat.lt_of_le_of_lt (claim_le_question a h) hq

-- The ordinary _quoteRedemption branch delegates to cashForUnits.
theorem quote_source (a : Account) (h : a.WellFormed) :
    a.quote = if a.held = 0 then 0 else
      let burned := redeemed a.question a.supply a.held
      if burned = 0 then 0 else if burned = a.weight then a.cash
      else burned * a.net / (a.weight * scale) := by
  rw [redeemed_eq _ _ _ h.2.2.1]
  change a.quote = if a.held = 0 then 0 else
    if a.claim = 0 then 0 else if a.claim = a.weight then a.cash
    else a.claim * a.net / (a.weight * scale)
  by_cases zero : a.held = 0
  · simp [Account.quote, Account.claim, zero]
  · simp [Account.quote, Account.value, zero, Nat.div_div_eq_div_mul]

private theorem quote_le (count : Bool) (a : Account) (h : a.WellFormed)
    (shared : count = false → a.shared) :
    a.quote * scale ≤ a.potential count := by
  unfold Account.quote
  split
  · simp
  · rename_i nonzero
    split
    · rename_i last
      have hw : 0 < a.weight := by omega
      have val : a.value = a.net := by
        simp [Account.value, last, Nat.mul_comm a.weight,
          Nat.mul_div_cancel _ hw]
      cases count
      · have := shared_claim a h (shared rfl) hw
        omega
      · simp only [Account.potential, ↓reduceIte, val]
        unfold Account.net netCash
        have := h.2.2.2.2.1
        omega
    · have bound := Nat.div_mul_le_self a.value scale
      cases count <;> simp [Account.potential] <;> omega

inductive Step : Account → Nat → Nat → Account → Prop where
  | mint (a : Account) (deposit : Nat) (positive : 0 < deposit)
      (shares : 0 < (mintQuote deposit a.weight a.net a.question a.supply).1)
      (valid : a.WellFormed) : Step a deposit 0 (afterMint a deposit)
  | redeem (a : Account) (shares : Nat) (positive : 0 < shares) (owned : shares ≤ a.held)
      (valid : a.WellFormed) : Step a 0 (afterBurn a shares).1 (afterBurn a shares).2

private theorem Step.keepShared {a z : Account} {d p : Nat} (step : Step a d p z)
    (shared : a.shared) : z.shared := by
  cases step with
  | mint a _ _ _ =>
    rcases shared with hs | hq
    · exact Or.inl (Nat.add_lt_add_right hs _)
    · exact Or.inr (Nat.add_lt_add_right hq _)
  | redeem shares _ owned valid =>
    rcases shared with hs | hq
    · exact Or.inl (show a.held - shares < a.supply - shares by omega)
    · have b : redeemed a.question a.supply shares ≤ a.question := by
        rw [redeemed_eq _ _ _ valid.2.2.1]
        exact floor_le _ _ _ (by have := valid.1; omega)
      exact Or.inr (show a.question - _ < a.weight - _ by omega)

private theorem Step.bound {a z : Account} {d p : Nat} (step : Step a d p z)
    (count : Bool) (shared : count = false → a.shared) :
    z.potential count + p * scale ≤ a.potential count + d * scale := by
  cases step with
  | mint a _ _ valid =>
    simpa using mint_preserves count a d valid
  | redeem shares _ owned valid =>
    simp only [Nat.zero_mul, Nat.add_zero]
    apply burn_preserves count a shares valid owned
    intro last
    cases count
    · right
      by_cases hw : 0 < a.weight
      · have lt := shared_claim a valid (shared rfl) hw
        have hb := burn_claim a shares valid owned
        omega
      · have cash := valid.2.2.2.2.2 (by omega)
        have carry := valid.2.2.2.2.1
        simp [cash] at carry
        exact carry
    · exact Or.inl rfl

-- The two indices count only the actor's successful steps. A nil tail
-- makes each finite prefix an admissible run in its own right.
inductive Run : Account → Nat → Nat → Account → Prop where
  | nil (a : Account) (valid : a.WellFormed) : Run a 0 0 a
  | cons {a b z : Account} {d p ds ps : Nat} :
      Step a d p b → Run b ds ps z → Run a (d + ds) (p + ps) z

theorem finite_potential {a z : Account} {deposited withdrawn : Nat}
    (run : Run a deposited withdrawn z) (count : Bool)
    (shared : count = false → a.shared) :
    z.WellFormed ∧ (count = false → z.shared) ∧
      z.potential count + withdrawn * scale ≤ a.potential count + deposited * scale := by
  induction run with
  | nil a valid => exact ⟨valid, shared, by simp⟩
  | cons step _ ih =>
    obtain ⟨valid, hs, total⟩ := ih (fun h => step.keepShared (shared h))
    have first := step.bound count shared
    refine ⟨valid, hs, ?_⟩
    simp only [Nat.add_mul]
    omega

-- A scaled initial allowance can cover both pre-existing holdings and
-- carry. In shared mode the allowance needs to cover held units only.
theorem finite_redemption_bound {a z : Account} {deposited withdrawn allowance : Nat}
    (run : Run a deposited withdrawn z) (count : Bool)
    (shared : count = false → a.shared)
    (initial : a.potential count ≤ allowance * scale) :
    withdrawn + z.quote ≤ deposited + allowance := by
  obtain ⟨valid, hs, total⟩ := finite_potential run count shared
  have terminal := quote_le count z valid hs
  apply Nat.le_of_mul_le_mul_right (c := scale) _ (by decide)
  simp only [Nat.add_mul]
  omega

theorem no_profit_zero_holdings {a z : Account} {deposited withdrawn : Nat}
    (run : Run a deposited withdrawn z)
    (empty : a.held = 0) (initial : a.carry = 0 ∨ a.shared) :
    withdrawn + z.quote ≤ deposited := by
  have value : a.value = 0 := by simp [Account.value, Account.claim, empty]
  suffices withdrawn + z.quote ≤ deposited + 0 by simpa using this
  rcases initial with carry | shared
  · exact finite_redemption_bound run true (by simp)
      (by simp [Account.potential, value, carry])
  · exact finite_redemption_bound run false (fun _ => shared)
      (by simp [Account.potential, value])

-- Cross multiplication is equivalent to requiredCash's nested ceilings
-- when the target denominator is positive and the carry is backed.
def Account.fundedAt (a : Account) (num den : Nat) : Prop :=
  a.weight * num ≤ a.net * den

theorem funded_iff_requiredCash (a : Account) (num den : Nat) (hd : 0 < den)
    (hr : a.carry ≤ a.cash * scale) :
    a.fundedAt num den ↔
      ceilDiv (ceilDiv (a.weight * num) den + a.carry) scale ≤ a.cash := by
  have hs : 0 < scale := by decide
  have enough (n d k : Nat) (pos : 0 < d) :
      ceilDiv n d ≤ k ↔ n ≤ k * d :=
    ⟨fun h => Nat.le_trans (ceilBounds n d pos).1 (Nat.mul_le_mul_right d h),
     ceilMin n d k pos⟩
  rw [enough _ _ _ hs, ← Nat.le_sub_iff_add_le hr, enough _ _ _ hd]
  rfl

private theorem funded_of_price (a z : Account) (num den : Nat)
    (hw : 0 < a.weight) (old : a.fundedAt num den)
    (price : a.net * z.weight ≤ z.net * a.weight) : z.fundedAt num den := by
  unfold Account.fundedAt at *
  apply Nat.le_of_mul_le_mul_right (c := a.weight) _ hw
  calc
    z.weight * num * a.weight = a.weight * num * z.weight := by ac_rfl
    _ ≤ a.net * den * z.weight := Nat.mul_le_mul_right z.weight old
    _ = a.net * z.weight * den := by ac_rfl
    _ ≤ z.net * a.weight * den := Nat.mul_le_mul_right den price
    _ = z.net * den * a.weight := by ac_rfl

theorem Step.keeps_funded {a z : Account} {d p num den : Nat}
    (step : Step a d p z) (old : a.fundedAt num den)
    (emptyTarget : a.weight = 0 → num ≤ den) : z.fundedAt num den := by
  cases step with
  | mint a _ _ valid =>
    let c := (mintQuote d a.weight a.net a.question a.supply).2
    let m := afterMint a d
    have hc := mint_credit_cap a d
    by_cases hw : 0 < a.weight
    · obtain ⟨_, _, _, _, net⟩ :=
        mint_backing a.cash a.escrow a.carry d a.weight c valid.2.2.2.2.1 hw hc
      change m.net = a.net + ceilDiv (c * a.net) a.weight at net
      apply funded_of_price a m num den hw old
      rw [net]
      exact book_mint_price _ _ _ hw
    · have zero : a.weight = 0 := by omega
      have cash := valid.2.2.2.2.2 zero
      have rem := valid.2.2.2.2.1
      have remZero : a.carry = 0 := by simpa [cash] using rem
      have net : m.net = d * scale := by
        simp [m, afterMint, zero, mintDust, carry, cash, remZero, Account.net, netCash]
      change (a.weight + c) * num ≤ m.net * den
      rw [zero, Nat.zero_add, net]
      have cap : c ≤ d * scale := by simpa [c, purchased, zero] using hc
      exact Nat.le_trans (Nat.mul_le_mul_right num cap)
        (Nat.mul_le_mul_left _ (emptyTarget zero))
  | redeem shares _ owned valid =>
    let b := redeemed a.question a.supply shares
    let f := (afterBurn a shares).2
    have bc := burn_claim a shares valid owned
    have cap := Nat.le_trans (claim_le_question a valid) valid.2.1
    by_cases last : b = a.weight
    · change (a.weight - b) * num ≤ f.net * den
      simp [last]
    · have hb : b < a.weight := by change _ + b ≤ _ at bc; omega
      let v := scaledValue b a.net a.weight
      obtain ⟨_, _, _, _, net⟩ :=
        funded_release a.cash a.escrow a.carry b a.weight valid.2.2.2.2.1 hb
      have nc : f.net + v = a.net := by
        simpa [f, afterBurn, Account.net, b, last, v, carry] using net
      apply funded_of_price a f num den (by omega) old
      change a.net * (a.weight - b) ≤ f.net * a.weight
      rw [show f.net = a.net - v by omega]
      exact book_burn_price _ _ _

#print axioms quote_source
#print axioms funded_iff_requiredCash
#print axioms Step.keeps_funded
#print axioms finite_potential
#print axioms finite_redemption_bound
#print axioms no_profit_zero_holdings

end Inv67
