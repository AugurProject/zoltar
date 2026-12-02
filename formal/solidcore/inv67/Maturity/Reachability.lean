import Inv67

namespace Inv67.Maturity

open Inv66

-- The active account still tracks this question's units, supply and holdings
-- after reservation. Then its cash, weight and carry describe the residual
-- active book, while frozenCash describes the dedicated frozen claim.
structure State where
  account : Account
  nativeTime : Nat
  bookTime : Nat
  questionEnd : Nat
  minimumFinalAfter : Nat
  reporting : Bool
  deadline : Nat
  frozenCash : Option Nat

structure Clock where
  native : Nat
  book : Nat

def Clock.Valid (t : Clock) (s : State) : Prop :=
  s.nativeTime ≤ t.native ∧ s.bookTime ≤ t.book ∧ t.book ≤ t.native ∧
    t.book < 2 ^ 48

def mature (s : State) (t : Clock) : Bool :=
  decide (s.deadline ≠ 0 ∧ s.deadline < t.book ∧ s.minimumFinalAfter < t.book)

def advance (s : State) (t : Clock) : State :=
  { s with nativeTime := t.native, bookTime := t.book }

def mintOpen (s : State) (t : Clock) : Prop :=
  s.reporting = false ∧ t.native < s.questionEnd ∧ s.deadline = 0 ∧ s.frozenCash = none

-- _reserveClaim releases the entire question. The non-last funded branch
-- moves fractional release dust into active carry (and whole dust to escrow).
def reserve (s : State) : State :=
  let a := s.account
  let value := scaledValue a.question a.net a.weight
  let last := a.question = a.weight
  let paid := if last then a.cash else value / scale
  let (moved, next) := if last then (0, 0) else carry a.carry (value % scale)
  { s with
    account := { a with
      cash := a.cash - moved - paid
      escrow := a.escrow + moved
      weight := a.weight - a.question
      carry := next }
    frozenCash := some paid }

def checkpoint (s : State) (t : Clock) : State :=
  let elapsed := advance s t
  if s.frozenCash = none ∧ mature s t = true ∧ s.account.question ≠ 0
    then reserve elapsed else elapsed

-- cashForUnits with zero remainder. A positive full release takes all cash.
def frozenQuote (cash units burned : Nat) : Nat :=
  if burned = 0 then 0 else if burned = units then cash else
    scaledValue burned (cash * scale) units / scale

def burn (s : State) (shares : Nat) : Nat × State :=
  match s.frozenCash with
  | none =>
    let (paid, next) := afterBurn s.account shares
    (paid, { s with account := next })
  | some cash =>
    let a := s.account
    let units := redeemed a.question a.supply shares
    let paid := frozenQuote cash a.question units
    (paid, { s with
      account := { a with
        question := a.question - units
        supply := a.supply - shares
        held := a.held - shares }
      frozenCash := some (cash - paid) })

def State.quote (s : State) : Nat :=
  let s := checkpoint s ⟨s.nativeTime, s.bookTime⟩
  match s.frozenCash with
  | none => s.account.quote
  | some cash => frozenQuote cash s.account.question s.account.claim

def State.WellFormed (s : State) : Prop :=
  match s.frozenCash with
  | none => s.account.WellFormed
  | some cash => s.account.held ≤ s.account.supply ∧
      (s.account.supply = 0 → s.account.question = 0) ∧
      (s.account.question = 0 → cash = 0)

inductive Event where
  | purchase
  | completeSetBurn
  | checkpoint
  | report

-- Project successful operations of the operational, unforked source. Fees
-- accrue by zero units through these calls, resolutionFeeUnits is zero,
-- and each release from the active book is funded. The reporter's computed
-- settlement deadline is an input to the projection.
inductive Step : State → Event → Nat → Nat → State → Prop where
  | purchase (s : State) (t : Clock) (deposit : Nat)
      (clock : t.Valid s) (gate : mintOpen s t)
      (valid : s.account.WellFormed) (positive : 0 < deposit)
      (shares : 0 < (mintQuote deposit s.account.weight s.account.net
        s.account.question s.account.supply).1) :
      Step s .purchase deposit 0 { advance s t with account := afterMint s.account deposit }
  | completeSetBurn (s : State) (t : Clock) (shares : Nat)
      (clock : t.Valid s) (valid : s.WellFormed)
      (positive : 0 < shares) (owned : shares ≤ s.account.held) :
      Step s .completeSetBurn 0 (burn (checkpoint s t) shares).1
        (burn (checkpoint s t) shares).2
  | checkpoint (s : State) (t : Clock) (clock : t.Valid s) :
      Step s .checkpoint 0 0 (checkpoint s t)
  | report (s : State) (t : Clock) (deadline : Nat)
      (clock : t.Valid s) (ended : s.questionEnd ≤ t.native)
      (live : s.frozenCash = none) (pending : mature s t = false)
      (installable : deadline = 0 ∨ t.book ≤ deadline) (width : deadline < 2 ^ 48) :
      Step s .report 0 0 { advance s t with reporting := true, deadline := deadline }

