import Inv64

namespace Inv64.ObservedPrice

structure Cut where
  now : Nat
  expiry : Nat
  importing : Bool
  liquidationPrice : Nat
  observed : Nat
  deriving DecidableEq, Repr

inductive Write where
  | accept (liquidationPrice expiry : Nat)
  | beginImport
  | seal
  | frame

def Write.apply (w : Write) (s : Cut) : Cut := match w with
  | .accept price expiry =>
    { s with expiry, liquidationPrice := price, observed := if s.importing then s.observed else price }
  | .beginImport => { s with importing := true }
  | .seal =>
    { s with importing := false, observed := if s.now < s.expiry then s.liquidationPrice else s.observed }
  | .frame => s

def Agrees (s : Cut) : Prop :=
  s.importing = false → s.now < s.expiry → s.observed = s.liquidationPrice

inductive History : Cut → Prop where
  | init (now) : History ⟨now, 0, false, 0, 0⟩
  | advance {s} : History s → ∀ now, s.now ≤ now → History { s with now }
  | write {s} : History s → ∀ w : Write, History (w.apply s)
  | rollback {s} : History s → History s

theorem fresh_observation {s} (h : History s) : Agrees s := by
  induction h with
  | init => simp [Agrees]
  | advance _ now ordered ih =>
    exact fun active fresh => ih active (Nat.lt_of_le_of_lt ordered fresh)
  | write _ w ih =>
    cases w <;> first | exact ih | simp (config := { contextual := true }) [Agrees, Write.apply]
  | rollback _ ih => exact ih

/-- The first price comparison in the getter suffices for arbitrary epoch and floor words. -/
theorem rescue_clocks {s : Cut} (history : History s) (openLedger : s.importing = false)
    (fresh : s.now < s.expiry) (m : Market) (after : Position)
    (indexRead : m.observedPrice = s.observed)
    (accepted : s.liquidationPrice = liquidation m.price m.uncertainty)
    (validError : m.uncertainty < oraclePrecision)
    (replacement : repair m.price m.uncertainty ≤ after.maxPrice) :
    liquidationStarted m after = 0 ∧ liquidationElapsed m after = 0 := by
  have healthy : m.observedPrice ≤ after.maxPrice := by
    rw [indexRead, fresh_observation history openLedger fresh, accepted]
    exact Nat.le_trans (liquidation_le_repair validError) replacement
  simp [liquidationStarted, liquidationElapsed, distressObservation, healthy]

-- The report expires at the seal timestamp. Only the next acceptance synchronizes the prices.
example :
    let opening : Cut := ⟨7, 0, false, 0, 0⟩
    let staged := (Write.accept 20 9).apply (Write.beginImport.apply opening)
    let atExpiry := Write.seal.apply { staged with now := 9 }
    let renewed := (Write.accept 30 18).apply atExpiry
    (Write.seal.apply staged).observed = 20 ∧ atExpiry.observed = 0 ∧
      atExpiry.liquidationPrice = 20 ∧ renewed.observed = 30 := by decide

end Inv64.ObservedPrice
