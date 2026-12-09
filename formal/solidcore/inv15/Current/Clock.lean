import Std

namespace Inv15Current

def U48 : Nat := 2^48
def U255 : Nat := 2^255

structure Clock where
  logicalAnchor : Nat
  wallAnchor : Nat
  registered : Bool
  ready : Bool
  isOrigin : Bool

def Clock.running (c : Clock) : Bool := c.ready || c.isOrigin

/-- A ready child's activation is its first second of security pool time. -/
def Clock.activeChild (c : Clock) : Bool := c.ready && !c.isOrigin

/-- `_effectiveWallAnchor`. Its uint256 subtraction reverts for a ready child
    with a zero wall anchor; `anchorOk` records that it does not. -/
def Clock.effAnchor (c : Clock) : Nat :=
  if c.activeChild then c.wallAnchor - 1 else c.wallAnchor

def Clock.anchorOk (c : Clock) : Bool := !c.activeChild || c.wallAnchor != 0

def Clock.logicalAt (c : Clock) (wall : Nat) : Nat :=
  c.logicalAnchor + if c.running then wall - c.effAnchor else 0

-- `_securityPoolTimeAt`. Inputs are uint256. On the success branch the uint48
-- result bound also implies the preceding uint256 add fits.
def Clock.forward (c : Clock) (wall : Nat) : Option Nat :=
  if c.registered && c.anchorOk && decide (c.logicalAt wall < U48) then some (c.logicalAt wall)
  else none

-- `securityPoolTimeForNative`, whose argument is a uint48.
def Clock.publicForward (c : Clock) (wall : Nat) : Option Nat :=
  if wall < U48 then c.forward wall else none

-- `nativeTimeForSecurityPoolTime`.
def Clock.inverse (c : Clock) (logical : Nat) : Option Nat :=
  if c.registered && c.anchorOk && decide (logical < U48 ∧ c.logicalAnchor ≤ logical ∧
      c.effAnchor + logical - c.logicalAnchor < U48) then
    some (c.effAnchor + logical - c.logicalAnchor)
  else none

-- `_forkAwareTimeAt` clamps a ready child's wall to its activation.
def Clock.forkAware (c : Clock) (wall : Nat) : Nat :=
  if c.activeChild then max wall c.wallAnchor else wall

def liveWall (forkTime now : Nat) : Nat :=
  if forkTime = 0 then now else min forkTime now

-- `securityPoolTime`.
def Clock.live (c : Clock) (forkTime now : Nat) : Option Nat :=
  c.forward (c.forkAware (liveWall forkTime now))

-- `forkSecurityPoolTime`.
def Clock.atFork (c : Clock) (forkTime : Nat) : Option Nat :=
  if forkTime = 0 then none else c.forward (c.forkAware forkTime)

-- The native timestamp of `totalCostAttoRep`: after a fork it is
-- `nativeTimeForSecurityPoolTime(securityPoolTime(u))`.
def Clock.gameWall (c : Clock) (forkTime now : Nat) : Option Nat :=
  if forkTime = 0 then some now else (c.live forkTime now).bind c.inverse

theorem nativeRoundTrip (c : Clock) (wall : Nat) (reg : c.registered = true)
    (ok : c.anchorOk = true) (run : c.running = true) (order : c.effAnchor ≤ wall)
    (wallFit : wall < U48) (resultFit : c.logicalAt wall < U48) :
    (c.publicForward wall).bind c.inverse = some wall := by
  have eq : c.effAnchor + c.logicalAt wall - c.logicalAnchor = wall := by
    simp [Clock.logicalAt, run]
    omega
  have lower : c.logicalAnchor ≤ c.logicalAt wall := by
    simp [Clock.logicalAt, run]
  simp [Clock.publicForward, Clock.forward, Clock.inverse, reg, ok, wallFit,
    resultFit, eq, lower]

theorem logicalRoundTrip (c : Clock) (logical : Nat) (reg : c.registered = true)
    (ok : c.anchorOk = true) (run : c.running = true) (order : c.logicalAnchor ≤ logical)
    (logicalFit : logical < U48) (wallFit : c.effAnchor + logical - c.logicalAnchor < U48) :
    (c.inverse logical).bind c.publicForward = some logical := by
  have eq : c.logicalAt (c.effAnchor + logical - c.logicalAnchor) = logical := by
    simp [Clock.logicalAt, run]
    omega
  simp [Clock.publicForward, Clock.forward, Clock.inverse, reg, ok, order, wallFit,
    logicalFit, eq]

theorem plateauExact (c : Clock) (wall : Nat) :
    c.logicalAt wall = c.logicalAnchor ↔ c.running = false ∨ wall ≤ c.effAnchor := by
  cases h : c.running <;> simp [Clock.logicalAt, h, Nat.sub_eq_zero_iff_le]

