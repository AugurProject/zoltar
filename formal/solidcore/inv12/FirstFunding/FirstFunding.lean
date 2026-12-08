import Journal

namespace Inv12.FirstFunding

set_option autoImplicit false

open Inv11.GrossShare (OwnerChoice snapshot)
open Inv11.ChildSlots (Event Key Request)
open Journal (Trace)

-- One coordinator instance and one identified forks[trace.source] row.
-- The branch/assigned map is shared with the Journal projection.
structure World where
  slots : Inv11.ChildSlots.Storage
  cash : Nat
  commitment : Nat
  freezeTime : Option Nat
  funded : Bool
  migrationPrepared : Bool
  neutral : Nat

def constructed : World :=
  ⟨Inv11.ChildSlots.initial, 0, 0, none, false, false, 0⟩

def World.frozen (w : World) : Bool := w.freezeTime.isSome

-- The freeze operands are sampled from the first committed freeze of this row.
-- Repeated (including inline) freezes take the early return.
def freeze (trace : Trace) (time : Nat) (w : World) : World :=
  if w.frozen then w else
    { w with
      cash := trace.cut.cash
      commitment := (snapshot trace.cut.seal).commitment
      freezeTime := some time }

def packed (w : World) : Nat :=
  w.frozen.toNat + 256 * w.funded.toNat + 65536 * w.migrationPrepared.toNat

def assigned (trace : Trace) (w : World) : Nat := w.slots.assigned trace.source

def amount (trace : Trace) (w : World) : Nat := w.cash - assigned trace w

-- This is the intermediate write, before withdrawal and the recovery tail.
def fund (trace : Trace) (w : World) : World :=
  if w.funded then w else { w with funded := true, neutral := amount trace w }

structure Recovery where
  time : Nat
  question : Nat
  owner : Nat
  shares : Nat
deriving DecidableEq

inductive Call where
  | sourceFreeze (time : Nat) (migration : Bool)
  | choose (source time : Nat) (choice : OwnerChoice)
  | prepare (time : Nat) (request : Request)
  | startBranch (time : Nat) (request : Request)
  | recover (source : Nat) (args : Recovery)
  | frame (time : Nat)

def Call.time : Call → Nat
  | .sourceFreeze time _ | .choose _ time _ | .prepare time _ | .startBranch time _ | .frame time => time
  | .recover _ args => args.time

/-- An observation at the public call boundary. The prefix flag denotes successful
freeze/deadline/call setup apart from the guards below. The tail flag includes
the conditional withdrawal and the entire remaining call, through ancestor
commit. External effects on the projected coordinator words must obey the
frame conditions described in the replay's README. -/
structure Attempt where
  call : Call
  prefixOK : Bool
  tailCommitted : Bool

/-- Project the public finalizer at its observed child. Already-started or ready
branches have no further tracked writes. An unprepared branch reverts. -/
def finalizeAttempt (trace : Trace) (w : World) (child time : Nat)
    (startedOrReady kept : Bool) : Attempt :=
  match w.slots.preparedBy child with
  | none => ⟨.frame time, false, false⟩
  | some installed =>
    let action := if !startedOrReady && installed.source == trace.source then
      Call.sourceFreeze time true else Call.frame time
    ⟨action, true, kept⟩

/-- On the unprepared path the caller observes the native row at this child,
checks token existence and recomputes the key. Its prepare and subsequent
start share the outer ensureReady commit decision. -/
def ensureAttempt (trace : Trace) (key : Key) (w : World) (child origin time : Nat)
    (nativeRow : Request) (nativeToken : Nat) (startedOrReady kept : Bool) : Attempt :=
  if child = origin then ⟨.frame time, true, kept⟩
  else if (w.slots.preparedBy child).isSome then
    finalizeAttempt trace w child time startedOrReady kept
  else ⟨.startBranch time nativeRow, nativeToken != 0 && key nativeRow == child, kept⟩

def deadline (trace : Trace) : Nat := SourceGuard.deadline trace.forkTime

def ready (trace : Trace) (w : World) : Prop :=
  w.frozen = true ∨ 0 < trace.forkTime

instance (trace : Trace) (w : World) : Decidable (ready trace w) :=
  inferInstanceAs (Decidable (w.frozen = true ∨ 0 < trace.forkTime))

