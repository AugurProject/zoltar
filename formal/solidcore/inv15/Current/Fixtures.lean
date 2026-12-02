import Reporting

namespace Inv15Current

private def origin : Clock := ⟨0, 0, true, false, true⟩
private def waiting : Clock := prepare origin 90 200
private def child : Clock := activate waiting 250

-- The origin runs even before its ready flag is set.
example : origin.publicForward 90 = some 90 := by decide
example : (child.publicForward 280).bind child.inverse = some 280 := by decide
example : (child.inverse 120).bind child.publicForward = some 120 := by decide
example : waiting.forward 999 = some 90 := by decide
example : (waiting.inverse 91).bind waiting.publicForward = some 90 := by decide
example : child.publicForward 249 = some 90 := by decide

-- Recorded future forks distinguish the selector paths at the model boundary.
example : child.live 280 260 = some 100 := by decide
example : child.atFork 280 = some 120 := by decide
example : child.atFork 0 = none := by decide

-- A fork before ordinary activation carries the delay. Late resume still
-- writes the wall anchor, then later queries stop at the next actual fork.
private def carry : Int := initialCarry origin child 100 0
example : curveInput (↑(curveLength - 1) : Int) = .attrition (curveLength - 1) := by decide
example : curveInput (curveLength : Int) = .threshold := by decide
example : carry = -10 := by decide
example : resumeStamp child 249 = none := by decide
example : resumeStamp child 300 = some 250 := by decide
example : costInput (.continued carry 0) 0 300 = .zero := by decide
example : costInput (.continued carry 250) 260 400 = .zero := by decide
example : costInput (.continued carry 250) 270 400 = .attrition 10 := by decide
example : initialCarry child (prepare child 270 450) 250 carry = 10 := by decide
example : ¬nativeFinal 270 400 270 := forkAtDeadlineInterrupts 400 270 (by decide)

-- The fixed deadline consumes the original branch's clock and no later
-- materialization timestamp. A delivered logical deadline takes precedence.
example : fixedLogicalDeadline child 123 126 = some 123 := by decide
example : fixedLogicalDeadline child 0 126 = some 126 := by decide
example : fixedNativeDeadline child 250 126 = some 286 := by decide
example : fixedNativeDeadline child 250 0 = some (250 + responseDelay) := by decide
example : logicalSchedule child 260 270 = some 110 := by decide
example : logicalSchedule child 0 270 = some 0 := by decide

private def lastTick : Clock := ⟨U48 - 1, 0, true, true, false⟩
example : lastTick.publicForward 1 = none := by decide
example : fixedLogicalDeadline lastTick 0 0 = none := by decide
example : ({ child with registered := false }).publicForward 250 = none := by decide
example : child.inverse 89 = none := by decide

-- The carry equality really needs the ordinary endpoints on the running
-- segment. A clamped logical difference can disagree with raw native elapsed.
example : initialCarry child (prepare child 270 450) 240 0 = 20 ∧
    elapsed (.ordinary 240) 270 = 30 := by decide

#print axioms nativeRoundTrip
#print axioms logicalRoundTrip
#print axioms preparationPlateau
#print axioms activationContinuous
#print axioms ordinaryElapsed
#print axioms elapsedFitsInt256
#print axioms resumeUsesAnchor
#print axioms interruptedOrdinary
#print axioms interruptedDeadline
#print axioms continuedCarryAtFork
#print axioms repeatedCarry
#print axioms carryFitsStart
#print axioms ordinaryCarryFitsStart
#print axioms forkedCostFrozen
#print axioms forkAtDeadlineInterrupts
#print axioms preparationFallbackPending
#print axioms ordinaryDeadline
#print axioms resumedDeadline
#print axioms finalUsesSelectedWall
#print axioms normalizedSchedule
#print axioms logicalCutoff
#print axioms fixedFallbackDeadline
#print axioms fixedFallbackMatures
#print axioms fixedStoredDeadline

end Inv15Current
