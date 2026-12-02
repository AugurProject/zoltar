import Proof

namespace Inv46Committed
open Inv46

def scaledValue (b : Book) (weight : Nat) : Nat :=
  if weight = 0 ∨ b.units = 0 then 0
  else weight * (b.cash * scale - b.carry) / b.units

def feeEarned (b : Book) (weight : Nat) := scaledValue b weight + b.carry

def charge (b : Book) (weight : Nat) : Book :=
  { b with units := b.units - weight
           cash := b.cash - feeEarned b weight / scale
           carry := feeEarned b weight % scale }

def dust (b : Book) (amount : Nat) : Book :=
  { b with cash := b.cash - (b.carry + amount) / scale
           carry := (b.carry + amount) % scale }

def clearEmpty (b : Book) : Book :=
  if b.units = 0 then { b with carry := 0, target := root.target } else b

def release (b : Book) (weight : Nat) (carryDust : Bool) : Book :=
  if weight = b.units then clearEmpty { b with units := 0, cash := 0 }
  else
    let value := scaledValue b weight
    let afterDust := if carryDust = true ∧ b.requiredCash ≤ b.cash then dust b (value % scale) else b
    clearEmpty { afterDust with units := b.units - weight, cash := afterDust.cash - value / scale }

theorem charge_zero (b : Book) (normalized : b.carry < scale) : charge b 0 = b := by
  simp [charge, feeEarned, scaledValue, Nat.div_eq_of_lt normalized, Nat.mod_eq_of_lt normalized]

theorem charge_all (b : Book) (live : 0 < b.units) (fits : b.carry ≤ b.cash * scale) :
    charge b b.units = { b with units := 0, cash := 0, carry := 0 } := by
  have earned : feeEarned b b.units = b.cash * scale := by
    simp [feeEarned, scaledValue, Nat.ne_of_gt live, Nat.mul_comm b.units,
      Nat.mul_div_cancel _ live, Nat.sub_add_cancel fits]
  simp [charge, earned, Nat.mul_div_cancel _ scale_pos]

theorem release_zero (b : Book) (live : 0 < b.units) (normalized : b.carry < scale) (mode : Bool) :
    release b 0 mode = b := by
  simp [release, scaledValue, clearEmpty, Nat.ne_of_gt live, Ne.symm (Nat.ne_of_gt live)]
  split <;> simp [dust, Nat.div_eq_of_lt normalized,
    Nat.mod_eq_of_lt normalized]

theorem release_all (b : Book) (mode : Bool) : release b b.units mode = root := by
  simp [release, clearEmpty, root]

-- The weight records the actual operand of a checked aggregate subtraction.
-- A skipped charge/reservation is represented by frame; a zero-weight holding
-- charge can execute and therefore has its own constructor.
inductive Op : Book → Nat → Book → Prop where
  | frame (b : Book) : Op b 0 b
  | fee (b : Book) (weight : Nat) (unitsFit : weight ≤ b.units)
      (netFits : b.carry ≤ b.cash * scale)
      (cashFits : feeEarned b weight / scale ≤ b.cash) :
      Op b weight (charge b weight)
  | released (b : Book) (weight : Nat) (mode : Bool) (unitsFit : weight ≤ b.units) :
      Op b weight (release b weight mode)
  | child (c : ChildFunding.Cursor) (parent auction : Nat)
      (fresh : ChildFunding.UntouchedCarry c.store)
      (cap : parent + auction ≤ ChildFunding.requiredForkCash c.store c.id) :
      Op c.book 0 (c.child parent auction).book
  | repair (c : ChildFunding.Cursor) (maximum : Nat)
      (under : ChildFunding.runoff c.store c.id)
      (cap : ChildFunding.deficit c.store c.id ≤ maximum) :
      Op c.book 0 c.repair.book

theorem child_book (c : ChildFunding.Cursor) (parent auction : Nat)
    (fresh : ChildFunding.UntouchedCarry c.store) :
    (c.child parent auction).book = c.book.child (parent + auction) :=
  ChildFunding.child_writes _ _ _ _ fresh

theorem repair_book (c : ChildFunding.Cursor) :
    c.repair.book = c.book.topUp (ChildFunding.deficit c.store c.id) :=
  ChildFunding.topUp_writes _ _ _