-- The local checked recovery prerequisite is independent of question/right
-- success. It reads the row following the actual inline freeze.
def canRecover (trace : Trace) (w : World) (r : Recovery) : Prop :=
  ready trace w ∧ deadline trace ≤ r.time ∧
    ((freeze trace r.time w).funded = true ∨ assigned trace w ≤ (freeze trace r.time w).cash)

instance (trace : Trace) (w : World) (r : Recovery) : Decidable (canRecover trace w r) :=
  inferInstanceAs (Decidable (_ ∧ _ ∧ (_ ∨ _)))

def chooseWorld (trace : Trace) (key : Key) (w : World) (source time : Nat)
    (choice : OwnerChoice) : World :=
  let prior := if source = trace.source then freeze trace time w else w
  { prior with slots := Inv11.ChildSlots.step key trace.seals w.slots (.choose source choice) }

def prepareWorld (trace : Trace) (key : Key) (w : World) (time : Nat)
    (request : Request) : World :=
  let prior := if request.source = trace.source then freeze trace time w else w
  { prior with slots := Inv11.ChildSlots.step key trace.seals w.slots (.prepare request) }

-- The successful local projection is staged before the outer commit decision.
def applyCall (trace : Trace) (key : Key) (w : World) (call : Call) : World × Event :=
  match call with
  | .sourceFreeze time migration =>
    if ready trace w then
      let f := freeze trace time w
      ({ f with migrationPrepared := f.migrationPrepared || migration }, .other)
    else (w, .other)
  | .choose source time choice =>
    if source ≠ trace.source ∨
        (ready trace w ∧ time < deadline trace ∧ 0 < (freeze trace time w).commitment) then
      (chooseWorld trace key w source time choice, .choose source choice)
    else (w, .other)
  | .prepare time request =>
    if request.source ≠ trace.source ∨ ready trace w then
      (prepareWorld trace key w time request, .prepare request)
    else (w, .other)
  | .startBranch time request =>
    if request.source ≠ trace.source ∨ (ready trace w ∧ deadline trace ≤ time) then
      let prepared := prepareWorld trace key w time request
      ({ prepared with migrationPrepared := prepared.migrationPrepared || (request.source == trace.source) },
        .prepare request)
    else (w, .other)
  | .recover source r =>
    if source = trace.source ∧ canRecover trace w r then (fund trace (freeze trace r.time w), .other)
    else (w, .other)
  | .frame _ => (w, .other)

def step (trace : Trace) (key : Key) (w : World) (a : Attempt) : World × Event :=
  if a.prefixOK && a.tailCommitted then applyCall trace key w a.call else (w, .other)

structure Observation where
  time : Nat
  event : Event
  frozen : Bool

-- Each observation comes from the same step that updates the physical projection.
def run (trace : Trace) (key : Key) (w : World) : List Attempt → World × List Observation
  | [] => (w, [])
  | a :: rest =>
    let (next, event) := step trace key w a
    let (last, observations) := run trace key next rest
    (last, ⟨a.call.time, event, next.frozen⟩ :: observations)

/-- The call that first commits the freeze belongs to the timed suffix if it
is in the prefix history. If the terminal recovery freezes inline, every
prefix observation belongs to beforeFreeze. -/
structure JournalPrefix (trace : Trace) (observations : List Observation) : Prop where
  beforeFreeze :
    (observations.takeWhile (! ·.frozen)).map Observation.event = trace.beforeFreeze
  entries :
    (observations.dropWhile (! ·.frozen)).map (fun o => (o.time, o.event)) =
      trace.entries.map (fun entry => (entry.time, entry.slots trace.source))

theorem journal_prefix_events {trace : Trace} {observations : List Observation}
    (aligned : JournalPrefix trace observations) :
    observations.map Observation.event = trace.events := by
  have events := congrArg (List.map Prod.snd) aligned.entries
  simp only [List.map_map, Function.comp_def] at events
  unfold Trace.events
  rw [← aligned.beforeFreeze, ← events, ← List.map_append, List.takeWhile_append_dropWhile]

def committedRecovery (trace : Trace) (w : World) (a : Attempt) : Prop :=
  ∃ r, a.call = .recover trace.source r ∧ a.prefixOK = true ∧ a.tailCommitted = true ∧
    canRecover trace w r

