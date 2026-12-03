import Lean

namespace Inv67.PublicReservations.Escrow

/-- 'collected' counts this book's successful collectFees operands from the
    chosen opening. It is independent of later spending from service custody. -/
structure Counters where
  activeCash : Nat
  stored : Nat
  collected : Nat
  actorPaid : Nat

def gross (c : Counters) := c.stored + c.collected

inductive Frame : Counters → Nat → Counters → Prop where
  | charge (c amount) (enough : amount ≤ c.activeCash) :
      Frame c amount {c with activeCash := c.activeCash - amount, stored := c.stored + amount}
  | collect (c amount) (enough : amount ≤ c.stored) :
      Frame c 0 {c with stored := c.stored - amount, collected := c.collected + amount}

inductive Frames (opening : Counters) : Nat → Counters → Prop where
  | nil : Frames opening 0 opening
  | snoc {s z total added} : Frames opening total s → Frame s added z → Frames opening (total+added) z

theorem frame_projection {o z total} (frames : Frames o total z) :
    gross z = gross o + total ∧ z.activeCash + total = o.activeCash ∧ z.actorPaid = o.actorPaid := by
  induction frames with
  | nil => simp
  | snoc _ change ih =>
    cases change <;> simp [gross] at * <;> omega

#print axioms frame_projection

end Inv67.PublicReservations.Escrow
