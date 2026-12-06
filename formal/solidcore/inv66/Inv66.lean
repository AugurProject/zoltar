import Lean
import Inv66Source

namespace Inv66

-- OpenZeppelin's ceil overload is floor plus one exactly when mulmod is nonzero.
def ceilDiv (n d : Nat) : Nat := n / d + if n % d = 0 then 0 else 1

private theorem floorSplit (n d : Nat) :
    n / d * d + n % d = n := by
  simpa [Nat.mul_comm] using Nat.div_add_mod n d

private theorem ceilSplit (n d : Nat) (hd : 0 < d) :
    n ≤ ceilDiv n d * d ∧ ceilDiv n d * d < n + d ∧
      (ceilDiv n d * d = n ↔ n % d = 0) := by
  have split := floorSplit n d
  have bound := Nat.mod_lt n hd
  unfold ceilDiv
  split <;> simp [Nat.add_mul] <;> omega

private theorem ceilLe (n d cap : Nat) (hd : 0 < d) (h : n ≤ cap * d) :
    ceilDiv n d ≤ cap := by
  have bound := (ceilSplit n d hd).2.1
  by_cases le : ceilDiv n d ≤ cap
  · exact le
  · have := Nat.mul_le_mul_right d (show cap + 1 ≤ ceilDiv n d by omega)
    rw [Nat.add_mul, Nat.one_mul] at this
    omega

def purchased (deposit weight net : Nat) : Nat :=
  if weight = 0 then deposit * scale else deposit * scale * weight / net

def mintQuote (deposit weight net question supply : Nat) : Nat × Nat :=
  let bought := purchased deposit weight net
  if supply = 0 then (deposit, bought) else
    let shares := bought * supply / question
    (shares, ceilDiv (shares * question) supply)

-- The cross-product excess divided by supply * (supply + shares) is
-- the exact rational increase in scaled claim units per attoshare.
theorem existing_mint (deposit weight net question supply : Nat)
    (ht : 0 < supply) :
    let (shares, credit) := mintQuote deposit weight net question supply
    let old := question * (supply + shares)
    let new := (question + credit) * supply
    credit ≤ purchased deposit weight net ∧
    old ≤ new ∧ new < old + supply ∧
    (new = old ↔ (shares * question) % supply = 0) := by
  simp only [mintQuote, ite_eq_right (Nat.ne_of_gt ht)]
  let shares := purchased deposit weight net * supply / question
  have cap := ceilLe (shares * question) supply (purchased deposit weight net) ht
    (Nat.div_mul_le_self _ _)
  have excess := ceilSplit (shares * question) supply ht
  change ceilDiv (shares * question) supply ≤ _ ∧
    question * (supply + shares) ≤ (question + ceilDiv (shares * question) supply) * supply ∧
    (question + ceilDiv (shares * question) supply) * supply < question * (supply + shares) + supply ∧
    ((question + ceilDiv (shares * question) supply) * supply = question * (supply + shares) ↔
      (shares * question) % supply = 0)
  simp only [Nat.mul_add, Nat.add_mul, Nat.mul_comm question shares]
  exact ⟨cap, by omega, by omega, by omega⟩

theorem zero_supply_mint (deposit weight net : Nat) :
    mintQuote deposit weight net 0 0 = (deposit, purchased deposit weight net) ∧
    mintQuote deposit 0 net 0 0 = (deposit, deposit * scale) := by
  simp [mintQuote, purchased]

def redeemed (question supply shares : Nat) : Nat :=
  if shares = supply then question else question * shares / supply

theorem partial_redemption (question supply shares : Nat) (hb : shares < supply) :
    let burned := redeemed question supply shares
    let old := question * (supply - shares)
    let new := (question - burned) * supply
    burned ≤ question ∧
    old ≤ new ∧ new = old + (question * shares) % supply ∧ new < old + supply ∧
    (new = old ↔ (question * shares) % supply = 0) := by
  have ht : 0 < supply := by omega
  have le := Nat.mul_le_mul_left question (Nat.le_of_lt hb)
  have split := floorSplit (question * shares) supply
  have bound := Nat.mod_lt (question * shares) ht
  have cap : question * shares / supply ≤ question := by
    have := Nat.le_trans (Nat.div_mul_le_self (question * shares) supply) le
    exact Nat.le_of_mul_le_mul_right this ht
  simp only [redeemed, ite_eq_right (Nat.ne_of_lt hb), Nat.mul_sub, Nat.sub_mul]
  exact ⟨cap, by omega, by omega, by omega, by omega⟩

