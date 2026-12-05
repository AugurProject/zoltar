import Inv66
import Inv04Arithmetic
import Inv04Constants

set_option maxRecDepth 8192
set_option maxHeartbeats 1000000

namespace Inv04Current

abbrev S := Inv66.scale
abbrev limit : Nat := Inv04Constants.limit
abbrev cap : Nat := (limit - 1) * S
private theorem cap_raw_lt : limit - 1 < limit := by decide

structure Book where
  cash : Nat
  units : Nat
  num : Nat
  den : Nat
  rem : Nat

def required (b : Book) : Nat :=
  Inv04Source.minimumCash b.units b.num b.den b.rem

def Funded (b : Book) : Prop := required b ≤ b.cash

def scaled (b : Book) : Nat :=
  Inv66.ceilDiv (b.units * b.num) b.den + b.rem

structure Safe (b : Book) : Prop where
  cash : b.cash < limit
  units : b.units < limit
  num : b.num < 2^256
  denWord : b.den < 2^256
  den : 0 < b.den
  rem : b.rem < S
  scaled : scaled b ≤ cap
  empty : b.units = 0 → b.rem = 0 ∧ b.num ≤ S * b.den

theorem ceil_le (x d k : Nat) (hd : 0 < d) :
    Inv66.ceilDiv x d ≤ k ↔ x ≤ k * d := by
  have split := Nat.div_add_mod x d
  have mod := Nat.mod_lt x hd
  rw [Nat.mul_comm d] at split
  simp only [Inv66.ceilDiv]
  split <;> rename_i h
  · have eq : x = (x / d) * d := by omega
    rw [Nat.add_zero]
    constructor
    · intro le
      have := Nat.mul_le_mul_right d le
      omega
    · intro le
      exact Nat.le_of_mul_le_mul_right (by omega) hd
  · constructor
    · intro le
      have := Nat.mul_le_mul_right d le
      rw [Nat.add_mul, Nat.one_mul] at this
      omega
    · intro le
      by_cases good : x / d + 1 ≤ k
      · exact good
      · have := Nat.mul_le_mul_right d (show k ≤ x / d by omega)
        omega

theorem scaled_le (b : Book) (k : Nat) (hd : 0 < b.den) :
    scaled b ≤ k ↔ b.units * b.num + b.rem * b.den ≤ k * b.den := by
  unfold scaled
  constructor
  · intro h
    have q := (ceil_le (b.units * b.num) b.den _ hd).mp (Nat.le_refl _)
    have h' := Nat.mul_le_mul_right b.den h
    rw [Nat.add_mul] at h'
    omega
  · intro h
    have r : b.rem ≤ k := Nat.le_of_mul_le_mul_right (by omega) hd
    have eq := congrArg (· * b.den) (Nat.sub_add_cancel r)
    dsimp only at eq
    rw [Nat.add_mul] at eq
    have q := (ceil_le (b.units * b.num) b.den (k - b.rem) hd).mpr (by omega)
    omega

theorem required_le (b : Book) (k : Nat) (hd : 0 < b.den) :
    required b ≤ k ↔ scaled b ≤ k * S :=
  (Inv04Source.minimumCash_le _ _ _ _ _ hd).trans
    (scaled_le b (k * S) hd).symm

def fresh : Book := ⟨0, 0, 1, 1, 0⟩

theorem fresh_safe : Safe fresh := by
  constructor <;> decide

def snapshot (b : Book) : Book :=
  { b with num := b.cash * S, den := b.units, rem := 0 }

def inherit (b : Book) : Book := { b with rem := 0 }

theorem snapshot_safe (b : Book) (h : Safe b) (hu : 0 < b.units) :
    Safe (snapshot b) := by
  have hc : b.cash * S ≤ cap := Nat.mul_le_mul_right S (Nat.le_sub_one_of_lt h.cash)
  have nw : b.cash * S < 2^256 := Nat.lt_of_le_of_lt hc (by decide)
  have dw : b.units < 2^256 := Nat.lt_trans h.units (by decide)
  refine ⟨h.cash, h.units, nw, dw, hu, (show 0 < S by decide), ?_, ?_⟩
  · apply (scaled_le (snapshot b) cap hu).mpr
    change b.units * (b.cash * S) + 0 * b.units ≤ cap * b.units
    calc
      b.units * (b.cash * S) + 0 * b.units = (b.cash * S) * b.units :=
        (congrArg (b.units * (b.cash * S) + ·) (Nat.zero_mul b.units)).trans
          ((Nat.add_zero _).trans (Nat.mul_comm ..))
      _ ≤ cap * b.units := Nat.mul_le_mul_right _ hc
  · intro hz
    exact (Nat.ne_of_gt hu hz).elim

theorem inherit_safe (b : Book) (h : Safe b) : Safe (inherit b) := by
  refine ⟨h.cash, h.units, h.num, h.denWord, h.den, (show 0 < S by decide), ?_, ?_⟩
  · calc
      scaled (inherit b) = Inv66.ceilDiv (b.units * b.num) b.den := Nat.add_zero _
      _ ≤ scaled b := Nat.le_add_right ..
      _ ≤ cap := h.scaled
  · intro hz
    exact ⟨rfl, (h.empty hz).2⟩

def forkInput (b : Book) : Book :=
  if b.units ≠ 0 ∧ required b ≤ b.cash then snapshot b else inherit b