inductive NoRecovery (trace : Trace) (key : Key) : World → List Attempt → Prop where
  | nil (w : World) : NoRecovery trace key w []
  | cons {w : World} {a : Attempt} {rest : List Attempt}
      (excluded : ¬ committedRecovery trace w a)
      (tail : NoRecovery trace key (step trace key w a).1 rest) :
      NoRecovery trace key w (a :: rest)

@[simp] private theorem freeze_funded (trace : Trace) (time : Nat) (w : World) :
    (freeze trace time w).funded = w.funded := by unfold freeze; split <;> rfl

@[simp] private theorem freeze_slots (trace : Trace) (time : Nat) (w : World) :
    (freeze trace time w).slots = w.slots := by unfold freeze; split <;> rfl

@[simp] private theorem fund_funded (trace : Trace) (w : World) :
    (fund trace w).funded = true := by unfold fund; split <;> simp_all

@[simp] private theorem fund_slots (trace : Trace) (w : World) :
    (fund trace w).slots = w.slots := by unfold fund; split <;> rfl

-- Lean 4.36: some `first` alternatives below are no-ops in individual goals; keep them for the others.
set_option linter.unusedTactic false in
theorem funded_step (trace : Trace) (key : Key) (w : World) (a : Attempt) :
    (step trace key w a).1.funded = true ↔ w.funded = true ∨ committedRecovery trace w a := by
  rcases a with ⟨call, entered, tail⟩
  cases entered <;> cases tail <;> simp [step, committedRecovery]
  cases call <;> simp only [applyCall]
  all_goals
    first | (simp; done) | split <;> simp_all [chooseWorld, prepareWorld] <;> split <;> simp_all

theorem firstness (trace : Trace) (key : Key) (w : World) (calls : List Attempt) :
    (run trace key w calls).1.funded = false ↔
      w.funded = false ∧ NoRecovery trace key w calls := by
  induction calls generalizing w with
  | nil => exact ⟨fun h => ⟨h, .nil _⟩, And.left⟩
  | cons a rest ih =>
    change (run trace key (step trace key w a).1 rest).1.funded = false ↔ _
    rw [ih]
    have stepFalse : (step trace key w a).1.funded = false ↔
        w.funded = false ∧ ¬ committedRecovery trace w a := by
      simpa only [Bool.not_eq_true, not_or] using not_congr (funded_step trace key w a)
    rw [stepFalse]
    exact ⟨fun ⟨⟨old, excluded⟩, tail⟩ => ⟨old, .cons excluded tail⟩,
      fun ⟨old, history⟩ => by cases history with | cons excluded tail => exact ⟨⟨old, excluded⟩, tail⟩⟩

theorem predeadline (trace : Trace) (key : Key) (w : World) (r : Recovery)
    (early : r.time < deadline trace) (entered tail : Bool) :
    step trace key w ⟨.recover trace.source r, entered, tail⟩ = (w, .other) := by
  cases entered <;> cases tail <;> simp [step, applyCall, canRecover, Nat.not_le_of_lt early]

theorem rollback (trace : Trace) (key : Key) (w : World) (call : Call) (entered : Bool) :
    step trace key w ⟨call, entered, false⟩ = (w, .other) := by
  simp [step]

theorem staged_start (trace : Trace) (key : Key) (w : World) (time : Nat)
    (request : Request) (source : request.source = trace.source)
    (available : ready trace w) (closed : deadline trace ≤ time) :
    let prepared := freeze trace time w
    let staged := ({ prepared with
      slots := Inv11.ChildSlots.step key trace.seals w.slots (.prepare request)
      migrationPrepared := true }, Event.prepare request)
    applyCall trace key w (.startBranch time request) = staged ∧
      step trace key w ⟨.startBranch time request, true, true⟩ = staged ∧
      step trace key w ⟨.startBranch time request, true, false⟩ = (w, .other) := by
  simp [step, applyCall, prepareWorld, source, available, closed]

theorem recovery_preserves_migration (trace : Trace) (key : Key) (w : World)
    (source : Nat) (r : Recovery) (entered tail : Bool) :
    (step trace key w ⟨.recover source r, entered, tail⟩).1.migrationPrepared =
      w.migrationPrepared := by
  cases entered <;> cases tail <;> simp [step, applyCall]
  split <;> simp_all
  unfold fund
  split <;> (unfold freeze; split <;> rfl)

