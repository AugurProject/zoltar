import Accumulator

/-! INV-22 on main `4e35331bcc`: conservation and the final dust bound of the repair-auction
cohort's per-lot fee accumulator, over the `claim` step of `Accumulator.lean` (bound statement
by statement to `SecurityPoolCapitalRepairAuctionDelegate.claimBid` by `check.py`).

A run is the sequence of winning claims after `install`. Each event `(lots, added)` is one
`claimBid` of a bid with `lots > 0` filled lots that collects `added` fees from the cohort
position (`commitmentIndex.claim`). A zero-fill or repeated claim returns before that
collection and changes no accumulator field, so it is not an event. -/

namespace Inv22Current

/-- The accrual half of `claim`. -/
def accrue (c : Cohort) (added : Nat) : Cohort :=
  if added ≠ 0 then
    let scaled := added * scale + c.remainder
    { c with feesPerLot := c.feesPerLot + scaled / c.remainingLots,
             remainder := scaled % c.remainingLots, unallocated := c.unallocated + added }
  else c

theorem claim_eq (c : Cohort) (lots added : Nat) :
    claim c lots added =
      ({ accrue c added with
          unallocated := (accrue c added).unallocated - lots * (accrue c added).feesPerLot / scale,
          remainingLots := (accrue c added).remainingLots - lots },
       lots * (accrue c added).feesPerLot / scale) := by
  unfold claim accrue
  split <;> rfl

/-- The scaled unallocated fees cover every unclaimed lot's accumulator share and the carried
    remainder, with `dust` left over from the floors of earlier payments. -/
def Covers (c : Cohort) (dust : Nat) : Prop :=
  scale * c.unallocated = c.remainingLots * c.feesPerLot + c.remainder + dust

theorem accrue_covers {c : Cohort} {dust : Nat} (added : Nat) (h : Covers c dust) :
    Covers (accrue c added) dust ∧ (accrue c added).remainingLots = c.remainingLots ∧
      (accrue c added).unallocated = c.unallocated + added := by
  unfold accrue
  split
  · refine ⟨?_, rfl, rfl⟩
    have hq := Nat.div_add_mod (added * scale + c.remainder) c.remainingLots
    unfold Covers at *
    dsimp only
    rw [Nat.mul_add, Nat.mul_add, Nat.mul_comm scale added]
    omega
  · next zero =>
    have : added = 0 := by simpa using zero
    subst this
    exact ⟨h, rfl, rfl⟩

/-- One winning claim keeps the cover. Its floored payment adds less than one scaled unit to the
    dust, the paid and unallocated fees grow exactly by the collected amount, and the checked
    subtraction of the payment from the unallocated fees cannot underflow. -/
theorem claim_covers {c : Cohort} {dust : Nat} (lots added : Nat) (h : Covers c dust)
    (fits : lots ≤ c.remainingLots) :
    Covers (claim c lots added).1 (dust + lots * (accrue c added).feesPerLot % scale) ∧
      lots * (accrue c added).feesPerLot % scale < scale ∧
      (claim c lots added).2 ≤ (accrue c added).unallocated ∧
      (claim c lots added).2 + (claim c lots added).1.unallocated = c.unallocated + added ∧
      (claim c lots added).1.remainingLots = c.remainingLots - lots ∧
      (claim c lots added).1.remainder = (accrue c added).remainder := by
  obtain ⟨cover, sameLots, grown⟩ := accrue_covers added h
  rw [claim_eq]
  generalize accrue c added = k at cover sameLots grown
  unfold Covers at cover ⊢
  have split := Nat.div_add_mod (lots * k.feesPerLot) scale
  have scalePos : 0 < scale := by decide
  have share : k.remainingLots * k.feesPerLot = (k.remainingLots - lots) * k.feesPerLot + lots * k.feesPerLot := by
    rw [← Nat.add_mul, Nat.sub_add_cancel (sameLots ▸ fits)]
  have paid : lots * k.feesPerLot / scale ≤ k.unallocated := by
    apply Nat.le_of_mul_le_mul_left _ scalePos
    omega
  refine ⟨?_, Nat.mod_lt _ scalePos, paid, ?_, by simp [sameLots], rfl⟩
  · dsimp only
    rw [Nat.mul_sub]
    omega
  · dsimp only
    omega

/-- Winning claims in order: `(lots, added)` per claim. Returns the final cohort and the fee each
    claim paid. -/
def run : Cohort → List (Nat × Nat) → Cohort × List Nat
  | c, [] => (c, [])
  | c, (lots, added) :: rest =>
      let first := claim c lots added
      let later := run first.1 rest
      (later.1, first.2 :: later.2)