theorem fork_input_safe (b : Book) (h : Safe b) : Safe (forkInput b) := by
  unfold forkInput
  split
  · rename_i hf
    exact snapshot_safe b h (Nat.pos_of_ne_zero hf.1)
  · exact inherit_safe b h

theorem required_cap (b : Book) (h : Safe b) : required b ≤ limit - 1 :=
  (required_le b _ h.den).mpr h.scaled

theorem child_safe (b : Book) (funding : Nat) (h : Safe b)
    (admission : funding ≤ required (forkInput b)) :
    Safe { forkInput b with cash := funding } := by
  have hf := fork_input_safe b h
  have hc := required_cap _ hf
  exact ⟨Nat.lt_of_le_of_lt (Nat.le_trans admission hc) cap_raw_lt, hf.units, hf.num, hf.denWord, hf.den, hf.rem, hf.scaled, hf.empty⟩

theorem cash_update (b : Book) (cash : Nat) (h : Safe b) (hc : cash < limit) :
    Safe { b with cash := cash } :=
  ⟨hc, h.units, h.num, h.denWord, h.den, h.rem, h.scaled, h.empty⟩

private theorem repaired_cash (cash required : Nat) (deficit : cash ≤ required)
    (bound : required ≤ limit - 1) : cash + (required - cash) < limit := by
  rw [Nat.add_sub_of_le deficit]
  exact Nat.lt_of_le_of_lt bound cap_raw_lt

theorem repair_safe (b : Book) (h : Safe b) (deficit : b.cash < required b) :
    Safe { b with cash := b.cash + (required b - b.cash) } :=
  cash_update b _ h (repaired_cash _ _ (Nat.le_of_lt deficit) (required_cap b h))

def net (b : Book) : Nat := b.cash * S - b.rem

theorem funded_net (b : Book) (h : Safe b) (funded : Funded b) :
    b.units * b.num ≤ net b * b.den ∧ net b + b.rem = b.cash * S := by
  have hs := (required_le b _ h.den).mp funded
  have hr : b.rem ≤ b.cash * S := by unfold scaled at hs; omega
  have hc := (scaled_le b _ h.den).mp hs
  have hn := Nat.sub_add_cancel hr
  have eq := congrArg (· * b.den) hn
  dsimp only at eq
  rw [Nat.add_mul] at eq
  exact ⟨by unfold net; omega, hn⟩

private theorem scale_sub {x y z : Nat} (h : y ≤ x) :
    (x - y) * z + y * z = x * z := by
  rw [← Nat.add_mul, Nat.sub_add_cancel h]

private theorem cash_scaled_le (b : Book) (h : Safe b) : b.cash * S ≤ cap :=
  Nat.mul_le_mul_right _ (Nat.le_sub_one_of_lt h.cash)

-- Successful checked subtraction in release/escrow gives the raw-cash frame.
-- The removed scaled value bounds the carry increment for every partial loss.
theorem loss_allocation (b : Book) (burn nextRem : Nat) (h : Safe b)
    (hb : burn ≤ b.units)
    (hr : nextRem ≤ b.rem + burn * net b / b.units) :
    scaled { b with units := b.units - burn, rem := nextRem } ≤ cap := by
  by_cases hu : b.units = 0
  · have := h.scaled
    simpa [scaled, hu, Inv66.ceilDiv] using (show nextRem ≤ cap by
      simp [hu] at hr
      have := (h.empty hu).1
      omega)
  · have hu' := Nat.pos_of_ne_zero hu
    have old := (scaled_le b cap h.den).mp h.scaled
    have remLe : b.rem ≤ cap := by have := h.scaled; unfold scaled at this; omega
    have capSplit := scale_sub remLe (z := b.den)
    have oldAlloc : b.units * b.num ≤ (cap - b.rem) * b.den := by omega
    have netLe : net b ≤ cap - b.rem := Nat.sub_le_sub_right (cash_scaled_le b h) _
    have valueLe := Nat.div_mul_le_self (burn * net b) b.units
    have valueCap := Nat.mul_le_mul_left burn netLe
    have remain := Nat.mul_le_mul_left (b.units - burn) oldAlloc
    have value := Nat.mul_le_mul_right b.den (show nextRem * b.units ≤
        b.rem * b.units + burn * (cap - b.rem) by
      have hh := Nat.mul_le_mul_right b.units hr
      rw [Nat.add_mul] at hh
      omega)
    apply (scaled_le { b with units := b.units - burn, rem := nextRem } cap h.den).mpr
    change (b.units - burn) * b.num + nextRem * b.den ≤ cap * b.den
    apply Nat.le_of_mul_le_mul_right _ hu'
    have hm : (b.units - burn) * (cap - b.rem) + burn * (cap - b.rem) =
        b.units * (cap - b.rem) := scale_sub hb
    rw [Nat.add_mul]
    calc
      (b.units - burn) * b.num * b.units + nextRem * b.den * b.units
          = (b.units - burn) * (b.units * b.num) + (nextRem * b.units) * b.den := by ac_rfl
      _ ≤ (b.units - burn) * ((cap - b.rem) * b.den) +
          (b.rem * b.units + burn * (cap - b.rem)) * b.den := Nat.add_le_add remain value
      _ = ((b.units - burn) * (cap - b.rem) + burn * (cap - b.rem) +
          b.rem * b.units) * b.den := by simp only [Nat.add_mul]; ac_rfl
      _ = cap * b.den * b.units := by
        rw [hm, Nat.mul_comm b.rem b.units, ← Nat.mul_add, Nat.sub_add_cancel remLe]
        ac_rfl

