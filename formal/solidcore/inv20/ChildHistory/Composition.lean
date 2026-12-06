import Capital
import Reports

namespace ChildHistory

open Inv28.ObservationWrites (Storage project slots)
open ClosingRead (Auction NativeRead operands exposure quote)

def blankWords : Storage := fun _ => 0

def closeQuote (child : Child) (words : Storage) : Inv20.Quote :=
  quote child.config (project slots words)

theorem reports_append (child : Child) (s : Storage) (pre post : List (ReportCall child)) :
    reports child s (pre ++ post) =
      let a := reports child s pre
      let b := reports child a.1 post
      (b.1, a.2 ++ b.2) := by
  induction pre generalizing s with
  | nil => simp [reports]
  | cons a rest ih =>
    simp only [List.cons_append, reports, ih, List.append_assoc]

/-- The non-genesis native slot starts at zero and the only write stores its block time. -/
inductive NativeHistory (child : Child) where
  | unforked
  | forked (blockTime : Nat) (guard : Inv20.earliest child.parentFork ≤ blockTime)

def forkAt (native : NativeHistory child) (now : Nat) : Nat :=
  match native with
  | .unforked => 0
  | .forked time _ => if time ≤ now then time else 0

def read_native (native : NativeHistory child) (now : Nat) :
    NativeRead child.parentFork (forkAt native now) := by
  cases native with
  | unforked => exact .unforked
  | forked time guard =>
    by_cases h : time ≤ now
    · simpa only [forkAt, ite_eq_left h] using NativeRead.forked time guard
    · simpa only [forkAt, ite_eq_right h] using (NativeRead.unforked (parent := child.parentFork))

theorem close_native (native : NativeHistory child) : forkAt native child.close = 0 := by
  rcases ClosingRead.native_after_close _ _ (read_native native child.close) with zero | later
  · exact zero
  · change child.close < forkAt native child.close at later
    cases native with
    | unforked => exact False.elim (Nat.not_lt_zero _ later)
    | forked t _ =>
      by_cases h : t ≤ child.close <;> simp [forkAt, h] at later <;> omega

/-- Endpoints are pre-activation snapshots of the same prepared child.
    Report calls share its feed and run in execution order in each segment. -/
structure History (child : Child) where
  native : NativeHistory child
  readTime : Nat
  atClose : Capital
  atRead : Capital
  capitalBefore : CapitalHistory (ClosingRead.choiceDeadline child.parentFork) 0 Capital.fresh atClose
  capitalAfter : CapitalHistory (ClosingRead.choiceDeadline child.parentFork) child.close atClose atRead
  pre : List (ReportCall child)
  post : List (ReportCall child)
  late : ∀ a ∈ post, child.close ≤ a.now

theorem child_exposure (child : Child) (h : History child) (a : Auction)
    (parentForked : 0 < child.parentFork) :
    exposure a h.atRead.read = h.atClose.chosen + a.lots * a.lot := by
  obtain ⟨indexEq, _, readEq⟩ := child_capital h.capitalBefore h.capitalAfter parentForked
  obtain ⟨_, zero⟩ := capital_trace h.capitalBefore rfl
  rw [readEq]
  exact Inv20.closing_exposure _ _ _ _ _ (Nat.le_of_eq indexEq) zero

theorem child_close (child : Child) (h : History child) (a : Auction)
    (parentForked : 0 < child.parentFork) :
    let fork := forkAt h.native h.readTime
    let qClose := closeQuote child (reports child blankWords h.pre).1
    let qRead := closeQuote child (reports child blankWords (h.pre ++ h.post)).1
    qRead = qClose ∧ qClose.time < child.close ∧
    operands child.parentFork fork a h.atRead.read qRead =
      operands child.parentFork (forkAt h.native child.close) a h.atClose.read qClose ∧
    (Inv20.eligible child.close fork (exposure a h.atRead.read) a.inventory qRead ↔
      0 < qClose.time ∧ child.close ≤ qClose.time + Inv20.day ∧
        h.atClose.chosen + a.lots * a.lot ≤ qClose.cashLimit ∧ a.inventory ≤ qClose.repLimit) := by
  obtain ⟨beforeTrace, zero⟩ := capital_trace h.capitalBefore rfl
  obtain ⟨afterTrace, _⟩ := capital_trace h.capitalAfter zero
  let before := reports child blankWords h.pre
  let after := reports child before.1 h.post
  have auth : ∀ x ∈ before.2, x.authentic child.config := by
    intro x member
    obtain ⟨_, _, _, clock, _⟩ := (report_history child blankWords h.pre).2 x member
    exact clock
  have late : ∀ x ∈ after.2, child.close ≤ x.now := by
    intro x member
    obtain ⟨call, mem, time, _, _⟩ := (report_history child before.1 h.post).2 x member
    exact time ▸ h.late call mem
  have beforeWords : project slots before.1 =
      ClosingRead.canonical child.close child.config before.2 ClosingRead.blank :=
    (report_history child blankWords h.pre).1
  have afterWords : project slots (reports child blankWords (h.pre ++ h.post)).1 =
      ClosingRead.canonical child.close child.config (before.2 ++ after.2) ClosingRead.blank := by
    rw [(report_history child blankWords (h.pre ++ h.post)).1, reports_append]
    rfl
  have positive : 0 < child.close :=
    Nat.lt_of_le_of_lt (Nat.zero_le _) (ClosingRead.choices_closed _ parentForked)
  dsimp only [closeQuote]
  rw [close_native]
  have native := read_native h.native h.readTime
  change _ ∧ _ ∧ _ ∧ _
  rw [afterWords, show project slots (reports child blankWords h.pre).1 = _ from beforeWords]
  exact ⟨ClosingRead.quote_after_close _ _ _ _ late,
    ClosingRead.selected_at_close _ _ _ positive auth,
    ClosingRead.close_operands _ _ _ _ _ _ _ _ parentForked beforeTrace afterTrace native late,
    ClosingRead.live_eligibility _ _ _ _ _ _ _ _ parentForked beforeTrace afterTrace native auth late⟩

theorem post_close_no_attempts (child : Child) (s : Storage) (post : List (ReportCall child))
    (late : ∀ a ∈ post, child.close ≤ a.now) :
    (reports child s post).2 = [] ∧ project slots (reports child s post).1 = project slots s := by
  obtain ⟨canonical, clocks⟩ := report_history child s post
  have empty : (reports child s post).2 = [] := by
    cases h : (reports child s post).2 with
    | nil => rfl
    | cons x rest =>
      have mem : x ∈ (reports child s post).2 := h ▸ List.mem_cons_self
      obtain ⟨call, member, time, _, before⟩ := clocks x mem
      have := late call member
      omega
  exact ⟨empty, by simpa [empty, ClosingRead.canonical] using canonical⟩

end ChildHistory
