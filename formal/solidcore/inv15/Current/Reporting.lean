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

def costInput (report : ReportClock) (forkTime now : Nat) : CurveInput :=
  curveInput (elapsed report (gameWall forkTime now))

theorem runningDifference (c : Clock) (start stop : Nat) (run : c.running = true)
    (startOrder : c.wallAnchor ≤ start) (stopOrder : c.wallAnchor ≤ stop) :
    (c.logicalAt stop : Int) - c.logicalAt start = (stop : Int) - start := by
  simp [Clock.logicalAt, run]
  omega

theorem ordinaryElapsed (c : Clock) (activation forkTime now : Nat)
    (run : c.running = true) (startOrder : c.wallAnchor ≤ activation)
    (stopOrder : c.wallAnchor ≤ gameWall forkTime now) :
    elapsed (.ordinary activation) (gameWall forkTime now) =
      (c.logicalAt (gameWall forkTime now) : Int) - c.logicalAt activation := by
  rw [runningDifference c activation _ run startOrder stopOrder]
  rfl

theorem pausedElapsed (carry : Int) (forkTime now : Nat) :
    elapsed (.continued carry 0) (gameWall forkTime now) = carry := by
  simp [elapsed]

theorem resumedElapsed (c : Clock) (carry : Int) (wall : Nat)
    (run : c.running = true) (nonzero : c.wallAnchor ≠ 0) :
    elapsed (.continued carry c.wallAnchor) wall =
      carry + ((c.logicalAt wall : Int) - c.logicalAnchor) := by
  simp [elapsed, nonzero, Clock.logicalAt, run]
  omega

def initialCarry (source child : Clock) (sourceStart : Nat) (previous : Int) : Int :=
  min (curveLength : Int)
    (previous + ((child.logicalAnchor : Int) - source.logicalAt sourceStart))

theorem ordinaryCarryAtFork (source : Clock) (start forkTime deadline : Nat)
    (run : source.running = true) (startOrder : source.wallAnchor ≤ start)
    (forkOrder : source.wallAnchor ≤ forkTime) :
    initialCarry source (prepare source forkTime deadline) start 0 =
      min (curveLength : Int) (elapsed (.ordinary start) forkTime) := by
  simp [initialCarry, prepare, elapsed, runningDifference source start forkTime run startOrder forkOrder]

theorem continuedCarryAtFork (source : Clock) (previous : Int) (forkTime deadline : Nat)
    (run : source.running = true) (nonzero : source.wallAnchor ≠ 0) :
    initialCarry source (prepare source forkTime deadline) source.wallAnchor previous =
      min (curveLength : Int) (elapsed (.continued previous source.wallAnchor) forkTime) := by
  simp [initialCarry, prepare, resumedElapsed source previous forkTime run nonzero,
    Clock.logicalAt]

theorem carryFitsStart (prior delta : Int) (lower : -(responseDelay : Int) ≤ prior + delta) :
    -(responseDelay : Int) ≤ min (curveLength : Int) (prior + delta) ∧
      min (curveLength : Int) (prior + delta) ≤ (curveLength : Int) := by
  constructor
  · exact Int.le_min.mpr ⟨by decide, lower⟩
  · exact Int.min_le_left _ _

theorem ordinaryCarryFitsStart (source : Clock) (started forkTime deadline : Nat)
    (run : source.running = true) (startOrder : source.wallAnchor ≤ started + responseDelay)
    (forkOrder : source.wallAnchor ≤ forkTime) (afterStart : started ≤ forkTime) :
    let carry := initialCarry source (prepare source forkTime deadline) (started + responseDelay) 0
    (-(responseDelay : Int) ≤ carry ∧ carry ≤ (curveLength : Int)) := by
  dsimp only
  rw [ordinaryCarryAtFork source _ _ _ run startOrder forkOrder]
  have lower : -(responseDelay : Int) ≤
      0 + elapsed (.ordinary (started + responseDelay)) forkTime := by
    simp [elapsed]
    omega
  simpa only [Int.zero_add] using carryFitsStart 0 _ lower

theorem forkedCostFrozen (report : ReportClock) (forkTime earlier later : Nat)
    (forked : forkTime ≠ 0) : costInput report forkTime earlier = costInput report forkTime later := by
  simp [costInput, gameWall, forked]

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

-- Current resume writes the inverse of F(0) and checks now against that stamp.
-- Funding, authorization and success of the suffix are separate premises.
def resumeStamp (c : Clock) (now : Nat) : Option Nat := do
  let anchor ← c.publicForward 0
  let stamp ← c.inverse anchor
  if stamp ≤ now then some stamp else none

theorem resumeUsesAnchor (c : Clock) (now : Nat) (reg : c.registered = true)
    (logicalFit : c.logicalAnchor < U48) (wallFit : c.wallAnchor < U48) :
    resumeStamp c now = if c.wallAnchor ≤ now then some c.wallAnchor else none := by
  unfold resumeStamp
  have pair := resumeAnchor c reg logicalFit wallFit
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
-- actual fork is scheduled on the child, including zero at equality.
theorem interruptedDeadline (source : Clock) (start required forkTime deadline resume : Nat)
    (run : source.running = true) (startOrder : source.wallAnchor ≤ start)
    (forkOrder : source.wallAnchor ≤ forkTime) (requiredFit : required ≤ curveLength)
    (interrupted : forkTime ≤ start + required) (resumed : resume ≠ 0) :
    let carry := initialCarry source (prepare source forkTime deadline) start 0
    curveDeadline (.continued carry resume) required =
      some (resume + (start + required - forkTime)) := by
  dsimp only
  rw [ordinaryCarryAtFork source start forkTime deadline run startOrder forkOrder]
  have fits : elapsed (.ordinary start) forkTime ≤ (curveLength : Int) := by
    simp [elapsed]
    omega
  rw [Int.min_eq_right fits]
  simp [curveDeadline, resumed, elapsed]
  omega