def mint (b : Book) (deposit credit : Nat) : Book :=
  let dust := Inv66.mintDust deposit b.units (net b) credit
  let (moved, rem) := Inv66.carry b.rem dust
  { b with cash := b.cash + deposit - moved, units := b.units + credit, rem := rem }

theorem mint_safe (b : Book) (deposit credit : Nat) (h : Safe b)
    (funded : Funded b)
    (cashBound : b.cash + deposit < limit)
    (buyBound : b.units + Inv66.purchased deposit b.units (net b) < limit)
    (creditBound : credit ≤ Inv66.purchased deposit b.units (net b)) :
    Safe (mint b deposit credit) := by
  let dust := Inv66.mintDust deposit b.units (net b) credit
  have hc : (b.cash + deposit) * S ≤ cap :=
    Nat.mul_le_mul_right _ (Nat.le_sub_one_of_lt cashBound)
  refine ⟨Nat.lt_of_le_of_lt (Nat.sub_le ..) cashBound, ?_, h.num, h.denWord, h.den,
    Nat.mod_lt _ (by decide), ?_, ?_⟩
  · exact Nat.lt_of_le_of_lt (Nat.add_le_add_left creditBound _) buyBound
  · by_cases hz : b.units = 0
    · obtain ⟨hr, target⟩ := h.empty hz
      have amount := Nat.mul_le_mul_left S (Nat.le_sub_one_of_lt
        (show credit < limit from Nat.lt_of_le_of_lt
          (Nat.le_trans (Nat.le_add_left _ _) (Nat.add_le_add_left creditBound _)) buyBound))
      have mul := Nat.mul_le_mul_left credit target
      have capMul := Nat.mul_le_mul_right b.den (show credit * S ≤ cap by
        simpa [Nat.mul_comm] using amount)
      apply (scaled_le (mint b deposit credit) cap h.den).mpr
      simp only [mint, hz, Inv66.mintDust, Inv66.carry, hr, Nat.zero_add,
        if_true, Nat.zero_mod, Nat.zero_mul, Nat.add_zero]
      rw [← Nat.mul_assoc] at mul
      exact Nat.le_trans mul capMul
    · have hu := Nat.pos_of_ne_zero hz
      let value := Inv66.ceilDiv (credit * net b) b.units
      have valueCovers : credit * net b ≤ value * b.units :=
        (ceil_le _ _ _ hu).mp (Nat.le_refl _)
      have hdust : value + dust = deposit * S := Inv66.mint_dust _ _ _ _ hu creditBound
      have old := (funded_net b h funded).1
      have creditAllocation : credit * b.num ≤ value * b.den := by
        apply Nat.le_of_mul_le_mul_right _ hu
        calc
          credit * b.num * b.units = credit * (b.units * b.num) := by ac_rfl
          _ ≤ credit * (net b * b.den) := Nat.mul_le_mul_left _ old
          _ = credit * net b * b.den := by ac_rfl
          _ ≤ value * b.units * b.den := Nat.mul_le_mul_right _ valueCovers
          _ = value * b.den * b.units := by ac_rfl
      have fundedAllocation := (scaled_le b _ h.den).mp ((required_le b _ h.den).mp funded)
      have remCap := Nat.mul_le_mul_right b.den (Nat.mod_le (b.rem + dust) S)
      have dustEq := Nat.mul_le_mul_right b.den (Nat.le_of_eq hdust)
      have grossCap := Nat.mul_le_mul_right b.den hc
      rw [Nat.add_mul, Nat.add_mul] at grossCap
      rw [Nat.add_mul] at dustEq remCap
      apply (scaled_le (mint b deposit credit) cap h.den).mpr
      change (b.units + credit) * b.num + ((b.rem + dust) % S) * b.den ≤ cap * b.den
      rw [Nat.add_mul]
      omega
  · intro empty
    change b.units + credit = 0 at empty
    have hu : b.units = 0 := by omega
    obtain ⟨hr, target⟩ := h.empty hu
    exact ⟨by simp [mint, Inv66.mintDust, Inv66.carry, hu, hr], target⟩

def charge (b : Book) (burn : Nat) : Book :=
  let earned := Inv66.scaledValue burn (net b) b.units + b.rem
  { b with cash := b.cash - earned / S, units := b.units - burn, rem := earned % S }

-- A fee charge never calls _clearEmptyBook. This is the additional condition
-- for the empty target, separated from the arithmetic of the fee debit.
def FeeExhaustionSafe (b : Book) (burn : Nat) : Prop :=
  burn = b.units → b.num ≤ S * b.den

