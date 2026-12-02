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

def Clock.logicalAt (c : Clock) (wall : Nat) : Nat :=
  c.logicalAnchor + if c.running then wall - c.wallAnchor else 0

-- Inputs to the shared Solidity helper are uint256. On the success branch,
-- the uint48 result bound also implies the preceding uint256 add fits.
def Clock.forward (c : Clock) (wall : Nat) : Option Nat :=
  if c.registered && decide (c.logicalAt wall < U48) then some (c.logicalAt wall)
  else none

def Clock.publicForward (c : Clock) (wall : Nat) : Option Nat :=
  if wall < U48 then c.forward wall else none

def Clock.inverse (c : Clock) (logical : Nat) : Option Nat :=
  if c.registered && decide (logical < U48 ∧ c.logicalAnchor ≤ logical ∧
      c.wallAnchor + logical - c.logicalAnchor < U48) then
    some (c.wallAnchor + logical - c.logicalAnchor)
  else none

def liveWall (forkTime now : Nat) : Nat :=
  if forkTime = 0 then now else min forkTime now

def gameWall (forkTime now : Nat) : Nat :=
  if forkTime = 0 then now else forkTime

def Clock.live (c : Clock) (forkTime now : Nat) : Option Nat :=
  c.forward (liveWall forkTime now)

def Clock.atFork (c : Clock) (forkTime : Nat) : Option Nat :=
  if forkTime = 0 then none else c.forward forkTime

theorem wallsAgree (forkTime now : Nat) (past : forkTime ≤ now) :
    liveWall forkTime now = gameWall forkTime now := by
  simp [liveWall, gameWall, Nat.min_eq_left past]

theorem nativeRoundTrip (c : Clock) (wall : Nat) (reg : c.registered = true)
    (run : c.running = true) (order : c.wallAnchor ≤ wall)
    (wallFit : wall < U48) (resultFit : c.logicalAt wall < U48) :
    (c.publicForward wall).bind c.inverse = some wall := by
  have eq : c.wallAnchor + c.logicalAt wall - c.logicalAnchor = wall := by
    simp [Clock.logicalAt, run]
    omega
  have lower : c.logicalAnchor ≤ c.logicalAt wall := by
    simp [Clock.logicalAt, run]
  simp [Clock.publicForward, Clock.forward, Clock.inverse, reg, wallFit,
    resultFit, eq, lower]

theorem logicalRoundTrip (c : Clock) (logical : Nat) (reg : c.registered = true)
    (run : c.running = true) (order : c.logicalAnchor ≤ logical)
    (logicalFit : logical < U48) (wallFit : c.wallAnchor + logical - c.logicalAnchor < U48) :
    (c.inverse logical).bind c.publicForward = some logical := by
  have eq : c.logicalAt (c.wallAnchor + logical - c.logicalAnchor) = logical := by
    simp [Clock.logicalAt, run]
    omega
  simp [Clock.publicForward, Clock.forward, Clock.inverse, reg, order, wallFit,
    logicalFit, eq]

theorem plateauExact (c : Clock) (wall : Nat) :
    c.logicalAt wall = c.logicalAnchor ↔ c.running = false ∨ wall ≤ c.wallAnchor := by
  cases h : c.running <;> simp [Clock.logicalAt, h, Nat.sub_eq_zero_iff_le]

theorem preparationPlateau (c : Clock) (wall : Nat) (reg : c.registered = true)
    (ready : c.ready = false) (origin : c.isOrigin = false) (fit : c.logicalAnchor < U48) :
    c.forward wall = some c.logicalAnchor := by
  simp [Clock.forward, Clock.logicalAt, Clock.running, reg, ready, origin, fit]

theorem zeroAnchor (c : Clock) : c.logicalAt 0 = c.logicalAnchor := by
  simp [Clock.logicalAt]

theorem resumeAnchor (c : Clock) (reg : c.registered = true)
    (logicalFit : c.logicalAnchor < U48) (wallFit : c.wallAnchor < U48) :
    (c.publicForward 0).bind c.inverse = some c.wallAnchor := by
  have zeroFit : 0 < U48 := by decide
  simp [Clock.publicForward, Clock.forward, Clock.inverse, zeroAnchor, reg,
    logicalFit, wallFit, zeroFit]

def prepare (parent : Clock) (actualFork deadline : Nat) : Clock :=
  ⟨parent.logicalAt actualFork, deadline, true, false, false⟩

def activate (child : Clock) (now : Nat) : Clock :=
  { child with wallAnchor := now, ready := true }

theorem activationContinuous (parent : Clock) (forkTime deadline now wall : Nat) :
    (prepare parent forkTime deadline).logicalAt wall = parent.logicalAt forkTime ∧
    (activate (prepare parent forkTime deadline) now).logicalAt now =
      parent.logicalAt forkTime := by
  simp [prepare, activate, Clock.logicalAt, Clock.running]

end Inv15Current
