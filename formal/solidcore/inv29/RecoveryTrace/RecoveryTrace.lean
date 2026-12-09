import Inv29
import RecoverySource

namespace Inv29.RecoveryTrace
open Inv28.ObservationWrites renaming window → writeWindow, replay → replayWrites
open Inv28.ObservationWrites hiding window replay

structure Candidate where
  id : Nat
  oracle : Nat
  escrow : Nat
  sponsor : Nat
  ceiling : Nat

structure Game where
  amount1 : Nat
  amount2 : Nat
  reportedAt : Nat
  settledAt : Nat
  numReports : Nat

structure Callback where
  oracle : Nat
  escrow : Nat
  id : Nat
  amount1 : Nat
  amount2 : Nat
  deriving DecidableEq

def payload (c : Candidate) (g : Game) : Callback :=
  ⟨c.oracle, c.escrow, c.id, g.amount1, g.amount2⟩

inductive Entry where
  | callback (call : Callback)
  | recovery (id : Nat)
  | latest (pointer : Nat)

def authenticated (c : Candidate) (g : Game) : Entry → Bool
  | .callback call => decide (call = payload c g)
  | .recovery id | .latest id => decide (id = c.id)

structure Frame where
  candidate : Candidate
  game : Game
  storage : Storage
  outcome : Outcome
  batchRuns : Nat
  challenge : Nat
  chainId : Nat
  minimum : Nat
  /-- The feed's immutable dispute uncertainty, passed to the capital ledger. -/
  uncertainty : Nat

structure Reads where
  now : Nat
  fee : Nat
  processing : Bool
  reportingOpen : Bool
  economic : Bool
  repBudget : Bool
  liquidationPositive : Bool
  hasBatch : Bool
  price : Nat

def config (f : Frame) : Config := ⟨f.challenge, sourceSlack f.chainId⟩

def projectState (f : Frame) : State :=
  ⟨f.game.reportedAt, f.game.settledAt, f.outcome, f.storage slots.timestamp, f.batchRuns⟩

def context (f : Frame) (r : Reads) : Context :=
  ⟨r.now, r.reportingOpen, decide (f.game.numReports = 2 ^ 24 - 1),
    decide (f.game.numReports ≠ 0) && r.economic, r.repBudget, r.liquidationPositive,
    decide (f.storage slots.price ≠ 0), r.hasBatch, decide (f.candidate.ceiling < r.fee),
    r.processing⟩

def original (f : Frame) : Nat := f.game.reportedAt + f.challenge

def input (f : Frame) (r : Reads) (e : Entry) : Input :=
  { route := match e with
      | .callback call => .callback call.escrow
      | _ => .recovery f.game.settledAt
    reportId := f.candidate.id
    escrow := f.candidate.escrow
    sponsor := f.candidate.sponsor
    outcome := 0
    processing := r.processing
    amount1 := f.game.amount1
    amount2 := f.game.amount2
    minimum := f.minimum
    settlementTime := f.challenge
    chainId := f.chainId
    baseFee := r.fee
    ceiling := f.candidate.ceiling
    uncertainty := f.uncertainty
    validated := some (original f, r.price) }

def reason (f : Frame) (r : Reads) : Reason := validate (config f) (projectState f) (context f r)

def authority (f : Frame) (r : Reads) : Bool :=
  batchAuthority (config f) (projectState f) (context f r) (reason f r)

/-- The callback runs in the settlement block. A canonical recovery reads a marker
written in that block or an earlier block on the same chain. -/
def entryClock (f : Frame) (r : Reads) : Entry → Prop
  | .callback _ => r.now = f.game.settledAt
  | .recovery _ | .latest _ => f.game.settledAt ≤ r.now

instance (f : Frame) (r : Reads) (e : Entry) : Decidable (entryClock f r e) := by
  cases e <;> unfold entryClock <;> infer_instance

def entryReady (f : Frame) (r : Reads) (e : Entry) : Prop :=
  authenticated f.candidate f.game e = true ∧ f.candidate.escrow ≠ 0 ∧
  f.game.settledAt ≠ 0 ∧ f.outcome = .pending ∧ r.processing = false ∧ entryClock f r e

instance (f : Frame) (r : Reads) (e : Entry) : Decidable (entryReady f r e) := by
  unfold entryReady
  infer_instance

