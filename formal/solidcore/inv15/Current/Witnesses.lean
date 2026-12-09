import Reporting

/-! Kernel-checked witnesses that statements of the pre-main proof are false for the
source-bound model of main `4e35331bcc`. Each example evaluates the main definitions
(`check.py` binds them to the coordinator and game statement by statement). The same
behaviours are asserted on main's compiled bytecode by the Anvil tests named in the
README. These examples refute the old statements; they prove nothing about the
catalogue clauses by themselves. -/

namespace Inv15Current

private def origin : Clock := ⟨0, 0, true, false, true⟩
private def waiting : Clock := prepare origin 90 200
-- Activated at native second 250; the parent forked at 90.
private def child : Clock := activate waiting 250

-- Old `activationContinuous`: the activated child reads the parent's fork time at the
-- activation second. Main reads one second more there and the fork time one second earlier.
example : child.logicalAt 250 ≠ origin.logicalAt 90 := by decide
example : child.logicalAt 250 = 91 ∧ child.logicalAt 249 = 90 := by decide

-- Old `resumeAnchor` / `resumeUsesAnchor`: the resume stamp is the stored wall anchor.
-- Main resumes at the effective anchor, one second before activation.
example : (child.publicForward 0).bind child.inverse = some 249 := by decide
example : (child.publicForward 0).bind child.inverse ≠ some child.wallAnchor := by decide

-- Old `nativeRoundTrip` segment pairing: native `wallAnchor` ↦ logical anchor.
-- Main maps the stored wall anchor to the logical anchor plus one.
example : child.publicForward child.wallAnchor = some (child.logicalAnchor + 1) := by decide

-- Old `wallsAgree`: after a past fork the cost wall is the raw fork time. For a fork
-- before activation main's cost wall is the activation second.
example : child.gameWall 240 300 = some 250 := by decide

-- Old `forkAtDeadlineInterrupts` (no activation premise): a fork exactly at the deadline
-- leaves the question unfinal. With the fork before activation main finalizes it.
example : finalOn child 240 300 240 :=
  ⟨by decide, Or.inr ⟨91, 90, by decide, by decide, by decide⟩⟩

-- Old `fixedFallbackDeadline` and `fixedNativeDeadline`: the fallback adds the
-- response delay to the anchor (resume time). Main uses the anchor itself.
example : fixedLogicalDeadline child 0 0 = some child.logicalAnchor := by decide
example : fixedLogicalDeadline child 0 0 ≠ some (child.logicalAnchor + responseDelay) := by decide
example : fixedNativeDeadline child 0 = some 249 := by decide

-- Fork-aware reads before activation share the instant anchor + 1, while the plain
-- conversion keeps the plateau at the anchor.
example : child.atFork 120 = some 91 ∧ child.atFork 240 = some 91 ∧
    child.publicForward 120 = some 90 ∧ child.publicForward 240 = some 90 := by decide

#print axioms forkAwarePlateau

end Inv15Current
