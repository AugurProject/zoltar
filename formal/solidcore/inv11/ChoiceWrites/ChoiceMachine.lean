import ExportInventory

namespace Inv11.ChoiceWrites

set_option autoImplicit false

open ChildSlots (Counters write)
open Inv12.ExportInventory (Account)

abbrev WordLimit := 2^256

def guard (p : Prop) [Decidable p] : Option Unit :=
  if p then some () else none

def checked (n : Nat) : Option Nat :=
  if n < WordLimit then some n else none

def sub (a b : Nat) : Option Nat :=
  if b ≤ a then some (a - b) else none

-- Full product. The quotient, rather than the intermediate product, must fit.
def mulDiv (x y d : Nat) : Option Nat :=
  if d = 0 then none else checked (x * y / d)

-- The implementation checks the high limb against the denominator. This is
-- equivalent to the translated quotient-fit check for a positive denominator.
theorem quotient_fits_iff {product denominator : Nat} (positive : 0 < denominator) :
    product / denominator < WordLimit ↔ product / WordLimit < denominator := by
  rw [Nat.div_lt_iff_lt_mul positive, Nat.div_lt_iff_lt_mul (Nat.two_pow_pos 256),
    Nat.mul_comm denominator WordLimit]

#print axioms quotient_fits_iff

structure Marker where
  outcome : Nat
  recorded : Bool
  deriving DecidableEq

structure Storage where
  counters : Nat → Counters
  assignedCash : Nat → Nat
  choice : Nat → Nat → Marker

def initial : Storage := ⟨fun _ => ⟨0, 0, 0⟩, fun _ => 0, fun _ _ => ⟨0, false⟩⟩

def Storage.setBacking (s : Storage) (child value : Nat) : Storage :=
  { s with counters := write s.counters child { s.counters child with backing := value } }

def Storage.setCommitment (s : Storage) (child value : Nat) : Storage :=
  { s with counters := write s.counters child { s.counters child with commitment := value } }

def Storage.setParentCash (s : Storage) (child value : Nat) : Storage :=
  { s with counters := write s.counters child { s.counters child with gross := value } }

def Storage.setAssignedCash (s : Storage) (source value : Nat) : Storage :=
  { s with assignedCash := write s.assignedCash source value }

structure ImportArgs where
  child : Nat
  owner : Nat
  position : Account
  target : Nat
  deriving DecidableEq

structure Input where
  source : Nat
  outcome : Nat
  owner : Nat
  child : Nat
  position : Account
  target : Nat
  forkCash : Nat
  forkCommitment : Nat

def Storage.record (s : Storage) (i : Input) : Storage :=
  { s with choice := write s.choice i.source (write (s.choice i.source) i.owner ⟨i.outcome, true⟩) }

-- Receipt of the successful external call at the marked state.
abbrev Import := Storage → ImportArgs → Bool

end Inv11.ChoiceWrites