inductive Reach : State → List Event → Nat → Nat → State → Prop where
  | nil (s : State) : Reach s [] 0 0 s
  | cons : Step a event d p b → Reach b rest ds ps z →
      Reach a (event :: rest) (d + ds) (p + ps) z

def State.Unscheduled (s : State) : Prop :=
  s.reporting = false ∧ s.deadline = 0 ∧ s.frozenCash = none

theorem checkpoint_unscheduled (s : State) (t : Clock) (start : s.Unscheduled) :
    checkpoint s t = advance s t := by
  simp [checkpoint, mature, start.2.1]

theorem Step.no_report {a b : State} {event : Event} {d p : Nat}
    (step : Step a event d p b) (noReport : .report ≠ event) (start : a.Unscheduled) :
    b.Unscheduled ∧ (Inv67.Step a.account d p b.account ∨
      (d = 0 ∧ p = 0 ∧ b.account = a.account)) := by
  cases step with
  | purchase _ _ _ _ valid positive shares =>
    exact ⟨start, Or.inl (.mint _ _ positive shares valid)⟩
  | completeSetBurn t shares _ valid positive owned =>
    rw [checkpoint_unscheduled a t start]
    have wf : a.account.WellFormed := by
      simpa [State.WellFormed, start.2.2] using valid
    refine ⟨?_, Or.inl ?_⟩
    · simpa [burn, advance, start.2.2, State.Unscheduled] using start
    · simpa [burn, advance, start.2.2] using Inv67.Step.redeem a.account shares positive owned wf
  | checkpoint t _ =>
    rw [checkpoint_unscheduled a t start]
    exact ⟨start, Or.inr ⟨rfl, rfl, rfl⟩⟩
  | report => exact (noReport rfl).elim

-- In a deposits-funded round trip the actor may also burn and checkpoint.
-- No reporting action is included. Time may advance past the question end.
theorem Reach.activeRun {a z : State} {events : List Event} {d p : Nat}
    (run : Reach a events d p z) (noReport : .report ∉ events)
    (start : a.Unscheduled) (terminal : z.account.WellFormed) :
    z.Unscheduled ∧ Inv67.Run a.account d p z.account := by
  induction run with
  | nil => exact ⟨start, .nil _ terminal⟩
  | @cons a event d p b rest ds ps z step tail ih =>
    simp only [List.mem_cons, not_or] at noReport
    obtain ⟨next, arithmetic | ⟨rfl, rfl, unchanged⟩⟩ := step.no_report noReport.1 start
    · obtain ⟨finish, projected⟩ := ih noReport.2 next terminal
      exact ⟨finish, .cons arithmetic projected⟩
    · simpa [Nat.zero_add, unchanged] using ih noReport.2 next terminal

theorem deposits_funded_allowance {a z : State} {events : List Event} {d p allowance : Nat}
    (run : Reach a events d p z) (noReport : .report ∉ events)
    (start : a.Unscheduled) (terminal : z.account.WellFormed)
    (count : Bool) (shared : count = false → a.account.shared)
    (budget : a.account.potential count ≤ allowance * scale) :
    p + z.quote ≤ d + allowance := by
  obtain ⟨finish, projected⟩ := run.activeRun noReport start terminal
  simpa [State.quote, checkpoint_unscheduled _ _ finish, advance, finish.2.2] using
    finite_redemption_bound projected count shared budget

theorem Step.report_closes_mint {a b : State} {d p : Nat}
    (step : Step a .report d p b) (t : Clock) :
    ¬ mintOpen b t := by
  cases step
  simp [mintOpen]

theorem scheduled_mint_closed (s : State) (t : Clock) (scheduled : s.deadline ≠ 0) :
    ¬ mintOpen s t := fun gate => scheduled gate.2.2.1

theorem checkpoint_at_deadline (s : State) (t : Clock) (atDeadline : t.book = s.deadline) :
    checkpoint s t = advance s t := by
  simp [checkpoint, mature, atDeadline]

theorem checkpoint_after_deadline (s : State) (t : Clock)
    (live : s.frozenCash = none) (scheduled : s.deadline ≠ 0)
    (elapsed : s.deadline < t.book) (floorElapsed : s.minimumFinalAfter < t.book)
    (units : s.account.question ≠ 0) :
    checkpoint s t = reserve (advance s t) := by
  simp [checkpoint, mature, live, scheduled, elapsed, floorElapsed, units]

#print axioms Reach.activeRun
#print axioms deposits_funded_allowance
#print axioms Step.report_closes_mint
#print axioms scheduled_mint_closed
#print axioms checkpoint_at_deadline
#print axioms checkpoint_after_deadline

end Inv67.Maturity
