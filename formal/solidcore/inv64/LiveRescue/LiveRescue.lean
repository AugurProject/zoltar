import ObservedPrice
import ExternalRep
import Guard

namespace Inv64.LiveRescue

open CanonicalRescue (TokenState)
open ObservedPrice (History)

/-- A live owner's index position and the REP contract's balances. -/
structure Opening where
  positions : Nat → Position
  rep : TokenState

/-- Only the addressed ledger frame commits. A failed transfer, arithmetic
    operation, prefix, replacement, or health-target check can abort it. -/
def attempt (c : ObservedPrice.Cut) (m : Market) (s : Opening) (owner amount : Nat)
    (completed : Bool) (payment : Option TokenState) : Option Opening := do
  let before := s.positions owner
  if distressed before c.liquidationPrice then
    guard (fresh c.now c.expiry)
    guard (backed before amount m.multiplier (repair m.price m.uncertainty))
  guard completed
  let moved ← payment
  let rep := before.rep + amount
  let after := {before with rep, maxPrice := maxHealthy rep before.commitment m.multiplier}
  let epoch := if fresh c.now c.expiry ∧ c.liquidationPrice ≤ after.maxPrice
               then m.epoch else before.mutationEpoch
  pure ⟨fun a => if a = owner then {after with mutationEpoch := epoch} else s.positions a, moved⟩

theorem rejected {c m s owner amount completed payment}
    (live : 0 < (s.positions owner).commitment) (multiplier : 0 < m.multiplier)
    (below : (s.positions owner).maxPrice < c.liquidationPrice)
    (bad : c.expiry ≤ c.now ∨ amount < requiredPrincipal (s.positions owner).commitment
      (repair m.price m.uncertainty) m.multiplier - (s.positions owner).rep) :
    let result := attempt c m s owner amount completed payment
    result = none ∧ result.getD s = s := by
  rcases bad with expired | short
  · simp [attempt, distressed, below, fresh, Nat.not_lt_of_ge expired, guard, failure, Alternative.failure]
  · have insufficient : ¬ repair m.price m.uncertainty ≤ maxHealthy
        ((s.positions owner).rep + amount) (s.positions owner).commitment m.multiplier := by
      rw [backing_iff live multiplier]
      omega
    by_cases h : c.now < c.expiry <;>
      simp [attempt, distressed, below, backed, fresh, h, guard, failure, Alternative.failure, insufficient]

/-- Once all other operations return, the two guards give the exact entry threshold. -/
theorem threshold {c m s owner amount} (moved : TokenState)
    (live : 0 < (s.positions owner).commitment) (multiplier : 0 < m.multiplier)
    (below : (s.positions owner).maxPrice < c.liquidationPrice) :
    (attempt c m s owner amount true (some moved)).isSome = true ↔
      c.now < c.expiry ∧ requiredPrincipal (s.positions owner).commitment
        (repair m.price m.uncertainty) m.multiplier - (s.positions owner).rep ≤ amount := by
  by_cases hf : c.now < c.expiry
  · by_cases hb : repair m.price m.uncertainty ≤ maxHealthy ((s.positions owner).rep + amount)
        (s.positions owner).commitment m.multiplier
    all_goals
      simp [attempt, distressed, below, fresh, hf, backed, hb, guard, failure, Alternative.failure]
      rw [backing_iff live multiplier] at hb
      omega
  · simp [attempt, distressed, below, fresh, hf, guard, failure, Alternative.failure]

/-- Every third-party balance is unchanged even if the two endpoints alias.
    This frame conclusion needs no aggregate supply or overflow premise. -/
theorem native_balance_frame {s t : TokenState} {ledger owner amount : Nat}
    (paid : CanonicalRescue.transferFrom s ledger owner ledger amount = some t) :
    ∀ a, a ≠ owner → a ≠ ledger → t.balanceOf a = s.balanceOf a := by
  simp only [CanonicalRescue.transferFrom] at paid
  split at paid
  · contradiction
  · obtain rfl := Option.some.inj paid
    intro a ho hl
    simp [CanonicalRescue.writeBalance, ho, hl]

def Rescued (c : ObservedPrice.Cut) (m : Market) (s next : Opening)
    (owner ledger amount : Nat) : Prop :=
    let after := next.positions owner
    c.now < c.expiry ∧ repair m.price m.uncertainty ≤ after.maxPrice ∧
    after.maxPrice = maxHealthy after.rep after.commitment m.multiplier ∧
    after.id = (s.positions owner).id ∧ after.owner = (s.positions owner).owner ∧
    after.rep = (s.positions owner).rep + amount ∧ after.commitment = (s.positions owner).commitment ∧
    liquidationStarted m after = 0 ∧ liquidationElapsed m after = 0 ∧
    (∀ a, a ≠ owner → next.positions a = s.positions a) ∧
    (∀ a, a ≠ owner → a ≠ ledger → next.rep.balanceOf a = s.rep.balanceOf a)

