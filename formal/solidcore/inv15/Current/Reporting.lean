import Clock
import SourceConstants

namespace Inv15Current

-- The zero resume stamp is the storage sentinel for a paused continuation.
inductive ReportClock where
  | ordinary (activation : Nat)
  | continued (carry : Int) (resume : Nat)

def elapsed (report : ReportClock) (wall : Nat) : Int :=
  match report with
  | .ordinary activation => (wall : Int) - activation
  | .continued carry resume => carry + if resume = 0 then 0 else (wall - resume : Nat)

inductive CurveInput where
  | zero
  | attrition (seconds : Nat)
  | threshold
  deriving DecidableEq, Repr

def curveInput (seconds : Int) : CurveInput :=
  if seconds ≤ 0 then .zero
  else if (curveLength : Int) ≤ seconds then .threshold
  else .attrition seconds.toNat

-- `totalCostAttoRep` on the game's universe clock `c`.
def costInput (c : Clock) (report : ReportClock) (forkTime now : Nat) : Option CurveInput :=
  (c.gameWall forkTime now).map fun wall => curveInput (elapsed report wall)

theorem runningDifference (c : Clock) (start stop : Nat) (run : c.running = true)
    (startOrder : c.effAnchor ≤ start) (stopOrder : c.effAnchor ≤ stop) :
    (c.logicalAt stop : Int) - c.logicalAt start = (stop : Int) - start := by
  simp [Clock.logicalAt, run]
  omega

theorem ordinaryElapsed (c : Clock) (activation wall : Nat)
    (run : c.running = true) (startOrder : c.effAnchor ≤ activation)
    (stopOrder : c.effAnchor ≤ wall) :
    elapsed (.ordinary activation) wall =
      (c.logicalAt wall : Int) - c.logicalAt activation := by
  rw [runningDifference c activation _ run startOrder stopOrder]
  rfl

theorem pausedElapsed (carry : Int) (wall : Nat) :
    elapsed (.continued carry 0) wall = carry := by
  simp [elapsed]

theorem resumedElapsed (c : Clock) (carry : Int) (wall : Nat)
    (run : c.running = true) (nonzero : c.effAnchor ≠ 0) :
    elapsed (.continued carry c.effAnchor) wall =
      carry + ((c.logicalAt wall : Int) - c.logicalAnchor) := by
  simp [elapsed, nonzero, Clock.logicalAt, run]
  omega

-- `_initializeReporterGame`: the child's logical anchor minus the source's
-- logical start, added to the source carry and clipped at the curve length.
def initialCarry (source child : Clock) (sourceStart : Nat) (previous : Int) : Int :=
  min (curveLength : Int)
    (previous + ((child.logicalAnchor : Int) - source.logicalAt sourceStart))

theorem ordinaryCarryAtFork (source : Clock) (start forkTime deadline : Nat)
    (run : source.running = true) (startOrder : source.effAnchor ≤ start)
    (forkOrder : source.effAnchor ≤ source.forkAware forkTime) :
    initialCarry source (prepare source forkTime deadline) start 0 =
      min (curveLength : Int) (elapsed (.ordinary start) (source.forkAware forkTime)) := by
  simp [initialCarry, prepare, elapsed,
    runningDifference source start (source.forkAware forkTime) run startOrder forkOrder]

theorem continuedCarryAtFork (source : Clock) (previous : Int) (forkTime deadline : Nat)
    (run : source.running = true) (nonzero : source.effAnchor ≠ 0) :
    initialCarry source (prepare source forkTime deadline) source.effAnchor previous =
      min (curveLength : Int)
        (elapsed (.continued previous source.effAnchor) (source.forkAware forkTime)) := by
  simp [initialCarry, prepare, resumedElapsed source previous _ run nonzero, Clock.logicalAt, run]

theorem carryFitsStart (prior delta : Int) (lower : -(responseDelay : Int) ≤ prior + delta) :
    -(responseDelay : Int) ≤ min (curveLength : Int) (prior + delta) ∧
      min (curveLength : Int) (prior + delta) ≤ (curveLength : Int) := by
  constructor
  · exact Int.le_min.mpr ⟨by decide, lower⟩
  · exact Int.min_le_left _ _