theorem charge_safe (b : Book) (burn : Nat) (h : Safe b)
    (hb : burn ≤ b.units) (paid : b.rem ≤ b.cash * S)
    (exhaustion : FeeExhaustionSafe b burn) :
    Safe (charge b burn) := by
  refine ⟨Nat.lt_of_le_of_lt (Nat.sub_le ..) h.cash, Nat.lt_of_le_of_lt (Nat.sub_le ..) h.units,
    h.num, h.denWord, h.den, Nat.mod_lt _ (by decide), ?_, ?_⟩
  · apply loss_allocation b burn _ h hb
    refine Nat.le_trans (Nat.mod_le ..) ?_
    unfold Inv66.scaledValue
    split
    · rw [Nat.zero_add]; exact Nat.le_add_right ..
    · exact Nat.le_of_eq (Nat.add_comm ..)
  · intro hz
    change b.units - burn = 0 at hz
    have eq : burn = b.units := by omega
    refine ⟨?_, exhaustion eq⟩
    subst burn
    unfold charge Inv66.scaledValue
    split
    · rename_i zero
      have hu : b.units = 0 := by simpa using zero
      simp [(h.empty hu).1]
    · rename_i nonzero
      have hu : 0 < b.units := by
        by_cases z : b.units = 0
        · simp [z] at nonzero
        · exact Nat.pos_of_ne_zero z
      rw [Nat.mul_comm b.units, Nat.mul_div_cancel _ hu]
      change (b.cash * S - b.rem + b.rem) % S = 0
      rw [Nat.sub_add_cancel paid, Nat.mul_mod_left]

def release (b : Book) (burn : Nat) (carryDust : Bool) : Book :=
  if burn = b.units then fresh
  else
    let value := Inv66.scaledValue burn (net b) b.units
    let dust := if carryDust && decide (required b ≤ b.cash) then value % S else 0
    let (moved, rem) := Inv66.carry b.rem dust
    { b with cash := b.cash - moved - value / S, units := b.units - burn, rem := rem }

theorem release_safe (b : Book) (burn : Nat) (carryDust : Bool) (h : Safe b)
    (hb : burn ≤ b.units) : Safe (release b burn carryDust) := by
  unfold release
  split
  · exact fresh_safe
  · rename_i notAll
    let dust := if carryDust && decide (required b ≤ b.cash)
      then Inv66.scaledValue burn (net b) b.units % S else 0
    refine ⟨Nat.lt_of_le_of_lt (Nat.le_trans (Nat.sub_le ..) (Nat.sub_le ..)) h.cash,
      Nat.lt_of_le_of_lt (Nat.sub_le ..) h.units, h.num, h.denWord, h.den,
      Nat.mod_lt _ (by decide), ?_, ?_⟩
    · apply loss_allocation b burn _ h hb
      change (b.rem + dust) % S ≤ b.rem + burn * net b / b.units
      apply Nat.le_trans (Nat.mod_le ..)
      have val : Inv66.scaledValue burn (net b) b.units ≤ burn * net b / b.units := by
        unfold Inv66.scaledValue
        split
        · exact Nat.zero_le _
        · exact Nat.le_refl _
      unfold dust
      split
      · exact Nat.add_le_add_left (Nat.le_trans (Nat.mod_le ..) val) _
      · omega
    · intro empty
      change b.units - burn = 0 at empty
      omega

-- Both quote branches establish this bound on credited weight.
theorem quote_credit (deposit : Nat) (b : Book) (question supply : Nat) :
    (Inv66.mintQuote deposit b.units (net b) question supply).2 ≤
      Inv66.purchased deposit b.units (net b) := by
  by_cases hs : supply = 0
  · subst supply
    simp [Inv66.mintQuote]
  · exact (Inv66.existing_mint deposit b.units (net b) question supply
      (Nat.pos_of_ne_zero hs)).1

-- A positive minimum-backed slice makes the resolution budget strict.
def feeBudget (q reserve available total : Nat) : Nat :=
  if available = 0 ∨ total = 0 ∨ q * available / (total * S) < reserve then 0
  else q - Inv66.ceilDiv (reserve * (total * S)) available

theorem feeBudget_lt (q reserve available total : Nat)
    (hq : 0 < q) (positive : 0 < reserve) :
    feeBudget q reserve available total < q := by
  unfold feeBudget
  split
  · omega
  · rename_i h
    have ht : 0 < total := by
      by_cases hz : total = 0
      · exact (h (Or.inr (Or.inl hz))).elim
      · exact Nat.pos_of_ne_zero hz
    have haveNet : 0 < available := by
      by_cases hz : available = 0
      · exact (h (Or.inl hz)).elim
      · exact Nat.pos_of_ne_zero hz
    have nonzero : 0 < Inv66.ceilDiv (reserve * (total * S)) available := by
      have prod := Nat.mul_pos positive (Nat.mul_pos ht (show 0 < S by decide))
      by_cases zero : Inv66.ceilDiv (reserve * (total * S)) available = 0
      · have falseBound := (ceil_le _ _ 0 haveNet).mp (Nat.le_of_eq zero)
        simp at falseBound
        omega
      · exact Nat.pos_of_ne_zero zero
    omega

theorem resolution_fee_strict (q reserve available total burn : Nat)
    (ht : 0 < total) (qLe : q ≤ total) (positive : 0 < reserve)
    (budget : burn ≤ feeBudget q reserve available total) : burn < total := by
  by_cases zero : q = 0
  · subst q
    unfold feeBudget at budget
    split at budget <;> omega
  · exact Nat.lt_of_lt_of_le (Nat.lt_of_le_of_lt budget
      (feeBudget_lt _ _ _ _ (Nat.pos_of_ne_zero zero) positive)) qLe

