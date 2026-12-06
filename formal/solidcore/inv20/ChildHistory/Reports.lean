import ClosingRead
import RecoveryTrace

namespace ChildHistory

open Inv29.RecoveryTrace
open Inv28.ObservationWrites renaming replay → replayWrites, window → writeWindow
open Inv28.ObservationWrites hiding replay window
open ClosingRead (Attempt FeedConfig)

structure Child where
  pool : Nat
  universeId : Nat
  parentFork : Nat
  feed : Nat
  challenge : Nat
  minimum : Nat
  chainId : Nat

def Child.close (child : Child) : Nat := Inv20.deadline child.parentFork

def Child.config (child : Child) : FeedConfig :=
  ⟨child.challenge, child.minimum, child.chainId == 11155111⟩

/-- External reads and the already recorded upstream settlement for this feed. -/
structure ReportCall (child : Child) where
  candidate : Candidate
  game : Game
  outcome : Inv29.Outcome
  batchRuns : Nat
  entry : Entry
  kept : Bool
  now : Nat
  fork : Nat
  started : Bool
  fee : Nat
  processing : Bool
  economic : Bool
  repBudget : Bool
  liquidationPositive : Bool
  hasBatch : Bool
  settlementGuard : game.reportedAt + child.challenge ≤ game.settledAt

def frame (s : Storage) (a : ReportCall child) : Frame :=
  ⟨a.candidate, a.game, s, a.outcome, a.batchRuns, child.challenge, child.chainId, child.minimum⟩

def reads (a : ReportCall child) : Reads :=
  ⟨a.now, a.fee, a.processing, (a.fork == 0) && a.started && decide (a.now < child.close),
    a.economic, a.repBudget, a.liquidationPositive, a.hasBatch,
    a.game.amount2 * Inv20.pricePrecision / a.game.amount1⟩

def attempt (a : ReportCall child) : Attempt :=
  ⟨a.now, a.fork, a.game.reportedAt, a.game.settledAt, a.game.amount1, a.game.amount2, true⟩

def consumer : Inv29.RecoveryTrace.Event → Option Inv28.ObservationWrites.Event
  | .consumer event => some event
  | _ => none

theorem terminal_writes (f : Frame) (outcome : Inv29.Outcome)
    (tail : List Inv28.ObservationWrites.Event) :
    (terminalTrace f outcome tail).filterMap consumer = tail := by
  induction tail with
  | nil => rfl
  | cons a rest ih =>
    change a :: (rest.map Inv29.RecoveryTrace.Event.consumer ++ [Inv29.RecoveryTrace.Event.lock false]).filterMap consumer =
      a :: rest
    exact congrArg (a :: ·) ih

theorem accepted_gate (a : ReportCall child) (s : Storage)
    (accepted : reason (frame s a) (reads a) = .accepted) :
    Inv20.reportingOpen child.close a.now a.fork true false ∧
      ((attempt a).event child.config).2.2.accepted a.now := by
  classical
  have opened : (reads a).reportingOpen = true := by
    cases opened : (reads a).reportingOpen with
    | true => rfl
    | false =>
      simp [reason, Inv29.validate, context, opened] at accepted
  have gate : Inv20.reportingOpen child.close a.now a.fork a.started false := by
    simpa [reads, Inv20.reportingOpen, and_assoc] using opened
  have fresh := Inv29.accepted_validation_is_fresh accepted
  have slack : sourceSlack child.chainId =
      (if child.config.sepolia then sepoliaValidity else ordinaryValidity) := by
    by_cases sep : child.chainId = 11155111 <;> simp [sourceSlack, Child.config, sep] <;> rfl
  have freshNat := of_decide_eq_true fresh
  refine ⟨⟨gate.1, Or.inr ⟨rfl, ?_⟩⟩, ?_⟩
  · rcases gate.2 with impossible | ⟨_, before⟩
    · contradiction
    · exact before
  · simpa [attempt, Attempt.event, Inv20.Completion.accepted, Inv20.Completion.quote,
      Inv20.observationTime, Inv29.observation, projectState, config, Inv29.window, frame,
      ClosingRead.window, Child.config, slack] using! freshNat

theorem committed_clock (a : ReportCall child) (s : Storage) (events)
    (success : execute (frame s a) (reads a) a.entry a.kept = .committed events) :
    (attempt a).authentic child.config := by
  refine ⟨a.settlementGuard, ?_⟩
  have clock := (committed_entry _ _ _ _ _ success).2.2.2.2.2
  cases h : a.entry <;> simp [h, entryClock, frame, reads] at clock <;>
    first | exact clock | exact Nat.le_of_eq clock.symm