inductive Event where
  | lock (active : Bool)
  | terminal (id : Nat) (outcome : Outcome)
  | clearIfLatest (id : Nat)
  | consumer (event : Inv28.ObservationWrites.Event)
  deriving DecidableEq

inductive LocalResult where
  | reverted
  | deferred
  | committed (events : List Event)
  deriving DecidableEq

def terminalTrace (f : Frame) (outcome : Outcome)
    (tail : List Inv28.ObservationWrites.Event) : List Event :=
  [.lock true, .terminal f.candidate.id outcome, .clearIfLatest f.candidate.id] ++
    tail.map .consumer ++ [.lock false]

/-- A false kept flag represents rollback of the entire local projection. -/
def execute (f : Frame) (r : Reads) (e : Entry) (kept : Bool) : LocalResult :=
  if !kept ∨ ¬ entryReady f r e then .reverted
  else if authority f r && decide (f.candidate.ceiling < r.fee) then
    match e with
    | .callback _ => .deferred
    | _ => .reverted
  else if reason f r = .accepted then
    match runAccepted f.storage (input f r e) with
    | some tail => .committed (terminalTrace f .accepted tail)
    | none => .reverted
  else
    let tail := if authority f r then [.operations f.candidate.id f.candidate.sponsor] else []
    .committed (terminalTrace f .rejected tail)

theorem configured_window (f : Frame) (r : Reads) (e : Entry) :
    writeWindow (input f r e) = window (config f) := sourceWindow _

def savedSettlement (f : Frame) (now : Nat) : Frame :=
  { f with game := { f.game with settledAt := now } }

def settlementEligible (f : Frame) (now : Nat) : Prop :=
  f.game.settledAt = 0 ∧ f.game.reportedAt ≠ 0 ∧ original f ≤ now

instance (f : Frame) (now : Nat) : Decidable (settlementEligible f now) := by
  unfold settlementEligible
  infer_instance

theorem upstream_pending (f : Frame) (now : Nat)
    (pending : f.outcome = .pending) (unsettled : f.game.settledAt = 0)
    (reported : f.game.reportedAt ≠ 0) (eligible : original f ≤ now) :
    let saved := savedSettlement f now
    step (config f) (projectState f) (.settle now) = projectState saved ∧
      saved.game.settledAt ≠ 0 ∧ saved.outcome = .pending := by
  have positive : now ≠ 0 := by unfold original at eligible; omega
  have allowed : (projectState f).settledAt = 0 ∧ (projectState f).reportedAt ≠ 0 ∧
      observation (config f) (projectState f) ≤ now := ⟨unsettled, reported, eligible⟩
  exact ⟨by rw [step, ite_eq_left allowed]; rfl, positive, pending⟩

theorem stored_operands (f : Frame) (r : Reads) (e : Entry)
    (auth : authenticated f.candidate f.game e = true) :
    (input f r e).amount1 = f.game.amount1 ∧ (input f r e).amount2 = f.game.amount2 ∧
    (input f r e).validated = some (original f, r.price) ∧
    (match e with
      | .callback call => call = payload f.candidate f.game
      | .recovery id | .latest id => id = f.candidate.id) := by
  cases e <;> simpa [authenticated, input] using auth

theorem above_cap (f : Frame) (r : Reads) (e : Entry)
    (ready : entryReady f r e) (allowed : authority f r = true)
    (fee : f.candidate.ceiling < r.fee) :
    execute f r e true = (match e with | .callback _ => .deferred | _ => .reverted) ∧
    complete (config f) (projectState f) (context f r) = projectState f := by
  refine ⟨by cases e <;> simp [execute, ready, allowed, fee], ?_⟩
  exact deferred_callback (cfg := config f) (s := projectState f) (ctx := context f r)
    allowed (by simp [context, fee])

theorem before_consumers (f : Frame) (r : Reads) (e : Entry) (kept : Bool)
    (events : List Event) (run : execute f r e kept = .committed events) :
    ∃ outcome tail, outcome ≠ .pending ∧ events = terminalTrace f outcome tail := by
  unfold execute at run
  split at run
  · contradiction
  split at run
  · cases e <;> contradiction
  split at run
  · split at run
    · exact ⟨.accepted, _, by decide, (LocalResult.committed.inj run).symm⟩
    · contradiction
  · exact ⟨.rejected, _, by decide, (LocalResult.committed.inj run).symm⟩