-- Per-stream residuals sum to a strict bound whenever one live slice
-- reserves positive weight. A zero debit is separately harmless.
theorem aggregate_fee_strict (slice : Nat × Nat) (others : List (Nat × Nat))
    (reserved : slice.1 < slice.2) (bounded : ∀ p ∈ others, p.1 ≤ p.2) :
    slice.1 + (others.map Prod.fst).sum < slice.2 + (others.map Prod.snd).sum := by
  have rest : (others.map Prod.fst).sum ≤ (others.map Prod.snd).sum := by
    induction others with
    | nil => simp
    | cons hd tl ih =>
      simp only [List.map_cons, List.sum_cons]
      exact Nat.add_le_add (bounded hd (by simp)) (ih (fun p hp => bounded p (by simp [hp])))
  exact Nat.add_lt_add_of_lt_of_le reserved rest

-- The aggregate fee debit can be discharged by a book-level reservation
-- witness: the debit fits below a positive residual slice of live weight.
theorem reserve_excludes_exhaustion (b : Book) (burn reserve : Nat)
    (positive : 0 < reserve) (room : burn + reserve ≤ b.units) :
    FeeExhaustionSafe b burn := by
  intro eq
  omega

theorem positive_reserve (supply minimumRate : Nat) (hs : 0 < supply)
    (hr : 0 < minimumRate) :
    0 < Inv66.ceilDiv (supply * minimumRate) (10^18) := by
  have prod := Nat.mul_pos hs hr
  by_cases hz : Inv66.ceilDiv (supply * minimumRate) (10^18) = 0
  · have := (ceil_le _ _ 0 (by decide)).mp (Nat.le_of_eq hz)
    simp at this
    omega
  · exact Nat.pos_of_ne_zero hz

theorem feeBudget_le (q reserve available total : Nat) :
    feeBudget q reserve available total ≤ q := by
  unfold feeBudget
  split
  · exact Nat.zero_le _
  · exact Nat.sub_le ..

theorem resolution_exhaustion (b : Book) (q supply minimumRate burn : Nat)
    (h : Safe b) (rate : 0 < minimumRate) (included : q ≤ b.units)
    (noOrphan : supply = 0 → q = 0)
    (budget : burn ≤ feeBudget q (Inv66.ceilDiv (supply * minimumRate) (10^18))
      (net b) b.units) :
    FeeExhaustionSafe b burn := by
  intro full
  by_cases empty : b.units = 0
  · exact (h.empty empty).2
  · by_cases zero : supply = 0
    · have le := Nat.le_trans budget (feeBudget_le ..)
      have := noOrphan zero
      omega
    · have strict := resolution_fee_strict _ _ _ _ _ (Nat.pos_of_ne_zero empty)
        included (positive_reserve _ _ (Nat.pos_of_ne_zero zero) rate) budget
      omega

structure FeeSlice where
  units : Nat
  supply : Nat
  rate : Nat
  deadline : Nat

def FeeSlice.commitment (q : FeeSlice) (clock : Nat) : Nat :=
  q.rate * (q.deadline - clock)

-- A zero-weight slice has no future debit. A positive one retains weight
-- even if every remaining calendar second is charged.
structure FeeSlice.Valid (q : FeeSlice) (clock : Nat) : Prop where
  noOrphan : q.supply = 0 → q.units = 0
  reserved : q.units = 0 → q.commitment clock = 0
  strict : 0 < q.units → q.commitment clock < q.units

theorem FeeSlice.install_budget (q : FeeSlice) (clock rate deadline available total minRate : Nat)
    (h : q.Valid clock) (minimum : 0 < minRate)
    (fits : rate * (deadline - clock) ≤
      feeBudget q.units (Inv66.ceilDiv (q.supply * minRate) (10^18)) available total) :
    ({ q with rate := rate, deadline := deadline } : FeeSlice).Valid clock := by
  refine ⟨h.noOrphan, ?_, ?_⟩
  · intro zero
    have le := Nat.le_trans fits (feeBudget_le ..)
    exact Nat.eq_zero_of_le_zero (zero ▸ le)
  · intro positive
    change 0 < q.units at positive
    have supply : 0 < q.supply := by
      by_cases zero : q.supply = 0
      · have := h.noOrphan zero
        omega
      · exact Nat.pos_of_ne_zero zero
    exact Nat.lt_of_le_of_lt fits (feeBudget_lt _ _ _ _ positive
      (positive_reserve _ _ supply minimum))

-- normalizeFeeStream clips before rounding down.
theorem normalized_commitment (rate clock deadline budget : Nat)
    (endBound : deadline ≤ clock + budget / rate) :
    rate * (deadline - clock) ≤ budget := by
  have duration : deadline - clock ≤ budget / rate := Nat.sub_le_of_le_add (by simpa [Nat.add_comm] using endBound)
  calc
    rate * (deadline - clock) ≤ rate * (budget / rate) := Nat.mul_le_mul_left _ duration
    _ ≤ budget := by rw [Nat.mul_comm]; exact Nat.div_mul_le_self ..

def FeeSlice.debit (q : FeeSlice) (before after : Nat) (funded : Bool) : Nat :=
  if funded then q.rate * (min after q.deadline - min before q.deadline) else 0

theorem FeeSlice.clock_budget (q : FeeSlice) (before after : Nat) (funded : Bool)
    (forward : before ≤ after) :
    q.debit before after funded + q.commitment after ≤ q.commitment before := by
  have split : min after q.deadline - min before q.deadline + (q.deadline - after) =
      q.deadline - before := by omega
  unfold debit commitment
  cases funded
  · simp only [Bool.false_eq_true, if_false, Nat.zero_add]
    exact Nat.mul_le_mul_left _ (Nat.sub_le_sub_left forward _)
  · simp only [if_true]
    rw [← Nat.mul_add, split]
    exact Nat.le_refl _