theorem ordinaryCarryFitsStart (source : Clock) (started forkTime deadline : Nat)
    (run : source.running = true) (startOrder : source.effAnchor ≤ started + responseDelay)
    (forkOrder : source.effAnchor ≤ source.forkAware forkTime) (afterStart : started ≤ forkTime) :
    let carry := initialCarry source (prepare source forkTime deadline) (started + responseDelay) 0
    (-(responseDelay : Int) ≤ carry ∧ carry ≤ (curveLength : Int)) := by
  dsimp only
  rw [ordinaryCarryAtFork source _ _ _ run startOrder forkOrder]
  have clamp : forkTime ≤ source.forkAware forkTime := by
    unfold Clock.forkAware
    split <;> omega
  have lower : -(responseDelay : Int) ≤
      0 + elapsed (.ordinary (started + responseDelay)) (source.forkAware forkTime) := by
    simp [elapsed]
    omega
  simpa only [Int.zero_add] using carryFitsStart 0 _ lower

-- After a fork that has already happened, the cost input no longer moves.
theorem forkedCostFrozen (c : Clock) (report : ReportClock) (forkTime earlier later : Nat)
    (forked : forkTime ≠ 0) (pastEarlier : forkTime ≤ earlier) (pastLater : forkTime ≤ later) :
    costInput c report forkTime earlier = costInput c report forkTime later := by
  simp [costInput, Clock.gameWall, Clock.live, liveWall, forked, Nat.min_eq_left pastEarlier,
    Nat.min_eq_left pastLater]

-- The clipped carry may cross further forks without losing progress below the cap.
theorem repeatedCarry (prior extra : Int) (nonnegative : 0 ≤ extra) :
    min (curveLength : Int) (min (curveLength : Int) prior + extra) =
      min (curveLength : Int) (prior + extra) := by
  by_cases h : prior ≤ (curveLength : Int)
  · rw [Int.min_eq_right h]
  · have a : (curveLength : Int) ≤ prior := by omega
    rw [Int.min_eq_left a, Int.min_eq_left (show (curveLength : Int) ≤ curveLength + extra by omega),
      Int.min_eq_left (show (curveLength : Int) ≤ prior + extra by omega)]

-- Explicit signed-cast domain for the ordinary subtraction and resumed addition.
theorem elapsedFitsInt256 (report : ReportClock) (wall : Nat)
    (stateFit : match report with
      | .ordinary start => start < U255
      | .continued carry _ => -(responseDelay : Int) ≤ carry ∧ carry ≤ (curveLength : Int))
    (wallRoom : (wall : Int) + curveLength < U255) :
    -(U255 : Int) ≤ elapsed report wall ∧ elapsed report wall < (U255 : Int) := by
  cases report with
  | ordinary start =>
    simp [elapsed] at *
    omega
  | continued carry resume =>
    simp only [elapsed] at *
    have room : (responseDelay : Int) ≤ (U255 : Int) := by decide
    split <;> omega

-- `resumeFromFork` writes the inverse of F(0) and checks now against that stamp.
-- Funding, authorization and success of the suffix are separate premises.
def resumeStamp (c : Clock) (now : Nat) : Option Nat := do
  let anchor ← c.publicForward 0
  let stamp ← c.inverse anchor
  if stamp ≤ now then some stamp else none

theorem resumeUsesAnchor (c : Clock) (now : Nat) (reg : c.registered = true)
    (ok : c.anchorOk = true) (logicalFit : c.logicalAnchor < U48) (wallFit : c.effAnchor < U48) :
    resumeStamp c now = if c.effAnchor ≤ now then some c.effAnchor else none := by
  unfold resumeStamp
  have pair := resumeAnchor c reg ok logicalFit wallFit
  cases f : c.publicForward 0 <;> simp [f] at pair
  rename_i a
  cases i : c.inverse a <;> simp [i] at pair
  simp [i, pair]

def curveDeadline (report : ReportClock) (required : Nat) : Option Nat :=
  match report with
  | .ordinary start => some (start + required)
  | .continued carry resume =>
    if resume = 0 then none else some (resume + ((required : Int) - carry).toNat)

theorem ordinaryDeadline (start required wall : Nat) :
    start + required < wall ↔ (required : Int) < elapsed (.ordinary start) wall := by
  simp [elapsed]
  omega

-- For a continued curve, the source floors the deadline at resume even when
-- the carried elapsed value already exceeds the required curve time.
theorem resumedDeadline (carry : Int) (resume required wall : Nat)
    (nonzero : resume ≠ 0) :
    resume + ((required : Int) - carry).toNat < wall ↔
      resume < wall ∧ (required : Int) < elapsed (.continued carry resume) wall := by
  simp [elapsed, nonzero]
  omega

