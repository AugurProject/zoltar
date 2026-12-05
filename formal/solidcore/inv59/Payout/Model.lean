namespace Inv59.Payout

def checkedAdd (x y : Nat) : Option Nat :=
  if x + y < 2 ^ 256 then some (x + y) else none

def put [DecidableEq α] (slots : α → β) (key : α) (value : β) : α → β :=
  fun i => if i = key then value else slots i

structure State where
  capital : Nat → Nat
  serviceBurn : Nat → Nat
  localBurn : Nat → Nat
  localService : Nat → Nat
  settlementFees : Nat
  owners : Nat × Nat → Nat
  positionOf : Nat × Nat → Nat
  positionNodes : Nat × Nat → Nat
  leafFees : Nat × Nat → Nat

structure Custody where
  settlement : Nat
  services : Nat

structure Payment where
  sender : Nat
  recipient : Nat
  amount : Nat
  deriving DecidableEq

abbrev Deliver := Payment → Option Unit
abbrev Attempt := Option (State × List Payment)

def committed (s : State) (attempt : Attempt) : State × List Payment :=
  attempt.getD (s, [])

def record (send : Deliver) (payment : Payment) : Option (List Payment) :=
  if payment.amount = 0 then some [] else do
    send payment
    pure [payment]

end Inv59.Payout