def FeeSlice.advance (q : FeeSlice) (before after : Nat) (funded : Bool) : FeeSlice :=
  { q with units := q.units - q.debit before after funded }

theorem FeeSlice.advance_valid (q : FeeSlice) (before after : Nat) (funded : Bool)
    (forward : before ≤ after) (h : q.Valid before) :
    (q.advance before after funded).Valid after := by
  have cap := q.clock_budget before after funded forward
  constructor
  · intro hs
    simp [advance, h.noOrphan hs]
  · intro hz
    change q.units - q.debit before after funded = 0 at hz
    change q.commitment after = 0
    by_cases zero : q.units = 0
    · have := h.reserved zero
      omega
    · have := h.strict (Nat.pos_of_ne_zero zero)
      omega
  · intro positive
    change 0 < q.units - q.debit before after funded at positive
    change q.commitment after < q.units - q.debit before after funded
    have := h.strict (show 0 < q.units by omega)
    omega

def FeeSlice.redeem (q : FeeSlice) (shares : Nat) : FeeSlice :=
  { q with units := q.units - Inv66.redeemed q.units q.supply shares
           supply := q.supply - shares
           rate := q.rate * (q.supply - shares) / q.supply }

theorem FeeSlice.redeem_valid (q : FeeSlice) (clock shares : Nat)
    (bounded : shares ≤ q.supply) (h : q.Valid clock) :
    (q.redeem shares).Valid clock := by
  by_cases full : shares = q.supply
  · subst shares
    constructor <;> simp [redeem, Inv66.redeemed, commitment]
  · have notAll : shares < q.supply := by omega
    have supply : 0 < q.supply := by omega
    have remains : 0 < q.supply - shares := by omega
    have held := (Inv66.partial_redemption q.units q.supply shares notAll).2.1
    have floor := Nat.mul_le_mul_right (q.deadline - clock)
      (Nat.div_mul_le_self (q.rate * (q.supply - shares)) q.supply)
    have budget : (q.redeem shares).commitment clock * q.supply ≤
        q.commitment clock * (q.supply - shares) := by
      simpa only [redeem, commitment, Nat.mul_right_comm] using floor
    change q.units * (q.supply - shares) ≤ (q.redeem shares).units * q.supply at held
    have strict (positive : 0 < q.units) :
        (q.redeem shares).commitment clock < (q.redeem shares).units := by
      apply Nat.lt_of_mul_lt_mul_right (a := q.supply)
      exact Nat.lt_of_lt_of_le (Nat.lt_of_le_of_lt budget
        (Nat.mul_lt_mul_of_pos_right (h.strict positive) remains)) held
    constructor
    · intro hz
      change q.supply - shares = 0 at hz
      omega
    · intro hz
      by_cases zero : q.units = 0
      · have hb := h.reserved zero
        rw [hb, Nat.zero_mul] at budget
        exact Nat.eq_zero_of_le_zero (Nat.le_of_mul_le_mul_right
          (by simpa only [Nat.zero_mul] using budget) supply)
      · have := strict (Nat.pos_of_ne_zero zero)
        omega
    · intro positive
      apply strict
      change 0 < q.units - Inv66.redeemed q.units q.supply shares at positive
      omega

theorem FeeSlice.mint_valid (q : FeeSlice) (clock credit shares : Nat)
    (h : q.Valid clock) (issued : 0 < shares) :
    ({ q with units := q.units + credit, supply := q.supply + shares } : FeeSlice).Valid clock := by
  constructor
  · intro zero
    change q.supply + shares = 0 at zero
    omega
  · intro zero
    change q.units + credit = 0 at zero
    exact h.reserved (by omega)
  · intro positive
    change q.commitment clock < q.units + credit
    change 0 < q.units + credit at positive
    by_cases zero : q.units = 0
    · rw [h.reserved zero]
      exact positive
    · exact Nat.lt_of_lt_of_le (h.strict (Nat.pos_of_ne_zero zero)) (Nat.le_add_right ..)

-- scheduleFinality cancels the stream before the resolution debit, whether
-- or not the debit is taken. Supply stays fixed.
theorem FeeSlice.schedule_valid (q : FeeSlice) (clock burn : Nat)
    (h : q.Valid clock) :
    ({ q with units := q.units - burn, rate := 0, deadline := 0 } : FeeSlice).Valid clock := by
  constructor
  · intro zero
    simp [h.noOrphan zero]
  · simp [commitment]
  · simp [commitment]

def sliceUnits (qs : List FeeSlice) : Nat := (qs.map FeeSlice.units).sum

def holdingDebit (qs : List FeeSlice) (before after : Nat) (funded : Bool) : Nat :=
  (qs.map (fun q => q.debit before after funded)).sum

-- Each source bucket contributes rate * min(clock, end), whether it is
-- counted by the weighted prefix or by the active-rate term.
def holdingIntegral (qs : List FeeSlice) (clock : Nat) : Nat :=
  (qs.map (fun q => q.rate * min clock q.deadline)).sum

