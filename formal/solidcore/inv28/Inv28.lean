import Std

namespace Inv28

structure Canonical where
  price : Nat
  epoch : Nat
  timestamp : Nat
  exposureEth : Nat
  exposureRep : Nat
  deriving DecidableEq

structure Report where
  id : Nat
  sponsor : Nat
  price : Nat
  timestamp : Nat
  collateral : Nat
  rep : Nat

structure Completion where
  canonical : Canonical
  checkpoint : Option (Nat × Nat)
  executeOperations : Option (Nat × Nat)

def validUntil (s : Canonical) (window : Nat) : Nat :=
  if s.timestamp = 0 then 0 else s.timestamp + window

/-- Projection after validation and the base-fee deferral guard. -/
def complete (s : Canonical) (r : Report) (minimum divider window : Nat)
    (accepted canonicalOperations : Bool) : Completion :=
  let newer := accepted && decide (s.timestamp < r.timestamp)
  let updated := if newer then
    ⟨r.price, s.epoch + 1, r.timestamp, (r.collateral - minimum) * divider, r.rep * divider⟩
    else s
  ⟨updated, if newer then some (r.price, r.timestamp + window) else none,
    if accepted || canonicalOperations then some (r.id, r.sponsor) else none⟩

theorem newer_report (s : Canonical) (r : Report) (m d w : Nat) (op : Bool)
    (h : s.timestamp < r.timestamp) :
    complete s r m d w true op =
      ⟨⟨r.price, s.epoch + 1, r.timestamp, (r.collateral - m) * d, r.rep * d⟩,
       some (r.price, r.timestamp + w), some (r.id, r.sponsor)⟩ := by
  simp [complete, h]

theorem equal_report (s : Canonical) (r : Report) (m d w : Nat) (op : Bool)
    (h : s.timestamp = r.timestamp) :
    complete s r m d w true op = ⟨s, none, some (r.id, r.sponsor)⟩ ∧
    validUntil (complete s r m d w true op).canonical w = validUntil s w := by
  simp [complete, h]

theorem rejected_report (s : Canonical) (r : Report) (m d w : Nat) (op : Bool) :
    (complete s r m d w false op).canonical = s ∧
    (complete s r m d w false op).checkpoint = none := by simp [complete]

theorem first_accepted (s : Canonical) (a b : Report) (m d w : Nat)
    (newer : s.timestamp < a.timestamp) (same : a.timestamp = b.timestamp)
    (different : a.price ≠ b.price) :
    let first := (complete s a m d w true false).canonical
    let second := (complete s b m d w true false).canonical
    (complete first b m d w true false).canonical = first ∧
    (complete second a m d w true false).canonical = second ∧ first.price ≠ second.price := by
  simp [complete, same, same ▸ newer, different]

#print axioms newer_report
#print axioms equal_report
#print axioms rejected_report
#print axioms first_accepted

end Inv28