theorem successful {c m s owner ledger amount completed payment next}
    (history : History c) (operational : c.importing = false)
    (observation : m.observedPrice = c.observed)
    (accepted : c.liquidationPrice = liquidation m.price m.uncertainty)
    (valid : m.uncertainty < oraclePrecision)
    (below : (s.positions owner).maxPrice < c.liquidationPrice)
    (frame : ∀ t, payment = some t → ∀ a, a ≠ owner → a ≠ ledger → t.balanceOf a = s.rep.balanceOf a)
    (success : attempt c m s owner amount completed payment = some next) :
    Rescued c m s next owner ledger amount := by
  by_cases hf : c.now < c.expiry
  case neg => simp [attempt, distressed, below, fresh, hf, guard, failure, Alternative.failure] at success
  by_cases hb : repair m.price m.uncertainty ≤ maxHealthy
    ((s.positions owner).rep + amount) (s.positions owner).commitment m.multiplier
  case neg => simp [attempt, distressed, below, fresh, hf, backed, hb, guard, failure, Alternative.failure] at success
  have liquid : c.liquidationPrice ≤ maxHealthy
      ((s.positions owner).rep + amount) (s.positions owner).commitment m.multiplier :=
    accepted ▸ Nat.le_trans (liquidation_le_repair valid) hb
  cases completed <;> cases paid : payment <;>
    simp [attempt, distressed, below, fresh, hf, backed, hb, guard, failure, Alternative.failure, paid, liquid] at success
  next moved =>
    subst next
    unfold Rescued
    dsimp only
    simp only [↓reduceIte]
    refine ⟨hf, hb, trivial, trivial, trivial, trivial, trivial, ?_, ?_, ?_, frame moved paid⟩
    · exact (ObservedPrice.rescue_clocks history operational hf m _ observation accepted valid hb).1
    · exact (ObservedPrice.rescue_clocks history operational hf m _ observation accepted valid hb).2
    · intro a other
      simp [other]

inductive RepImplementation where
  | repository
  | augurChild

def RepImplementation.pull (implementation : RepImplementation)
    (s : TokenState) (ledger owner amount : Nat) : Option TokenState :=
  match implementation with
  | .repository => CanonicalRescue.transferFrom s ledger owner ledger amount
  | .augurChild => Inv49.GenesisFunding.externalTransfer s ledger owner ledger amount

/-- Both implementations write only the source and destination balance slots. -/
theorem pull_frame {s t : TokenState} {ledger owner amount : Nat} {rep : RepImplementation}
    (paid : rep.pull s ledger owner amount = some t) :
    ∀ a, a ≠ owner → a ≠ ledger → t.balanceOf a = s.balanceOf a := by
  cases rep with
  | repository => exact native_balance_frame paid
  | augurChild =>
    simp only [RepImplementation.pull, Inv49.GenesisFunding.externalTransfer] at paid
    split at paid
    · contradiction
    · split at paid
      · contradiction
      · obtain rfl := Option.some.inj paid
        intro a other outside
        simp [Inv49.CanonicalFunding.approve, CanonicalRescue.writeBalance, other, outside]

theorem catalogue (rep : RepImplementation) {c m s owner ledger amount completed}
    (history : History c) (operational : c.importing = false)
    (observation : m.observedPrice = c.observed)
    (accepted : c.liquidationPrice = liquidation m.price m.uncertainty)
    (valid : m.uncertainty < oraclePrecision)
    (live : 0 < (s.positions owner).commitment) (multiplier : 0 < m.multiplier)
    (below : (s.positions owner).maxPrice < c.liquidationPrice) :
    let payment := rep.pull s.rep ledger owner amount
    let result := attempt c m s owner amount completed payment
    (∀ next, result = some next → Rescued c m s next owner ledger amount) ∧
    ((c.expiry ≤ c.now ∨ amount < requiredPrincipal (s.positions owner).commitment
      (repair m.price m.uncertainty) m.multiplier - (s.positions owner).rep) →
      result = none ∧ result.getD s = s) := by
  refine ⟨?_, rejected live multiplier below⟩
  intro next run
  exact successful history operational observation accepted valid below
    (fun _ paid => pull_frame paid) run

#print axioms threshold
#print axioms catalogue
#print axioms pull_frame
#print axioms rejected
#print axioms native_balance_frame
#print axioms successful

end Inv64.LiveRescue