/-- Local commitment applies the actual INV-29 consumer events to the same storage
    that INV-28 read. Only an accepted committed result enters ClosingRead's history. -/
def reportStep (a : ReportCall child) (s : Storage) : Storage × List Attempt :=
  match execute (frame s a) (reads a) a.entry a.kept with
  | .committed events =>
      (replayWrites s (events.filterMap consumer),
        if reason (frame s a) (reads a) = .accepted then [attempt a] else [])
  | _ => (s, [])

theorem report_step (a : ReportCall child) (s : Storage) :
    project slots (reportStep a s).1 =
      ClosingRead.canonical child.close child.config (reportStep a s).2 (project slots s) ∧
    ∀ x ∈ (reportStep a s).2, x.now = a.now ∧ x.authentic child.config ∧ x.now < child.close := by
  classical
  cases run : execute (frame s a) (reads a) a.entry a.kept with
  | reverted | deferred => simp [reportStep, run, ClosingRead.canonical]
  | committed events =>
    by_cases accept : reason (frame s a) (reads a) = .accepted
    · obtain ⟨tail, success, eq⟩ := accepted_tail _ _ _ _ accept _ run
      have canonical := congrArg Inv28.Completion.canonical
        (accepted_correspondence s _ _ _ rfl tail success)
      have window : writeWindow (input (frame s a) (reads a) a.entry) =
          ClosingRead.window child.config := by
        rw [configured_window]
        by_cases sep : child.chainId = 11155111 <;>
          simp [Inv29.window, config, frame, sourceSlack, ClosingRead.window, Child.config, sep] <;> rfl
      have gate : Inv20.reportingOpen child.close (attempt a).now (attempt a).nativeFork true false ∧
          ((attempt a).event child.config).2.2.accepted (attempt a).now := accepted_gate a s accept
      refine ⟨?_, ?_⟩
      · simp only [reportStep, run, accept, ite_eq_left, eq, terminal_writes, ClosingRead.canonical,
          List.foldl_cons, List.foldl_nil, ClosingRead.canonicalStep]
        rw [ite_eq_left gate]
        rw [window] at canonical
        exact canonical
      · have before : a.now < child.close := by
          rcases gate.1.2 with impossible | ⟨_, before⟩
          · contradiction
          · exact before
        simp only [reportStep, run, accept, ite_eq_left, List.mem_singleton]
        rintro x rfl
        exact ⟨rfl, committed_clock a s events run, before⟩
    · have unchanged : replayWrites s (events.filterMap consumer) = s := by
        simp only [execute, ite_eq_right accept] at run
        split at run
        · contradiction
        split at run
        · cases he : a.entry <;> simp [he] at run
        have eq := (LocalResult.committed.inj run).symm
        rw [eq, terminal_writes]
        split <;> rfl
      simp [reportStep, run, accept, unchanged, ClosingRead.canonical]

def reports (child : Child) (s : Storage) :
    List (ReportCall child) → Storage × List Attempt
  | [] => (s, [])
  | a :: rest =>
    let step := reportStep a s
    let tail := reports child step.1 rest
    (tail.1, step.2 ++ tail.2)

theorem report_history (child : Child) (s : Storage) (calls : List (ReportCall child)) :
    project slots (reports child s calls).1 =
      ClosingRead.canonical child.close child.config (reports child s calls).2 (project slots s) ∧
    ∀ x ∈ (reports child s calls).2, ∃ a ∈ calls, x.now = a.now ∧ x.authentic child.config ∧ x.now < child.close := by
  induction calls generalizing s with
  | nil => simp [reports, ClosingRead.canonical]
  | cons a rest ih =>
    obtain ⟨frameEq, time⟩ := report_step a s
    obtain ⟨tailEq, clocks⟩ := ih (reportStep a s).1
    refine ⟨?_, ?_⟩
    · simp only [reports, ClosingRead.canonical, List.foldl_append]
      rw [tailEq, frameEq]
      rfl
    · intro x member
      rcases List.mem_append.mp member with here | later
      · exact ⟨a, List.mem_cons_self, time x here⟩
      · obtain ⟨call, mem, facts⟩ := clocks x later
        exact ⟨call, List.mem_cons_of_mem _ mem, facts⟩

end ChildHistory