theorem no_second_completion (f : Frame) (r : Reads) (e : Entry) (kept : Bool)
    (terminal : f.outcome ≠ .pending) :
    execute f r e kept = .reverted := by
  simp [execute, entryReady, terminal]

theorem at_or_after_expiry (f : Frame) (r : Reads) (e : Entry) (kept : Bool)
    (expired : original f + window (config f) ≤ r.now) :
    ∀ tail, execute f r e kept ≠ .committed (terminalTrace f .accepted tail) := by
  have invalid : reason f r ≠ .accepted := by
    intro accepted
    have fresh := (of_decide_eq_true (accepted_validation_is_fresh accepted)).2
    exact (Nat.not_lt_of_ge expired) fresh
  intro tail
  simp only [execute, ite_eq_right invalid]
  split
  · simp
  split
  · cases e <;> simp
  simp [terminalTrace]

theorem accepted_expiry (f : Frame) (r : Reads) (e : Entry)
    (accepted : reason f r = .accepted)
    (tail : List Inv28.ObservationWrites.Event)
    (success : runAccepted f.storage (input f r e) = some tail) :
    r.now < original f + window (config f) ∧
    ((f.storage slots.timestamp = original f ∧
      replayWrites f.storage tail = f.storage ∧
      expiry (replayWrites f.storage tail) (input f r e) = expiry f.storage (input f r e)) ∨
    (expiry (replayWrites f.storage tail) (input f r e) =
        some (original f + window (config f)) ∧
      ∃ writes, tail = writes ++
        [.checkpoint r.price (original f + window (config f))
          (replayWrites f.storage writes slots.epoch) f.uncertainty,
        .operations f.candidate.id f.candidate.sponsor])) := by
  have valid := (of_decide_eq_true (accepted_validation_is_fresh accepted)).2
  refine ⟨valid, ?_⟩
  have checked : (input f r e).validated = some (original f, r.price) := rfl
  rcases Nat.lt_trichotomy (f.storage slots.timestamp) (original f) with newer | equal | older
  · have deadline := newer_expiry _ _ _ _ checked newer tail success
    obtain ⟨writes, trace, _⟩ := checkpoint_prestate _ _ _ _ checked newer tail success
    rw [configured_window] at deadline trace
    exact Or.inr ⟨deadline, writes, trace⟩
  · exact Or.inl ⟨equal, (equal_time_frame _ _ _ _ checked equal tail success).2⟩
  · simp [runAccepted, checked, older] at success


def committedFrame (f : Frame) (r : Reads) (outcome : Outcome)
    (tail : List Inv28.ObservationWrites.Event) : Frame :=
  { f with
    outcome := outcome
    storage := replayWrites f.storage tail
    batchRuns := if (operationsOf tail).isSome && r.hasBatch then f.batchRuns + 1
      else f.batchRuns }

theorem committed_projection (f : Frame) (r : Reads) (e : Entry) (kept : Bool)
    (events : List Event) (run : execute f r e kept = .committed events) :
    ∃ outcome tail, outcome ≠ .pending ∧ events = terminalTrace f outcome tail ∧
      projectState (committedFrame f r outcome tail) =
        complete (config f) (projectState f) (context f r) := by
  unfold execute at run
  split at run
  · contradiction
  rename_i entry
  have ready := (not_or.mp entry).2
  have route : entryReady f r e := Decidable.byContradiction ready
  obtain ⟨_, _, settled, pending, unlocked, _⟩ := route
  have guard : ¬ ((projectState f).outcome ≠ .pending ∨
      (context f r).processing = true ∨ (projectState f).settledAt = 0) := by
    simp [projectState, context, settled, pending, unlocked]
  split at run
  · cases e <;> contradiction
  rename_i fee
  have noDefer : ¬ ((authority f r && (context f r).aboveFeeCeiling) = true) := fee
  have reasonEq : reason f r = validate (config f) (projectState f) (context f r) := rfl
  have authorityEq : authority f r =
      batchAuthority (config f) (projectState f) (context f r) (reason f r) := rfl
  split at run
  · rename_i accepted
    have allowed : authority f r = true := by simp [authorityEq, batchAuthority, accepted]
    split at run
    · rename_i tail success
      refine ⟨.accepted, tail, by decide, (LocalResult.committed.inj run).symm, ?_⟩
      simp only [complete, ite_eq_right guard, ← reasonEq, ← authorityEq, ite_eq_right noDefer]
      have valid : (input f r e).validated = some (original f, r.price) := rfl
      rcases Nat.lt_trichotomy (f.storage slots.timestamp) (original f) with newer | equal | older
      · obtain ⟨_, trace⟩ := newer_write_trace _ _ _ _ valid newer tail success
        have order : (projectState f).canonicalAt < observation (config f) (projectState f) := newer
        simp only [accepted, true_and, order, ite_true]
        simp [allowed, trace, committedFrame, projectState,
          replayWrites, applyEvent, slots, operationsOf, context, original, observation, config]
      · obtain ⟨trace, _, _⟩ := equal_time_frame _ _ _ _ valid equal tail success
        have order : ¬ (projectState f).canonicalAt < observation (config f) (projectState f) :=
          Nat.not_lt_of_ge (Nat.le_of_eq equal.symm)
        simp only [accepted, true_and, order, ite_true, ite_false]
        simp [allowed, committedFrame, projectState, trace, replayWrites,
          applyEvent, operationsOf, context]
      · simp [runAccepted, valid, older] at success
    · contradiction
  · rename_i rejected
    refine ⟨.rejected, _, by decide, (LocalResult.committed.inj run).symm, ?_⟩
    simp only [complete, ite_eq_right guard, ← reasonEq, ← authorityEq, ite_eq_right noDefer]
    cases allowed : authority f r <;>
      simp [rejected, committedFrame, projectState, replayWrites, applyEvent,
        operationsOf, context]