theorem holding_integral_delta (qs : List FeeSlice) (before after : Nat)
    (forward : before ≤ after) :
    holdingIntegral qs after - holdingIntegral qs before = holdingDebit qs before after true := by
  suffices exactDelta : holdingDebit qs before after true + holdingIntegral qs before =
      holdingIntegral qs after by omega
  induction qs with
  | nil => rfl
  | cons q qs ih =>
    have elapsed : min after q.deadline - min before q.deadline + min before q.deadline =
        min after q.deadline := by omega
    have qDelta : q.debit before after true + q.rate * min before q.deadline =
        q.rate * min after q.deadline := by
      simp only [FeeSlice.debit, if_true]
      rw [← Nat.mul_add, elapsed]
    change (q.debit before after true + holdingDebit qs before after true) +
      (q.rate * min before q.deadline + holdingIntegral qs before) =
      q.rate * min after q.deadline + holdingIntegral qs after
    omega

theorem holding_bound (qs : List FeeSlice) (before after : Nat) (funded : Bool)
    (forward : before ≤ after) (valid : ∀ q ∈ qs, q.Valid before) :
    holdingDebit qs before after funded ≤ sliceUnits qs ∧
      (0 < sliceUnits qs → holdingDebit qs before after funded < sliceUnits qs) := by
  induction qs with
  | nil => simp [holdingDebit, sliceUnits]
  | cons q qs ih =>
    obtain ⟨restLe, restLt⟩ := ih (fun p hp => valid p (by simp [hp]))
    have h := valid q (by simp)
    have bound := q.clock_budget before after funded forward
    change q.debit before after funded + holdingDebit qs before after funded ≤
      q.units + sliceUnits qs ∧
      (0 < q.units + sliceUnits qs → q.debit before after funded + holdingDebit qs before after funded <
        q.units + sliceUnits qs)
    by_cases zero : q.units = 0
    · have := h.reserved zero
      have debitZero : q.debit before after funded = 0 := by omega
      simpa [zero, debitZero] using And.intro restLe restLt
    · have := h.strict (Nat.pos_of_ne_zero zero)
      omega

theorem holding_exhaustion (b : Book) (qs : List FeeSlice) (before after : Nat)
    (funded : Bool) (h : Safe b) (forward : before ≤ after)
    (valid : ∀ q ∈ qs, q.Valid before) (included : sliceUnits qs ≤ b.units) :
    FeeExhaustionSafe b (holdingDebit qs before after funded) := by
  obtain ⟨bound, strict⟩ := holding_bound qs before after funded forward valid
  intro full
  by_cases empty : b.units = 0
  · exact (h.empty empty).2
  · have lt := strict (show 0 < sliceUnits qs by omega)
    omega

inductive Writer : Book → Book → Prop where
  | frame (b) : Writer b b
  | mint (b deposit credit)
      (funded : Funded b) (cashBound : b.cash + deposit < limit)
      (purchaseBound : b.units + Inv66.purchased deposit b.units (net b) < limit)
      (creditBound : credit ≤ Inv66.purchased deposit b.units (net b)) :
      Writer b (mint b deposit credit)
  | release (b burn carryDust) (inBounds : burn ≤ b.units) :
      Writer b (release b burn carryDust)
  | fees (b burn) (inBounds : burn ≤ b.units) (paid : b.rem ≤ b.cash * S)
      (exhaustion : FeeExhaustionSafe b burn) :
      Writer b (charge b burn)
  | child (b funding) (admitted : funding ≤ required (forkInput b)) :
      Writer b { forkInput b with cash := funding }
  | repair (b) (deficit : b.cash < required b) :
      Writer b { b with cash := b.cash + (required b - b.cash) }

-- Fee writers obtained from the two source transitions. Successful checked
-- net-cash subtraction supplies paid; the slice accounting supplies exhaustion.
theorem holding_writer (b : Book) (qs : List FeeSlice) (before after : Nat)
    (funded : Bool) (h : Safe b) (forward : before ≤ after)
    (valid : ∀ q ∈ qs, q.Valid before) (included : sliceUnits qs ≤ b.units)
    (paid : b.rem ≤ b.cash * S) :
    Writer b (charge b (holdingDebit qs before after funded)) :=
  Writer.fees _ _ (Nat.le_trans (holding_bound qs before after funded forward valid).1 included)
    paid (holding_exhaustion b qs before after funded h forward valid included)

theorem resolution_writer (b : Book) (q : FeeSlice) (clock minRate burn : Nat)
    (h : Safe b) (valid : q.Valid clock) (minimum : 0 < minRate)
    (included : q.units ≤ b.units) (paid : b.rem ≤ b.cash * S)
    (budget : burn ≤ feeBudget q.units (Inv66.ceilDiv (q.supply * minRate) (10^18))
      (net b) b.units) :
    Writer b (charge b burn) :=
  Writer.fees _ _ (Nat.le_trans (Nat.le_trans budget (feeBudget_le ..)) included) paid
    (resolution_exhaustion b q.units q.supply minRate burn h minimum included valid.noOrphan budget)

theorem writer_safe {before after : Book} (step : Writer before after) (h : Safe before) :
    Safe after := by
  cases step with
  | frame => exact h
  | mint _ _ funded cashBound bought credit =>
    exact mint_safe _ _ _ h funded cashBound bought credit
  | release _ _ hb => exact release_safe _ _ _ h hb
  | fees _ hb paid exhaustion => exact charge_safe _ _ h hb paid exhaustion
  | child _ admission => exact child_safe _ _ h admission
  | repair deficit => exact repair_safe _ h deficit