/-- The run invariant from any covered state. `installed` bounds the lot count and the carried
    remainder, which is a remainder modulo a positive lot count at its last accrual. -/
theorem run_covers (installed : Nat) :
    ∀ (events : List (Nat × Nat)) (c : Cohort) (dust : Nat), Covers c dust →
      c.remainingLots ≤ installed → c.remainder < installed →
      (∀ e ∈ events, 0 < e.1) → (events.map Prod.fst).sum ≤ c.remainingLots →
      ∃ dust', Covers (run c events).1 dust' ∧ dust' ≤ dust + events.length * (scale - 1) ∧
        (run c events).2.sum + (run c events).1.unallocated = c.unallocated + (events.map Prod.snd).sum ∧
        (run c events).1.remainingLots = c.remainingLots - (events.map Prod.fst).sum ∧
        (run c events).1.remainder < installed ∧ (run c events).1.remainingLots ≤ installed
  | [], c, dust, h, lotsBound, remBound, _, _ =>
      ⟨dust, h, by simp, by simp [run], by simp [run], remBound, lotsBound⟩
  | (lots, added) :: rest, c, dust, h, lotsBound, remBound, positive, enough => by
      have pos : 0 < lots := positive (lots, added) (by simp)
      simp only [List.map_cons, List.sum_cons] at enough
      have fits : lots ≤ c.remainingLots := by omega
      obtain ⟨cover, small, _, total, lotsAfter, remAfter⟩ := claim_covers lots added h fits
      have remNext : (claim c lots added).1.remainder < installed := by
        rw [remAfter]
        unfold accrue
        split
        · exact Nat.lt_of_lt_of_le (Nat.mod_lt _ (by omega)) lotsBound
        · exact remBound
      obtain ⟨dust', cover', bound', total', lots', rem', lotsBound'⟩ :=
        run_covers installed rest (claim c lots added).1 _ cover (by rw [lotsAfter]; omega) remNext
          (fun e he => positive e (by simp [he])) (by rw [lotsAfter]; omega)
      refine ⟨dust', cover', ?_, ?_, ?_, rem', lotsBound'⟩
      · simp only [List.length_cons]
        rw [Nat.add_mul, Nat.one_mul]
        omega
      · simp only [run, List.sum_cons, List.map_cons]
        omega
      · simp only [run, List.map_cons, List.sum_cons]
        rw [lots', lotsAfter]
        omega

theorem install_covers (lots : Nat) : Covers (install lots) 0 := by
  simp [Covers, install]

/-- INV-22 on main, from installation through any sequence of winning claims of all `lots`.
    Paid fees plus the unallocated balance equal every collected fee. After the last claim the
    scaled unallocated balance is the carried remainder, below the installed lot count, plus
    dust of less than one attoETH per claimed winning bid. -/
theorem catalogue (lots : Nat) (installed : 0 < lots) (events : List (Nat × Nat))
    (positive : ∀ e ∈ events, 0 < e.1) (allClaimed : (events.map Prod.fst).sum = lots) :
    (run (install lots) events).2.sum + (run (install lots) events).1.unallocated =
        (events.map Prod.snd).sum ∧
      (run (install lots) events).1.remainingLots = 0 ∧
      ∃ dust, scale * (run (install lots) events).1.unallocated =
          (run (install lots) events).1.remainder + dust ∧
        dust ≤ events.length * (scale - 1) ∧ (run (install lots) events).1.remainder < lots := by
  obtain ⟨dust, cover, bound, total, remaining, rem, _⟩ :=
    run_covers lots events (install lots) 0 (install_covers lots) (by simp [install])
      (by simp [install]; exact installed) positive (by simp [install, allClaimed])
  have zero : (run (install lots) events).1.remainingLots = 0 := by
    rw [remaining]; simp [install, allClaimed]
  refine ⟨by simpa [install] using total, zero, dust, ?_, by simpa using bound, rem⟩
  unfold Covers at cover
  rw [zero, Nat.zero_mul, Nat.zero_add] at cover
  exact cover

/-- With fewer than `10^18` lots the carried remainder is below one attoETH. -/
theorem remainder_below_unit (lots : Nat) (installed : 0 < lots) (events : List (Nat × Nat))
    (positive : ∀ e ∈ events, 0 < e.1) (allClaimed : (events.map Prod.fst).sum = lots)
    (few : lots < scale) :
    (run (install lots) events).1.remainder < scale := by
  obtain ⟨_, _, _, _, _, rem⟩ := catalogue lots installed events positive allClaimed
  omega

#print axioms claim_covers
#print axioms run_covers
#print axioms catalogue
#print axioms remainder_below_unit

end Inv22Current