def completionTransition (f : Frame) (r : Reads) (e : Entry) (innerKept : Bool) :
    State × LocalResult :=
  match execute f r e innerKept with
  | .committed events => (complete (config f) (projectState f) (context f r), .committed events)
  | .deferred => (projectState f, .deferred)
  | .reverted => (projectState f, .reverted)

/-- A kept outer call saves the oracle marker before the same-block callback.
The low-level callback result affects the local projection only. -/
def settlementTransition (f : Frame) (r : Reads) (outerKept innerKept : Bool) :
    State × LocalResult :=
  if outerKept = true ∧ settlementEligible f r.now then
    let saved := savedSettlement f r.now
    completionTransition saved r (.callback (payload saved.candidate saved.game)) innerKept
  else (projectState f, .reverted)

theorem callback_uses_settlement_clock (f : Frame) (r : Reads) (call : Callback)
    (ready : entryReady f r (.callback call)) :
    r.now = f.game.settledAt :=
  ready.2.2.2.2.2

theorem recovery_uses_monotone_clock (f : Frame) (r : Reads) (id : Nat) :
    (entryReady f r (.recovery id) ∨ entryReady f r (.latest id)) →
      f.game.settledAt ≤ r.now := by
  intro ready
  rcases ready with h | h <;> exact h.2.2.2.2.2

theorem inner_revert_keeps_settlement (f : Frame) (r : Reads)
    (eligible : settlementEligible f r.now) :
    settlementTransition f r true false = (projectState (savedSettlement f r.now), .reverted) := by
  simp [settlementTransition, eligible, completionTransition, execute]

theorem outer_revert_restores_both (f : Frame) (r : Reads) (innerKept : Bool) :
    settlementTransition f r false innerKept = (projectState f, .reverted) := by
  simp [settlementTransition]

theorem kept_settlement_clocks (f : Frame) (r : Reads) (innerKept : Bool)
    (eligible : settlementEligible f r.now) :
    (settlementTransition f r true innerKept).1.reportedAt = f.game.reportedAt ∧
    (settlementTransition f r true innerKept).1.settledAt = r.now := by
  simp only [settlementTransition, true_and, ite_eq_left eligible, completionTransition]
  split
  · rename_i events success
    obtain ⟨_, _, _, _, projection⟩ := committed_projection _ _ _ _ events success
    simp only [← projection]
    exact ⟨rfl, rfl⟩
  · exact ⟨rfl, rfl⟩
  · exact ⟨rfl, rfl⟩