theorem first_write (trace : Trace) (key : Key) (w : World) (r : Recovery)
    (ok : canRecover trace w r) (first : w.funded = false) :
    let prior := freeze trace r.time w
    let after := (step trace key w ⟨.recover trace.source r, true, true⟩).1
    after = { prior with funded := true, neutral := prior.cash - assigned trace prior } ∧
      packed after = packed prior + 256 := by
  simp [step, applyCall, ok, fund, first, packed, amount, World.frozen, Nat.add_comm, Nat.add_left_comm]

theorem later_recovery (trace : Trace) (key : Key) (w : World) (r : Recovery)
    (ok : canRecover trace w r) (funded : w.funded = true) :
    step trace key w ⟨.recover trace.source r, true, true⟩ = (freeze trace r.time w, .other) := by
  simp [step, applyCall, ok, fund, funded]

/-- After funding, intervening attempts may change independent fields, but
none can clear the flag or replace the initially funded amount. -/
theorem funded_suffix (trace : Trace) (key : Key) (w : World) (calls : List Attempt)
    (funded : w.funded = true) :
    (run trace key w calls).1.funded = true ∧ (run trace key w calls).1.neutral = w.neutral := by
  induction calls generalizing w with
  | nil => exact ⟨funded, rfl⟩
  | cons a rest ih =>
    let next := (step trace key w a).1
    have hot : next.funded = true := (funded_step trace key w a).mpr (Or.inl funded)
    have saved : next.neutral = w.neutral := by
      dsimp only [next]
      rcases a with ⟨call, entered, tail⟩
      cases entered <;> cases tail <;> simp [step]
      cases call <;> simp only [applyCall, chooseWorld, prepareWorld]
      all_goals
        repeat first | rfl | (simp [fund, funded]; done) | split | simp only [freeze]
      all_goals simp [fund, funded]
    have persisted := ih next hot
    exact ⟨persisted.1, persisted.2.trans saved⟩

-- Lean 4.36: some `first` alternatives below are no-ops in individual goals; keep them for the others.
set_option linter.unusedTactic false in
private theorem slots_step (trace : Trace) (key : Key) (w : World) (a : Attempt) :
    (step trace key w a).1.slots =
      Inv11.ChildSlots.step key trace.seals w.slots (step trace key w a).2 := by
  rcases a with ⟨call, entered, tail⟩
  cases entered <;> cases tail <;> simp [step, Inv11.ChildSlots.step]
  cases call <;> simp only [applyCall]
  all_goals
    first | rfl | split <;> simp [chooseWorld, prepareWorld, Inv11.ChildSlots.step]

theorem slots_run (trace : Trace) (key : Key) (w : World) (calls : List Attempt) :
    let result := run trace key w calls
    result.1.slots = (result.2.map Observation.event).foldl (Inv11.ChildSlots.step key trace.seals) w.slots := by
  induction calls generalizing w with
  | nil => rfl
  | cons a rest ih =>
    change (run trace key (step trace key w a).1 rest).1.slots =
      ((step trace key w a).2 :: ((run trace key (step trace key w a).1 rest).2.map Observation.event)).foldl _ _
    rw [List.foldl_cons, ← slots_step trace key w a]
    exact ih _

private def CashAligned (trace : Trace) (w : World) : Prop :=
  w.frozen = true → w.cash = trace.cut.cash

private theorem freeze_cash {trace : Trace} {time : Nat} {w : World} (aligned : CashAligned trace w) :
    (freeze trace time w).cash = trace.cut.cash := by
  unfold freeze
  split
  · exact aligned ‹_›
  · rfl

private theorem cash_step {trace : Trace} (key : Key) {w : World} (aligned : CashAligned trace w)
    (a : Attempt) : CashAligned trace (step trace key w a).1 := by
  rcases a with ⟨call, entered, tail⟩
  cases entered <;> cases tail <;> simp [step, aligned]
  have funded (time : Nat) : CashAligned trace (fund trace (freeze trace time w)) := by
    unfold fund
    split <;> exact fun _ => freeze_cash aligned
  cases call <;> simp only [applyCall, chooseWorld, prepareWorld]
  all_goals
    repeat first | exact aligned | exact funded _ | exact fun _ => freeze_cash aligned | split