-- Follow any book from creation. At a fork the induction follows the new
-- child; the unchanged parent remains available as another trace.
inductive Reachable : Book → Prop where
  | create : Reachable fresh
  | next {before after} : Reachable before → Writer before after → Reachable after

theorem reachable_safe {b : Book} (trace : Reachable b) : Safe b := by
  induction trace with
  | create => exact fresh_safe
  | next _ step ih => exact writer_safe step ih

def ReadConclusion (b : Book) : Prop :=
  b.units < 2^256 ∧ b.num < 2^256 ∧ 0 < b.den ∧ b.den < 2^256 ∧ b.rem < S ∧
  b.units * b.num ≤ cap * b.den ∧ scaled b < 2^159 ∧ scaled b < 2^256 ∧
  (∀ c, required b ≤ c ↔ b.units * b.num + b.rem * b.den ≤ (c * S) * b.den)

theorem read_safe (b : Book) (h : Safe b) : ReadConclusion b := by
  have allocated := (scaled_le b cap h.den).mp h.scaled
  exact ⟨Nat.lt_trans h.units (by decide), h.num, h.den, h.denWord, h.rem,
    Nat.le_trans (Nat.le_add_right ..) allocated,
    Nat.lt_of_le_of_lt h.scaled (by decide), Nat.lt_of_le_of_lt h.scaled (by decide),
    fun c => Inv04Source.minimumCash_le _ _ _ _ c h.den⟩

theorem ordinary_and_fork {b : Book} (trace : Reachable b) :
    ReadConclusion b ∧ (forkInput b).rem = 0 ∧ ReadConclusion (forkInput b) := by
  have h := reachable_safe trace
  refine ⟨read_safe b h, ?_, read_safe _ (fork_input_safe b h)⟩
  unfold forkInput
  split <;> rfl

-- Match the historical executable theorem's exact fit premise.
theorem historical_fit (b : Book) (h : ReadConclusion b) :
    (b.units * b.num + (b.den - 1)) / b.den + b.rem < 2^256 := by
  obtain ⟨_, _, hd, _, _, _, _, fits, _⟩ := h
  have equal : (b.units * b.num + (b.den - 1)) / b.den =
      Inv66.ceilDiv (b.units * b.num) b.den := by
    have iffOrder (k : Nat) :
        (b.units * b.num + (b.den - 1)) / b.den ≤ k ↔
          Inv66.ceilDiv (b.units * b.num) b.den ≤ k := by
      rw [ceil_le _ _ _ hd, Nat.div_le_iff_le_mul_add_pred hd, Nat.mul_comm b.den k]
      omega
    exact Nat.le_antisymm ((iffOrder _).mpr (Nat.le_refl _)) ((iffOrder _).mp (Nat.le_refl _))
  rw [equal]
  exact fits

-- Local control: funded backing and a checked full debit alone do not
-- imply the empty-target bound. The slice induction excludes this debit.
theorem local_exhaustion_control :
    let b : Book := ⟨2, 1, S + 1, 1, 0⟩
    Safe b ∧ Funded b ∧ 1 ≤ b.units ∧ b.rem ≤ b.cash * S ∧
      ¬ FeeExhaustionSafe b 1 ∧ scaled (charge b 1) = 0 := by
  dsimp only
  refine ⟨?_, ?_, by decide, by decide, ?_, ?_⟩
  · constructor <;> decide
  · unfold Funded
    decide
  · intro exhaustion
    exact (by decide : ¬ S + 1 ≤ S * 1) (exhaustion rfl)
  · decide

-- The historical edge cases pin the two ceilings and the placement of the
-- checked addition. The scaled-word limit is tested before raw division.
theorem helper_controls :
    required ⟨0, S, 1, 1, 0⟩ = 1 ∧ required ⟨0, S, 1, 1, 1⟩ = 2 ∧
    scaled ⟨0, 2^256 - 1, 1, 1, 0⟩ < 2^256 ∧
    scaled ⟨0, 2^256 - 1, 1, 1, 1⟩ = 2^256 ∧
    required ⟨0, 2^256 - 1, 1, 1, 1⟩ < 2^256 := by
  decide

end Inv04Current

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for name in #[``Inv04Current.quote_credit, ``Inv04Current.reserve_excludes_exhaustion,
      ``Inv04Current.resolution_fee_strict, ``Inv04Current.aggregate_fee_strict,
      ``Inv04Current.resolution_exhaustion, ``Inv04Current.FeeSlice.install_budget,
      ``Inv04Current.FeeSlice.advance_valid, ``Inv04Current.FeeSlice.redeem_valid,
      ``Inv04Current.FeeSlice.mint_valid, ``Inv04Current.FeeSlice.schedule_valid,
      ``Inv04Current.normalized_commitment, ``Inv04Current.holding_writer,
      ``Inv04Current.resolution_writer, ``Inv04Current.holding_integral_delta,
      ``Inv04Current.ordinary_and_fork, ``Inv04Current.historical_fit,
      ``Inv04Current.helper_controls, ``Inv04Current.local_exhaustion_control] do
    for dependency in ← collectAxioms name do
      unless allowed.contains dependency do
        throwError "Unexpected axiom {dependency} in {name}"