theorem settlement_callback_at_expiry (f : Frame) (r : Reads) (innerKept : Bool)
    (deadline : r.now = original f + window (config f)) :
    ∀ tail, (settlementTransition f r true innerKept).2 ≠
      .committed (terminalTrace (savedSettlement f r.now) .accepted tail) := by
  intro tail
  by_cases eligible : settlementEligible f r.now
  · simp only [settlementTransition, true_and, ite_eq_left eligible]
    have expired : original (savedSettlement f r.now) + window (config (savedSettlement f r.now)) ≤ r.now :=
      Nat.le_of_eq deadline.symm
    let saved := savedSettlement f r.now
    let callback := Entry.callback (payload saved.candidate saved.game)
    have denied := at_or_after_expiry saved r callback innerKept expired tail
    change (completionTransition saved r callback innerKept).2 ≠ _
    cases result : execute saved r callback innerKept with
    | committed events => simpa [completionTransition, result] using denied
    | deferred => simp [completionTransition, result]
    | reverted => simp [completionTransition, result]
  · simp [settlementTransition, eligible]

theorem terminal_suffix (f : Frame) (r : Reads) (e : Entry) (kept : Bool)
    (events : List Event) (success : execute f r e kept = .committed events)
    (actions : List Action) :
    ∃ outcome, outcome ≠ .pending ∧
      (run (config f) (complete (config f) (projectState f) (context f r)) actions).outcome =
        outcome ∧
      (run (config f) (complete (config f) (projectState f) (context f r)) actions).batchRuns =
        (complete (config f) (projectState f) (context f r)).batchRuns := by
  obtain ⟨outcome, tail, terminal, _, projection⟩ := committed_projection f r e kept events success
  rw [← projection]
  exact ⟨outcome, terminal, terminal_is_absorbing (cfg := config f) (actions := actions) terminal⟩

theorem delayed_saved_clock (f : Frame) (r : Reads) (actions : List Action)
    (settled : f.game.settledAt ≠ 0) (later : f.game.settledAt ≤ r.now)
    (expired : original f + window (config f) ≤ f.game.settledAt)
    (pending : (run (config f) (projectState f) actions).outcome = .pending) :
    let resumed := run (config f) (projectState f) actions
    resumed.reportedAt = f.game.reportedAt ∧ resumed.settledAt = f.game.settledAt ∧
      (step (config f) resumed (.recovery (context f r))).outcome ≠ .accepted := by
  have clocks := settled_clock_frozen (cfg := config f) (s := projectState f) (actions := actions) settled
  have stale : fresh (config f) (observation (config f) (projectState f)) f.game.settledAt = false := by
    simp only [fresh, decide_eq_false_iff_not]
    exact fun valid => Nat.not_lt_of_ge expired valid.2
  exact ⟨clocks.1, clocks.2, expired_after_settlement_cannot_be_accepted settled later stale pending⟩


theorem accepted_tail (f : Frame) (r : Reads) (e : Entry) (kept : Bool)
    (accepted : reason f r = .accepted) (events : List Event)
    (success : execute f r e kept = .committed events) :
    ∃ tail, runAccepted f.storage (input f r e) = some tail ∧
      events = terminalTrace f .accepted tail := by
  simp only [execute, ite_eq_left accepted] at success
  split at success
  · contradiction
  split at success
  · cases e <;> contradiction
  split at success
  · rename_i tail run
    exact ⟨tail, run, (LocalResult.committed.inj success).symm⟩
  · contradiction

private theorem run_append (cfg : Config) (s : State) (before after : List Action) :
    run cfg s (before ++ after) = run cfg (run cfg s before) after := by
  induction before generalizing s with
  | nil => rfl
  | cons action rest ih => exact ih (step cfg s action)

theorem single_committed_batch (f : Frame) (r : Reads) (e : Entry) (kept : Bool)
    (events : List Event) (success : execute f r e kept = .committed events)
    (reportedAt canonicalAt : Nat) (prior suffix : List Action)
    (history : projectState f = run (config f) (requested reportedAt canonicalAt) prior) :
    (run (config f) (complete (config f) (projectState f) (context f r)) suffix).batchRuns ≤ 1 := by
  obtain ⟨_, _, _, terminalCount⟩ := terminal_suffix f r e kept events success suffix
  have bound := single_local_batch (config f) reportedAt canonicalAt
    (prior ++ [.recovery (context f r)])
  rw [run_append, ← history] at bound
  rw [terminalCount]
  exact bound


theorem committed_entry (f : Frame) (r : Reads) (e : Entry) (kept : Bool)
    (events : List Event) (success : execute f r e kept = .committed events) :
    entryReady f r e := by
  apply Decidable.byContradiction
  intro blocked
  simp [execute, blocked] at success

