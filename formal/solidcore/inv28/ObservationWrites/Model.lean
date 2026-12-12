import Inv28

namespace Inv28.ObservationWrites

abbrev Storage := Nat → Nat

inductive Route where
  | callback (caller : Nat)
  | recovery (settledAt : Nat)
  deriving DecidableEq

structure Input where
  route : Route
  reportId : Nat
  escrow : Nat
  sponsor : Nat
  outcome : Nat
  processing : Bool
  amount1 : Nat
  amount2 : Nat
  minimum : Nat
  settlementTime : Nat
  chainId : Nat
  baseFee : Nat
  ceiling : Nat
  /-- The feed's immutable dispute uncertainty, passed to the capital ledger. -/
  uncertainty : Nat
  /-- Successful validation supplies the observation timestamp and computed price. -/
  validated : Option (Nat × Nat)

def routeReady (i : Input) : Prop :=
  match i.route with
  | .callback caller => caller = i.escrow
  | .recovery settledAt =>
      i.escrow ≠ 0 ∧ settledAt ≠ 0 ∧ settledAt < 2 ^ 48 ∧
        i.amount1 < 2 ^ 128 ∧ i.amount2 < 2 ^ 128

instance (i : Input) : Decidable (routeReady i) := by
  unfold routeReady
  split <;> infer_instance

inductive Event where
  | write (slot value : Nat)
  /-- The capital ledger's `acceptPrice(price, expiry, epoch, uncertainty)` call. -/
  | checkpoint (price expiry epoch uncertainty : Nat)
  | operations (reportId sponsor : Nat)
  deriving DecidableEq

def applyEvent (s : Storage) : Event → Storage
  | .write slot value => fun address => if address = slot then value else s address
  | _ => s

def replay (s : Storage) (events : List Event) : Storage :=
  events.foldl applyEvent s

structure Slots where
  eth : Nat
  rep : Nat
  epoch : Nat
  timestamp : Nat
  price : Nat

def project (slots : Slots) (s : Storage) : Canonical :=
  ⟨s slots.price, s slots.epoch, s slots.timestamp, s slots.eth, s slots.rep⟩

def report (i : Input) (timestamp price : Nat) : Report :=
  ⟨i.reportId, i.sponsor, price, timestamp, i.amount1, i.amount2⟩

def checkedWrites (s : Storage) (slots : Slots) (i : Input)
    (divider window timestamp : Nat) : Prop :=
  timestamp + window ≤ 2 ^ 48 - 1 ∧
    i.minimum ≤ i.amount1 ∧
    (i.amount1 - i.minimum) * divider < 2 ^ 256 ∧
    i.amount2 * divider < 2 ^ 256 ∧
    s slots.epoch + 1 < 2 ^ 256

instance (s : Storage) (slots : Slots) (i : Input) (d w t : Nat) :
    Decidable (checkedWrites s slots i d w t) := by
  unfold checkedWrites
  infer_instance

def checkpointOf : List Event → Option (Nat × Nat)
  | [] => none
  | .checkpoint price expiry _ _ :: _ => some (price, expiry)
  | _ :: rest => checkpointOf rest

def operationsOf : List Event → Option (Nat × Nat)
  | [] => none
  | .operations id sponsor :: _ => some (id, sponsor)
  | _ :: rest => operationsOf rest

def observe (slots : Slots) (s : Storage) (events : List Event) : Completion :=
  ⟨project slots (replay s events), checkpointOf events, operationsOf events⟩

end Inv28.ObservationWrites