-- The clock thread across preparation, activation and the next fork.
theorem interruptedOrdinary (parent : Clock) (start firstFork deadline activated nextFork now : Nat)
    (parentRuns : parent.running = true) (startOrder : parent.wallAnchor ≤ start)
    (forkOrder : parent.wallAnchor ≤ firstFork) (stampNonzero : activated ≠ 0) :
    let prepared := prepare parent firstFork deadline
    let child := activate prepared activated
    let carry := initialCarry parent child start 0
    elapsed (.continued carry 0) (gameWall nextFork now) =
        min (curveLength : Int) ((firstFork : Int) - start) ∧
    elapsed (.continued carry activated) (gameWall nextFork now) =
        min (curveLength : Int) ((firstFork : Int) - start) +
          ((child.logicalAt (gameWall nextFork now) : Int) - child.logicalAnchor) := by
  dsimp only
  have carryEq : initialCarry parent (activate (prepare parent firstFork deadline) activated)
      start 0 = min (curveLength : Int) ((firstFork : Int) - start) :=
    ordinaryCarryAtFork parent start firstFork deadline parentRuns startOrder forkOrder
  constructor
  · rw [pausedElapsed, carryEq]
  · rw [← carryEq]
    exact resumedElapsed (activate (prepare parent firstFork deadline) activated) _ _ rfl stampNonzero

def nativeFinal (forkTime now deadline : Nat) : Prop :=
  deadline < now ∧ (forkTime = 0 ∨ deadline < forkTime)

theorem finalUsesSelectedWall (forkTime now deadline : Nat) (past : forkTime ≤ now) :
    nativeFinal forkTime now deadline ↔ deadline < gameWall forkTime now := by
  by_cases zero : forkTime = 0 <;> simp [nativeFinal, gameWall, zero]
  omega

theorem forkAtDeadlineInterrupts (now deadline : Nat) (nonzero : deadline ≠ 0) :
    ¬nativeFinal deadline now deadline := by
  simp [nativeFinal, nonzero]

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

theorem logicalCutoff (c : Clock) (nativeDeadline wall : Nat) (run : c.running = true)
    (order : c.wallAnchor ≤ nativeDeadline) :
    c.logicalAt nativeDeadline < c.logicalAt wall ↔ nativeDeadline < wall := by
  simp [Clock.logicalAt, run]
  omega

private def logicalDeadline (c : Clock) (delay reporter claim : Nat) : Option Nat :=
  if reporter ≠ 0 then some reporter
  else if claim ≠ 0 then some claim
  else do
    let anchor ← c.publicForward 0
    if anchor + delay < U48 then some (anchor + delay) else none

def fixedLogicalDeadline (c : Clock) (reporter claim : Nat) : Option Nat :=
  logicalDeadline c responseDelay reporter claim

def fixedNativeDeadline (c : Clock) (resume finalAfter : Nat) : Option Nat :=
  if finalAfter = 0 then some (resume + responseDelay) else c.inverse finalAfter

private theorem fallbackDeadline (c : Clock) (delay : Nat) (reg : c.registered = true)
    (fit : c.logicalAnchor + delay < U48) :
    logicalDeadline c delay 0 0 = some (c.logicalAnchor + delay) := by
  have anchorFit : c.logicalAnchor < U48 :=
    Nat.lt_of_le_of_lt (Nat.le_add_right _ _) fit
  have zeroFit : 0 < U48 := by decide
  simp [logicalDeadline, Clock.publicForward, Clock.forward, zeroAnchor,
    reg, fit, anchorFit, zeroFit]

theorem fixedFallbackDeadline (c : Clock) (reg : c.registered = true)
    (fit : c.logicalAnchor + responseDelay < U48) :
    fixedLogicalDeadline c 0 0 = some (c.logicalAnchor + responseDelay) :=
  fallbackDeadline c responseDelay reg fit

theorem fixedFallbackMatures (c : Clock) (wall : Nat) (run : c.running = true) :
    c.logicalAnchor + responseDelay < c.logicalAt wall ↔ c.wallAnchor + responseDelay < wall := by
  simp [Clock.logicalAt, run]
  omega

theorem preparationFallbackPending (c : Clock) (wall : Nat) (frozen : c.running = false) :
    ¬ (c.logicalAnchor + responseDelay < c.logicalAt wall) := by
  simp [Clock.logicalAt, frozen]

theorem fixedStoredDeadline (c : Clock) (resume cutoff wall : Nat)
    (nonzero : cutoff ≠ 0) (order : c.logicalAnchor ≤ cutoff)
    (reg : c.registered = true) (run : c.running = true) (cutoffFit : cutoff < U48)
    (wallFit : c.wallAnchor + cutoff - c.logicalAnchor < U48) :
    fixedNativeDeadline c resume cutoff = some (c.wallAnchor + cutoff - c.logicalAnchor) ∧
      (cutoff < c.logicalAt wall ↔ c.wallAnchor + cutoff - c.logicalAnchor < wall) := by
  constructor
  · simp [fixedNativeDeadline, Clock.inverse, nonzero, order, reg, cutoffFit, wallFit]
  · simp [Clock.logicalAt, run]
    omega

end Inv15Current
