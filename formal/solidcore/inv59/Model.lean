namespace Inv59

def wordLimit : Nat := 2 ^ 256
def checkedAdd (x y : Nat) : Option Nat :=
  if x + y < wordLimit then some (x + y) else none

def put (slots : Nat → Nat) (key value : Nat) : Nat → Nat :=
  fun i => if i = key then value else slots i

structure Queues where
  capital : Nat → Nat
  serviceBurn : Nat → Nat
  localBurn : Nat → Nat
  localService : Nat → Nat
  settlement : Nat

def empty : Queues := ⟨fun _ => 0, fun _ => 0, fun _ => 0, fun _ => 0, 0⟩

structure Payment where
  recipient : Nat
  amount : Nat
  deriving DecidableEq, Repr

-- A token observation is per call. This models reported balances and return
-- behavior at the call boundary, not the token's internal implementation.
inductive TokenReturn where
  | empty | decodedTrue | decodedFalse | undecodable
  deriving DecidableEq

structure Observation where
  hasCode : Bool
  callOK : Bool
  returnValue : TokenReturn
  recipientBefore : Nat
  recipientAfter : Nat
  senderBefore : Nat
  senderAfter : Nat

abbrev accepted (o : Observation) (amount : Nat) : Prop :=
  o.hasCode = true ∧ o.callOK = true ∧
  (o.returnValue = .empty ∨ o.returnValue = .decodedTrue) ∧
  checkedAdd o.recipientBefore amount = some o.recipientAfter ∧
  checkedAdd o.senderAfter amount = some o.senderBefore

-- Each responder sees the requested recipient and amount. none means revert.
abbrev Deliver := Payment → Option Unit

def tokenDelivery (observe : Payment → Observation) : Deliver :=
  fun p => if p.amount = 0 then some () else
    if accepted (observe p) p.amount then some () else none

abbrev Attempt := Option (Queues × List Payment)

-- A failed frame commits neither its tentative writes nor its delivery trace.
def committed (before : Queues) (attempt : Attempt) : Queues × List Payment :=
  attempt.getD (before, [])

def record (send : Deliver) (recipient amount : Nat) : Option (List Payment) :=
  if amount = 0 then some [] else do
    send ⟨recipient, amount⟩
    pure [⟨recipient, amount⟩]

end Inv59