theorem last_question_burn (question supply : Nat) :
    redeemed question supply supply = question := by simp [redeemed]

def netCash (cash remainder : Nat) : Nat := cash * scale - remainder

def mintDust (deposit weight net credit : Nat) : Nat :=
  if weight = 0 then 0 else deposit * scale - ceilDiv (credit * net) weight

-- book.cashAttoEth has already been increased by the deposit.
theorem mint_dust (deposit weight net credit : Nat) (hw : 0 < weight)
    (hc : credit ≤ purchased deposit weight net) :
    ceilDiv (credit * net) weight + mintDust deposit weight net credit = deposit * scale := by
  simp only [mintDust, purchased, ite_eq_right (Nat.ne_of_gt hw)] at *
  have mul := Nat.mul_le_mul_right net hc
  have bound := Nat.div_mul_le_self (deposit * scale * weight) net
  have priced := ceilLe (credit * net) weight (deposit * scale) hw (Nat.le_trans mul bound)
  omega

def carry (remainder dust : Nat) : Nat × Nat :=
  ((remainder + dust) / scale, (remainder + dust) % scale)

-- Each scaled unit of dust lands in raw escrow or the new fractional carry.
theorem carry_escrow (cash fees remainder dust : Nat)
    (budget : remainder + dust ≤ cash * scale) :
    let (moved, next) := carry remainder dust
    moved ≤ cash ∧ next < scale ∧ moved * scale + next = remainder + dust ∧
    cash - moved + (fees + moved) = cash + fees ∧
    netCash (cash - moved) next + dust = netCash cash remainder := by
  simp only [carry, netCash, Nat.sub_mul]
  have hs : 0 < scale := by decide
  have split := floorSplit (remainder + dust) scale
  have bound := Nat.mod_lt (remainder + dust) hs
  have payable := Nat.le_of_mul_le_mul_right
    (Nat.le_trans (Nat.div_mul_le_self (remainder + dust) scale) budget) hs
  exact ⟨payable, bound, split, by omega, by omega⟩

-- Mint composition at a nonempty book: only the rounded-up value of the
-- credited units enters net backing, independently of prior carry.
theorem mint_backing (cash fees remainder deposit weight credit : Nat)
    (hr : remainder ≤ cash * scale) (hw : 0 < weight)
    (hc : credit ≤ purchased deposit weight (netCash cash remainder)) :
    let net := netCash cash remainder
    let dust := mintDust deposit weight net credit
    let (moved, next) := carry remainder dust
    moved ≤ cash + deposit ∧ next < scale ∧
    moved * scale + next = remainder + dust ∧
    cash + deposit - moved + (fees + moved) = cash + deposit + fees ∧
    netCash (cash + deposit - moved) next = net + ceilDiv (credit * net) weight := by
  dsimp only [carry]
  have decomposition := mint_dust deposit weight (netCash cash remainder) credit hw hc
  have budget : remainder + mintDust deposit weight (netCash cash remainder) credit ≤
      (cash + deposit) * scale := by rw [Nat.add_mul]; omega
  obtain ⟨payable, bound, split, conserved, netChange⟩ :=
    carry_escrow (cash + deposit) fees remainder _ budget
  have income : netCash (cash + deposit) remainder = netCash cash remainder + deposit * scale := by
    simp only [netCash, Nat.add_mul]
    omega
  exact ⟨payable, bound, split, conserved, by omega⟩

def scaledValue (weight net total : Nat) : Nat :=
  if weight = 0 || total = 0 then 0 else weight * net / total

private theorem scaledValue_le_net (weight net total : Nat) (hw : weight < total) :
    scaledValue weight net total ≤ net := by
  unfold scaledValue
  split
  · omega
  · have h := Nat.mul_le_mul_right net (Nat.le_of_lt hw)
    rw [Nat.mul_comm total] at h
    have ht : 0 < total := by omega
    exact Nat.le_of_mul_le_mul_right (Nat.le_trans (Nat.div_mul_le_self _ _) h) ht

-- A positive question's partial burn cannot empty a backing book whose
-- total includes that question. A zero-unit question can only burn zero.
theorem partial_release_is_nonlast (question supply shares total : Nat)
    (hb : shares < supply) (hq : question ≤ total) (ht : 0 < total) :
    redeemed question supply shares < total := by
  simp only [redeemed, ite_eq_right (Nat.ne_of_lt hb)]
  by_cases zero : question = 0
  · simp [zero, ht]
  · have hs : 0 < supply := by omega
    have strict := Nat.mul_lt_mul_of_pos_left hb (show 0 < question by omega)
    have floor := Nat.div_mul_le_self (question * shares) supply
    by_cases h : question * shares / supply < question
    · omega
    · have opposite := Nat.mul_le_mul_right supply (show question ≤ question * shares / supply by omega)
      omega