-- If the fork interrupts an ordinary curve, only the time left at the
-- fork-aware fork time is scheduled on the child, including zero at equality.
theorem interruptedDeadline (source : Clock) (start required forkTime deadline resume : Nat)
    (run : source.running = true) (startOrder : source.effAnchor ≤ start)
    (forkOrder : source.effAnchor ≤ source.forkAware forkTime) (requiredFit : required ≤ curveLength)
    (interrupted : source.forkAware forkTime ≤ start + required) (resumed : resume ≠ 0) :
    let carry := initialCarry source (prepare source forkTime deadline) start 0
    curveDeadline (.continued carry resume) required =
      some (resume + (start + required - source.forkAware forkTime)) := by
  dsimp only
  rw [ordinaryCarryAtFork source start forkTime deadline run startOrder forkOrder]
  have fits : elapsed (.ordinary start) (source.forkAware forkTime) ≤ (curveLength : Int) := by
    simp [elapsed]
    omega
  rw [Int.min_eq_right fits]
  simp [curveDeadline, resumed, elapsed]
  omega

-- The clock thread across preparation, activation and the next fork. The child
-- resumes at `activated - 1`, the second before activation.
theorem interruptedOrdinary (parent : Clock) (start firstFork deadline activated wall : Nat)
    (parentRuns : parent.running = true) (startOrder : parent.effAnchor ≤ start)
    (forkOrder : parent.effAnchor ≤ parent.forkAware firstFork) (stampNonzero : 1 < activated) :
    let prepared := prepare parent firstFork deadline
    let child := activate prepared activated
    let carry := initialCarry parent child start 0
    child.effAnchor = activated - 1 ∧
    elapsed (.continued carry 0) wall =
        min (curveLength : Int) ((parent.forkAware firstFork : Int) - start) ∧
    elapsed (.continued carry child.effAnchor) wall =
        min (curveLength : Int) ((parent.forkAware firstFork : Int) - start) +
          ((child.logicalAt wall : Int) - child.logicalAnchor) := by
  dsimp only
  have carryEq : initialCarry parent (activate (prepare parent firstFork deadline) activated)
      start 0 = min (curveLength : Int) ((parent.forkAware firstFork : Int) - start) :=
    ordinaryCarryAtFork parent start firstFork deadline parentRuns startOrder forkOrder
  have eff : (activate (prepare parent firstFork deadline) activated).effAnchor = activated - 1 := by
    simp [activate, prepare, Clock.effAnchor, Clock.activeChild]
  refine ⟨eff, ?_, ?_⟩
  · rw [pausedElapsed, carryEq]
  · rw [← carryEq]
    exact resumedElapsed (activate (prepare parent firstFork deadline) activated) _ _ rfl
      (by rw [eff]; omega)

theorem logicalCutoff (c : Clock) (nativeDeadline wall : Nat) (run : c.running = true)
    (order : c.effAnchor ≤ nativeDeadline) :
    c.logicalAt nativeDeadline < c.logicalAt wall ↔ nativeDeadline < wall := by
  simp [Clock.logicalAt, run]
  omega

-- `getFinalQuestionResolution`: after the native deadline and, once forked,
-- strictly after it on the security pool clock.
def finalOn (c : Clock) (forkTime now deadline : Nat) : Prop :=
  deadline < now ∧ (forkTime = 0 ∨
    ∃ live cutoff, c.live forkTime now = some live ∧ c.publicForward deadline = some cutoff ∧
      cutoff < live)

-- Forked finality compares the deadline with the fork-aware fork time.
theorem finalUsesSelectedWall (c : Clock) (forkTime now deadline : Nat)
    (reg : c.registered = true) (ok : c.anchorOk = true) (run : c.running = true)
    (forked : forkTime ≠ 0) (past : forkTime ≤ now) (order : c.effAnchor ≤ deadline)
    (deadlineFit : deadline < U48) (liveFit : c.logicalAt (c.forkAware forkTime) < U48)
    (cutoffFit : c.logicalAt deadline < U48) :
    finalOn c forkTime now deadline ↔ deadline < now ∧ deadline < c.forkAware forkTime := by
  have l : c.live forkTime now = some (c.logicalAt (c.forkAware forkTime)) := by
    simp [Clock.live, liveWall, forked, Nat.min_eq_left past, Clock.forward, reg, ok, liveFit]
  have f : c.publicForward deadline = some (c.logicalAt deadline) := by
    simp [Clock.publicForward, deadlineFit, Clock.forward, reg, ok, cutoffFit]
  have cut := logicalCutoff c deadline (c.forkAware forkTime) run order
  simp only [finalOn, forked, false_or, l, f, Option.some.injEq]
  constructor
  · rintro ⟨late, _, _, rfl, rfl, lt⟩
    exact ⟨late, cut.mp lt⟩
  · rintro ⟨late, lt⟩
    exact ⟨late, _, _, rfl, rfl, cut.mpr lt⟩