theorem op_balance {b c : Book} {weight : Nat} (op : Op b weight c) :
    b.units = c.units + weight := by
  cases op with
  | frame => simp
  | fee _ _ fit _ _ => exact (Nat.sub_add_cancel fit).symm
  | released b weight mode fit =>
    simp only [release]
    split <;> rename_i eq
    · simp [clearEmpty, eq]
    · have positive : b.units - weight ≠ 0 := by omega
      simp [clearEmpty, positive, Nat.sub_add_cancel fit]
  | child _ _ _ fresh _ => simp [child_book _ _ _ fresh, Book.child]
  | repair => simp [repair_book, Book.topUp]

theorem zero_projects {b c : Book} (op : Op b 0 c) (live : 0 < b.units)
    (normalized : b.carry < scale) : Step b c := by
  cases op with
  | frame => exact .frame _
  | fee => rw [charge_zero _ normalized]; exact .frame _
  | released => rw [release_zero _ live normalized]; exact .frame _
  | child cursor parent auction fresh cap =>
    rw [child_book _ _ _ fresh]
    exact .fork _ cap
  | repair cursor maximum under cap =>
    rw [repair_book]
    apply Step.topUp
    have cash := (ChildFunding.repair_exact _ _ under).1
    simp only [ChildFunding.repair, ChildFunding.topUp, ChildFunding.put] at cash
    exact Nat.le_of_eq cash

inductive Path : Book → List (Nat × Book) → Book → Prop where
  | stop (b : Book) : Path b [] b
  | next {b c d : Book} {weight : Nat} {rest : List (Nat × Book)} :
      Op b weight c → Path c rest d → Path b ((weight, c) :: rest) d

theorem Path.append {b c d : Book} {xs ys : List (Nat × Book)}
    (first : Path b xs c) (second : Path c ys d) : Path b (xs ++ ys) d := by
  induction first with
  | stop => exact second
  | next op _ ih => exact .next op (ih second)

theorem Path.balance {b c : Book} {log : List (Nat × Book)} (path : Path b log c) :
    b.units = c.units + (log.map Prod.fst).sum := by
  induction path with
  | stop => simp
  | next op _ ih =>
    have := op_balance op
    simp only [List.map_cons, List.sum_cons]
    omega

theorem Path.fixed {b c : Book} {log : List (Nat × Book)}
    (path : Path b log c) (same : c.units = b.units) :
    ∀ entry ∈ log, entry.1 = 0 ∧ entry.2.units = b.units := by
  induction path with
  | stop => simp
  | next op tail ih =>
    have := op_balance op
    have := tail.balance
    intro entry member
    rcases List.mem_cons.mp member with rfl | later
    · dsimp only; exact ⟨by omega, by omega⟩
    · obtain ⟨zero, units⟩ := ih (by omega) entry later
      exact ⟨zero, by omega⟩

theorem Path.projects {b c : Book} {log : List (Nat × Book)} (path : Path b log c)
    {u t : Nat} (live : 0 < u) (start : AtTarget u t b) (same : c.units = b.units) :
    Trace b (log.map Prod.snd) := by
  induction path with
  | stop => exact .nil _
  | @next before after last weight rest op tail ih =>
    have balance := op_balance op
    have suffix := tail.balance
    have step := zero_projects (show Op _ 0 _ by
      have zero : weight = 0 := by omega
      exact zero ▸ op) (start.1 ▸ live) (start.2.1 ▸ scale_pos)
    exact .next step (ih (preserves live start step) (by omega))

def Reads (u t : Nat) (b : Book) : Prop :=
  AtTarget u t b ∧ b.requiredForkCash = t ∧
  (b.funded ↔ b.cash = t) ∧ (b.runoff ↔ b.cash < t) ∧
  (0 < t → b.cash = t - 1 → b.runoff)

theorem same_liabilities {b c : Book} {log : List (Nat × Book)}
    (valid : b.valid) (live : 0 < b.units) (under : b.runoff)
    (path : Path b log c) (same : c.units = b.units) :
    (∀ entry ∈ log, entry.1 = 0) ∧
    ∀ state ∈ b :: log.map Prod.snd, Reads b.units b.requiredCash state := by
  have start : AtTarget b.units b.requiredCash b :=
    ⟨rfl, runoff_carry_zero valid under, rfl, Nat.le_of_lt under⟩
  refine ⟨fun entry member => (path.fixed same entry member).1, ?_⟩
  intro state member
  have atTarget := every_prefix live start (path.projects live start same) state member
  exact ⟨atTarget, fork_read_at_target live atTarget, (threshold atTarget).1,
    (threshold atTarget).2, one_below atTarget⟩

#print axioms same_liabilities
#print axioms charge_all
#print axioms release_all

end Inv46Committed