theorem preparationPlateau (c : Clock) (wall : Nat) (reg : c.registered = true)
    (ready : c.ready = false) (origin : c.isOrigin = false) (fit : c.logicalAnchor < U48) :
    c.forward wall = some c.logicalAnchor := by
  simp [Clock.forward, Clock.logicalAt, Clock.running, Clock.anchorOk, Clock.activeChild,
    reg, ready, origin, fit]

theorem zeroAnchor (c : Clock) : c.logicalAt 0 = c.logicalAnchor := by
  simp [Clock.logicalAt]

-- The resume stamp `nativeTimeForSecurityPoolTime(securityPoolTimeForNative(u, 0))`
-- is the effective wall anchor: one second before a ready child's activation.
theorem resumeAnchor (c : Clock) (reg : c.registered = true) (ok : c.anchorOk = true)
    (logicalFit : c.logicalAnchor < U48) (wallFit : c.effAnchor < U48) :
    (c.publicForward 0).bind c.inverse = some c.effAnchor := by
  have zeroFit : 0 < U48 := by decide
  simp [Clock.publicForward, Clock.forward, Clock.inverse, zeroAnchor, reg, ok,
    logicalFit, wallFit, zeroFit]

-- `_prepare` anchors the child at the parent's fork-aware time of the actual
-- fork, with the recapitalization deadline as provisional wall anchor.
def prepare (parent : Clock) (actualFork deadline : Nat) : Clock :=
  ⟨parent.logicalAt (parent.forkAware actualFork), deadline, true, false, false⟩

-- `_finalize` writes the activation timestamp and marks the clock ready.
def activate (child : Clock) (now : Nat) : Clock :=
  { child with wallAnchor := now, ready := true }

-- Preparation is flat at the parent's fork time. Activation keeps that time
-- through the previous second and counts the activation second itself.
theorem activationContinuous (parent : Clock) (forkTime deadline now wall : Nat)
    (positive : 0 < now) :
    (prepare parent forkTime deadline).logicalAt wall = parent.logicalAt (parent.forkAware forkTime) ∧
    (activate (prepare parent forkTime deadline) now).logicalAt (now - 1) =
      parent.logicalAt (parent.forkAware forkTime) ∧
    (activate (prepare parent forkTime deadline) now).logicalAt now =
      parent.logicalAt (parent.forkAware forkTime) + 1 := by
  simp [prepare, activate, Clock.logicalAt, Clock.running, Clock.effAnchor, Clock.activeChild]
  omega

-- Once ready, the fork-aware live clock never reads below the activation second.
theorem activeClockAfterAnchor (c : Clock) (wall : Nat) (active : c.activeChild = true)
    (ok : c.anchorOk = true) :
    c.logicalAnchor < c.logicalAt (c.forkAware wall) := by
  have r : c.ready = true := by simp [Clock.activeChild] at active; exact active.1
  simp [Clock.anchorOk, active] at ok
  simp [Clock.logicalAt, Clock.forkAware, Clock.effAnchor, Clock.running, active, r]
  omega

-- Fork-aware reads of a ready child clamp every wall at or before activation to the
-- activation second, so they all read one logical instant.
theorem forkAwarePlateau (c : Clock) (wall : Nat) (active : c.activeChild = true)
    (ok : c.anchorOk = true) (early : wall ≤ c.wallAnchor) :
    c.logicalAt (c.forkAware wall) = c.logicalAnchor + 1 := by
  have r : c.ready = true := by simp [Clock.activeChild] at active; exact active.1
  simp [Clock.anchorOk, active] at ok
  simp [Clock.logicalAt, Clock.forkAware, Clock.effAnchor, Clock.running, active, r,
    Nat.max_eq_right early]
  omega

-- After a past fork, the cost wall is the fork-aware fork time on the running segment.
theorem gameWallAtFork (c : Clock) (forkTime now : Nat) (reg : c.registered = true)
    (ok : c.anchorOk = true) (run : c.running = true) (forked : forkTime ≠ 0)
    (past : forkTime ≤ now) (order : c.effAnchor ≤ c.forkAware forkTime)
    (wallFit : c.forkAware forkTime < U48) (resultFit : c.logicalAt (c.forkAware forkTime) < U48) :
    c.gameWall forkTime now = some (c.forkAware forkTime) := by
  have live : c.live forkTime now = some (c.logicalAt (c.forkAware forkTime)) := by
    simp [Clock.live, liveWall, forked, Nat.min_eq_left past, Clock.forward, reg, ok, resultFit]
  have eq : c.effAnchor + c.logicalAt (c.forkAware forkTime) - c.logicalAnchor = c.forkAware forkTime := by
    simp [Clock.logicalAt, run]
    omega
  have lower : c.logicalAnchor ≤ c.logicalAt (c.forkAware forkTime) := by
    simp [Clock.logicalAt, run]
  simp [Clock.gameWall, forked, live, Clock.inverse, reg, ok, resultFit, lower, eq, wallFit]

end Inv15Current