theorem recovery_after_settlement_at_expiry (f resumed : Frame) (settlement recovery : Reads)
    (innerKept : Bool) (eligible : settlementEligible f settlement.now)
    (deadline : settlement.now = original f + window (config f))
    (between : List Action)
    (history : projectState resumed =
      run (config f) (settlementTransition f settlement true innerKept).1 between)
    (sameConfig : config resumed = config f)
    (id : Nat) (e : Entry) (route : e = .recovery id ∨ e = .latest id) :
    ∀ tail, execute resumed recovery e true ≠ .committed (terminalTrace resumed .accepted tail) := by
  intro tail success
  have ready := committed_entry _ _ _ _ _ success
  have later := recovery_uses_monotone_clock resumed recovery id (by
    rcases route with rfl | rfl
    · exact Or.inl ready
    · exact Or.inr ready)
  have saved := kept_settlement_clocks f settlement innerKept eligible
  have nonzero : settlement.now ≠ 0 := by
    rcases eligible with ⟨_, reported, time⟩
    unfold original at time
    omega
  have clocks := settled_clock_frozen (cfg := config f)
    (s := (settlementTransition f settlement true innerKept).1) (actions := between)
    (by rw [saved.2]; exact nonzero)
  rw [← history] at clocks
  have reported : resumed.game.reportedAt = f.game.reportedAt := clocks.1.trans saved.1
  have settled : resumed.game.settledAt = settlement.now := clocks.2.trans saved.2
  have challenge : resumed.challenge = f.challenge := congrArg Config.challenge sameConfig
  have sameOriginal : original resumed = original f := by
    simp only [original, reported, challenge]
  have expired : original resumed + window (config resumed) ≤ recovery.now := by
    rw [sameOriginal, sameConfig, ← deadline, ← settled]
    exact later
  exact at_or_after_expiry resumed recovery e true expired tail success

theorem kept_settlement_recovery_single_batch (f resumed : Frame) (settlement recovery : Reads)
    (eligible : settlementEligible f settlement.now) (pending : f.outcome = .pending)
    (reportedAt canonicalAt : Nat) (prior between suffix : List Action)
    (history : projectState f = run (config f) (requested reportedAt canonicalAt) prior)
    (resumedHistory : projectState resumed =
      run (config f) (settlementTransition f settlement true false).1 between)
    (sameConfig : config resumed = config f)
    (id : Nat) :
    (run (config resumed) (completionTransition resumed recovery (.recovery id) true).1 suffix).batchRuns ≤ 1 := by
  rw [inner_revert_keeps_settlement f settlement eligible] at resumedHistory
  have upstream := upstream_pending f settlement.now pending eligible.1 eligible.2.1 eligible.2.2
  have reachable : projectState resumed =
      run (config resumed) (requested reportedAt canonicalAt) (prior ++ .settle settlement.now :: between) := by
    rw [sameConfig, run_append, ← history, resumedHistory, run, upstream.1]
  have unchangedBound := single_local_batch (config resumed) reportedAt canonicalAt
    ((prior ++ .settle settlement.now :: between) ++ suffix)
  rw [run_append, ← reachable] at unchangedBound
  cases result : execute resumed recovery (.recovery id) true with
  | reverted => simpa [completionTransition, result] using unchangedBound
  | deferred => simpa [completionTransition, result] using unchangedBound
  | committed events =>
    simp only [completionTransition, result]
    exact single_committed_batch resumed recovery (.recovery id) true events result
      reportedAt canonicalAt (prior ++ .settle settlement.now :: between) suffix reachable

theorem rejected_expiry (f : Frame) (r : Reads) (e : Entry) (kept : Bool)
    (events : List Event) (success : execute f r e kept = .committed events)
    (rejected : reason f r ≠ .accepted) :
    ∃ tail, events = terminalTrace f .rejected tail ∧
      replayWrites f.storage tail = f.storage ∧
      expiry (replayWrites f.storage tail) (input f r e) = expiry f.storage (input f r e) := by
  simp only [execute, ite_eq_right rejected] at success
  split at success
  · contradiction
  split at success
  · cases e <;> contradiction
  refine ⟨_, (LocalResult.committed.inj success).symm, ?_⟩
  cases authority f r <;> simp [replayWrites, applyEvent]

end Inv29.RecoveryTrace