private theorem cash_run {trace : Trace} (key : Key) {w : World} (aligned : CashAligned trace w)
    (calls : List Attempt) : CashAligned trace (run trace key w calls).1 := by
  induction calls generalizing w with
  | nil => exact aligned
  | cons a rest ih => exact ih (cash_step key aligned a)

theorem committed_attempt {trace : Trace} {w : World} {a : Attempt} {r : Recovery}
    (commit : committedRecovery trace w a) (call : a.call = .recover trace.source r) :
    a = ⟨.recover trace.source r, true, true⟩ ∧ canRecover trace w r := by
  obtain ⟨observed, observedCall, entered, tail, guard⟩ := commit
  have same := Call.recover.inj (observedCall.symm.trans call)
  cases same.2
  cases a
  simp_all

/-- The committed freeze and timed prefix observations identify the same
Journal cut and entries. Frame entries include failed attempts. -/
theorem journal_first_funding {trace : Trace} {domain : Request → Prop} {key : Key}
    {remainder : List FullAllocation.Liability}
    (valid : Journal.Valid trace domain) (separate : Inv11.ChildSlots.Separate key domain)
    (inventory : Journal.InventoryRun trace.cut.inventory.pieces [] trace.entries remainder)
    (target : Request) (inDomain : domain target) (source : target.source = trace.source)
    (calls : List Attempt) (aligned : JournalPrefix trace (run trace key constructed calls).2)
    (terminal : Attempt) (r : Recovery) (atTime : r.time = trace.fundingTime)
    (call : terminal.call = .recover trace.source r)
    (commit : committedRecovery trace (run trace key constructed calls).1 terminal)
    (noEarlier : NoRecovery trace key constructed calls)
    (atFreeze : (freeze trace r.time (run trace key constructed calls).1).freezeTime =
      some trace.freezeTime) :
    let before := (run trace key constructed calls).1
    let after := (step trace key before terminal).1
    let journal := RecoveryBoundary.beforeFunding (Journal.boundary valid key inventory)
    before.funded = false ∧ after.funded = true ∧
    packed after = packed (freeze trace r.time before) + 256 ∧
    after.neutral = RecoveryBoundary.initialNeutral (Journal.boundary valid key inventory) ∧
    assigned trace before = journal.assigned ∧
    before.slots.counters (key target) = Inv11.ChildSlots.view journal (key target) ∧
    r.time = trace.fundingTime ∧ after.freezeTime = some trace.freezeTime := by
  let before := (run trace key constructed calls).1
  have cold : before.funded = false := (firstness trace key constructed calls).mpr ⟨rfl, noEarlier⟩
  have slots : before.slots = Inv11.ChildSlots.run key trace.seals trace.events := by
    have h := slots_run trace key constructed calls
    dsimp only at h
    rw [journal_prefix_events aligned] at h
    exact h
  have cash : (freeze trace r.time before).cash = trace.cut.cash :=
    freeze_cash (cash_run key (w := constructed) (by simp [CashAligned, constructed, World.frozen]) calls)
  have read : assigned trace (freeze trace r.time before) = assigned trace before := by
    simp [freeze, assigned]
    split <;> rfl
  have frame := Journal.first_funding_frame valid separate inventory target inDomain source
  obtain ⟨terminalShape, ok⟩ := committed_attempt commit call
  have write := first_write trace key before r ok cold
  rw [terminalShape]
  refine ⟨cold, ?_, write.2, ?_, ?_, ?_, atTime, ?_⟩
  · rw [write.1]
  · rw [write.1]
    change (freeze trace r.time before).cash - assigned trace (freeze trace r.time before) = _
    rw [cash, read]
    simpa [assigned, slots, Journal.fundingWrite, Inv12.neutralCash] using
      Journal.funding_amount valid separate inventory target inDomain source
  · change before.slots.assigned trace.source = _
    rw [slots]
    exact frame.1
  · change before.slots.counters (key target) = _
    rw [slots]
    exact frame.2
  · rw [write.1]
    exact atFreeze

#print axioms funded_step
#print axioms firstness
#print axioms predeadline
#print axioms rollback
#print axioms staged_start
#print axioms recovery_preserves_migration
#print axioms journal_prefix_events
#print axioms first_write
#print axioms later_recovery
#print axioms funded_suffix
#print axioms slots_run
#print axioms committed_attempt
#print axioms journal_first_funding

end Inv12.FirstFunding