-- _releaseUnits' funded, non-last-book branch. Cash is debited for both
-- the payout and escrow; net cash loses exactly the rounded scaled value.
theorem funded_release (cash fees remainder burned total : Nat)
    (hr : remainder ≤ cash * scale) (hb : burned < total) :
    let value := scaledValue burned (netCash cash remainder) total
    let payout := value / scale
    let dust := value % scale
    let (moved, next) := carry remainder dust
    moved + payout ≤ cash ∧ next < scale ∧
    moved * scale + next = remainder + dust ∧
    cash - moved - payout + (fees + moved) + payout = cash + fees ∧
    netCash (cash - moved - payout) next + value = netCash cash remainder := by
  let value := scaledValue burned (netCash cash remainder) total
  have hv := scaledValue_le_net burned (netCash cash remainder) total hb
  change value ≤ netCash cash remainder at hv
  have split := floorSplit value scale
  have budget : remainder + value % scale ≤ cash * scale := by
    unfold netCash at hv
    omega
  obtain ⟨_, bound, carrySplit, _, _⟩ := carry_escrow cash fees remainder _ budget
  change (carry remainder (value % scale)).1 + value / scale ≤ cash ∧
    (carry remainder (value % scale)).2 < scale ∧
    (carry remainder (value % scale)).1 * scale + (carry remainder (value % scale)).2 =
      remainder + value % scale ∧
    cash - (carry remainder (value % scale)).1 - value / scale +
      (fees + (carry remainder (value % scale)).1) + value / scale = cash + fees ∧
    netCash (cash - (carry remainder (value % scale)).1 - value / scale)
      (carry remainder (value % scale)).2 + value = netCash cash remainder
  dsimp only [carry]
  have full : ((carry remainder (value % scale)).1 + value / scale) * scale ≤ cash * scale := by
    rw [Nat.add_mul]
    dsimp only [carry]
    unfold netCash at hv
    omega
  have payable := Nat.le_of_mul_le_mul_right full (show 0 < scale by decide)
  dsimp only [carry] at payable
  refine ⟨payable, bound, carrySplit, by omega, ?_⟩
  simp only [netCash, Nat.sub_mul]
  unfold netCash at hv
  omega

-- Frozen cash uses rawValue(Floor) with zero remainder. A runoff release
-- likewise floors the payout but leaves fee carry unchanged.
theorem raw_payout_floor (burned net total : Nat) :
    scaledValue burned net total / scale =
      if burned = 0 || total = 0 then 0 else burned * net / (total * scale) := by
  unfold scaledValue
  split <;> simp [Nat.div_div_eq_div_mul]

-- Without a carry call, the old remainder stays reserved and the new
-- fractional value stays in net backing. Frozen withdrawals use remainder 0.
theorem uncarried_release (cash remainder burned total : Nat)
    (hr : remainder ≤ cash * scale) (hb : burned < total) :
    let value := scaledValue burned (netCash cash remainder) total
    let payout := value / scale
    payout ≤ cash ∧
    netCash (cash - payout) remainder + value =
      netCash cash remainder + value % scale := by
  let value := scaledValue burned (netCash cash remainder) total
  change value / scale ≤ cash ∧
    netCash (cash - value / scale) remainder + value = netCash cash remainder + value % scale
  have hv := scaledValue_le_net burned (netCash cash remainder) total hb
  change value ≤ netCash cash remainder at hv
  have netEq : netCash cash remainder + remainder = cash * scale := by
    unfold netCash
    omega
  have split := floorSplit value scale
  have payout : (value / scale) * scale ≤ cash * scale := by omega
  refine ⟨Nat.le_of_mul_le_mul_right payout (show 0 < scale by decide), ?_⟩
  rw [show netCash (cash - value / scale) remainder =
      cash * scale - (value / scale) * scale - remainder by
        unfold netCash
        rw [Nat.sub_mul]]
  omega

#print axioms existing_mint
#print axioms zero_supply_mint
#print axioms partial_redemption
#print axioms last_question_burn
#print axioms mint_dust
#print axioms carry_escrow
#print axioms mint_backing
#print axioms partial_release_is_nonlast
#print axioms funded_release
#print axioms raw_payout_floor
#print axioms uncarried_release

end Inv66