-- A fork at the deadline, on or after activation, blocks finality.
theorem forkAtDeadlineInterrupts (c : Clock) (now deadline : Nat)
    (nonzero : deadline ≠ 0) (unclamped : c.forkAware deadline = deadline) :
    ¬finalOn c deadline now deadline := by
  rintro ⟨late, zero | ⟨live, cutoff, l, f, lt⟩⟩
  · exact nonzero zero
  · have fit : deadline < U48 := by
      unfold Clock.publicForward at f
      split at f
      · assumption
      · simp at f
    simp only [Clock.live, liveWall, nonzero, ite_false, Nat.min_eq_left (Nat.le_of_lt late),
      unclamped] at l
    simp only [Clock.publicForward, fit, ite_true, l, Option.some.injEq] at f
    omega

def normalizeDeadline (native now : Nat) : Nat :=
  if native ≠ 0 ∧ native < now then now else native

def logicalSchedule (c : Clock) (native now : Nat) : Option Nat :=
  let normalized := normalizeDeadline native now
  if normalized = 0 then some 0 else c.publicForward normalized

theorem zeroSchedule (c : Clock) (now : Nat) : logicalSchedule c 0 now = some 0 := by
  simp [logicalSchedule, normalizeDeadline]

theorem normalizedSchedule (c : Clock) (native now : Nat)
    (nonzero : native ≠ 0) (late : native < now) :
    logicalSchedule c native now = c.publicForward now := by
  have nowNonzero : now ≠ 0 := by omega
  simp [logicalSchedule, normalizeDeadline, nonzero, late, nowNonzero]

-- `QuestionForker.getQuestionOutcome`: reporter cutoff, then settlement
-- cutoff, else the branch anchor `securityPoolTimeForNative(u, 0)`.
def fixedLogicalDeadline (c : Clock) (reporter claim : Nat) : Option Nat :=
  if reporter ≠ 0 then some reporter
  else if claim ≠ 0 then some claim
  else c.publicForward 0

-- `EscalationGameCalculations._fixedQuestionEndDate`: the same stored cutoff
-- or branch anchor, translated to native time.
def fixedNativeDeadline (c : Clock) (finalAfter : Nat) : Option Nat := do
  let cutoff ← if finalAfter = 0 then c.publicForward 0 else some finalAfter
  c.inverse cutoff

theorem fixedFallbackDeadline (c : Clock) (reg : c.registered = true) (ok : c.anchorOk = true)
    (fit : c.logicalAnchor < U48) :
    fixedLogicalDeadline c 0 0 = some c.logicalAnchor := by
  have zeroFit : 0 < U48 := by decide
  simp [fixedLogicalDeadline, Clock.publicForward, Clock.forward, zeroAnchor, reg, ok, fit, zeroFit]

theorem fixedFallbackMatures (c : Clock) (wall : Nat) (run : c.running = true) :
    c.logicalAnchor < c.logicalAt wall ↔ c.effAnchor < wall := by
  simp [Clock.logicalAt, run]
  omega

-- On a ready child's live clock the fallback has matured from activation on.
theorem fixedFallbackAtActivation (c : Clock) (wall : Nat) (active : c.activeChild = true)
    (ok : c.anchorOk = true) :
    c.logicalAnchor < c.logicalAt (c.forkAware wall) :=
  activeClockAfterAnchor c wall active ok

theorem preparationFallbackPending (c : Clock) (wall : Nat) (frozen : c.running = false) :
    ¬ (c.logicalAnchor < c.logicalAt wall) := by
  simp [Clock.logicalAt, frozen]

theorem fixedNativeFallback (c : Clock) (reg : c.registered = true) (ok : c.anchorOk = true)
    (logicalFit : c.logicalAnchor < U48) (wallFit : c.effAnchor < U48) :
    fixedNativeDeadline c 0 = some c.effAnchor := by
  have := resumeAnchor c reg ok logicalFit wallFit
  simpa [fixedNativeDeadline] using this

theorem fixedStoredDeadline (c : Clock) (cutoff wall : Nat)
    (nonzero : cutoff ≠ 0) (order : c.logicalAnchor ≤ cutoff)
    (reg : c.registered = true) (ok : c.anchorOk = true) (run : c.running = true)
    (cutoffFit : cutoff < U48) (wallFit : c.effAnchor + cutoff - c.logicalAnchor < U48) :
    fixedNativeDeadline c cutoff = some (c.effAnchor + cutoff - c.logicalAnchor) ∧
      (cutoff < c.logicalAt wall ↔ c.effAnchor + cutoff - c.logicalAnchor < wall) := by
  constructor
  · simp [fixedNativeDeadline, Clock.inverse, nonzero, order, reg, ok, cutoffFit, wallFit]
  · simp [Clock.logicalAt, run]
    omega

end Inv15Current
