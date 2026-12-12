import Batch

namespace OrdinaryRecovery
open ProductionWindow BatchWindow

def longestReason : Nat := 91
def cap : Nat := 16777216

-- Local canonical failure data, or data forwarded byte-for-byte through
-- ordinary wrapper, delegate or clone levels. A replaced transfer failure
-- has a local literal origin.
inductive OrdinaryError : Nat → Prop where
  | empty : OrdinaryError 0
  | panic : OrdinaryError 36
  | reason (n : Nat) (bound : n ≤ longestReason) : OrdinaryError (68 + 32 * words n)
  | staticError (fields : Nat) (bound : fields ≤ 2) : OrdinaryError (4 + 32 * fields)
  | forwarded {n} (origin : OrdinaryError n) : OrdinaryError n

theorem errorLength {n} (h : OrdinaryError n) : n ≤ 164 := by
  induction h with
  | empty | panic => decide
  | reason n bound => unfold longestReason at bound; unfold words; omega
  | staticError fields bound => omega
  | forwarded _ ih => exact ih

theorem returnFits {n} (returned : n = 0 ∨ OrdinaryError n) : n ≤ 512 := by
  rcases returned with rfl | h
  · decide
  · have := errorLength h; omega

theorem ordinaryEvent {g limit access spent n w d : Nat}
    (guard : g > limit + (limit + 62) / 63 + 100000) (cold : access ≤ 2600)
    (callee : spent ≤ limit) (origin : n = 0 ∨ OrdinaryError n)
    (paid : memCost w ≤ 16777216) (extent : d ≤ words n + 2) :
    prefixCost + access + spent + (if n = 0 then emptySuffix else dataSuffix) +
        3 * words n + (memCost (w + d) - memCost w) ≤ limit + 12529 :=
  (eventWindow g limit access spent n w d guard cold callee (returnFits origin) paid extent).1

def netParent (g : Nat) := g - g / 64
def proxyEnvelope : Nat := 2700
def transactionEnvelope : Nat := 22440
def minimum (need : Nat) := transactionEnvelope + proxyEnvelope + need + (need - 1) / 63

theorem cappedStart (intrinsic proxy : Nat) (i : intrinsic ≤ transactionEnvelope)
    (p : proxy ≤ proxyEnvelope) : 16490325 ≤ netParent (cap - intrinsic - proxy) := by
  unfold cap netParent transactionEnvelope proxyEnvelope at *
  omega

-- Canonical recoverReport returns no bytes. Its clone has enough withheld
-- gas for the 33-gas zero-result success epilogue even before a child refund.
theorem cloneExit (intrinsic proxy : Nat) (i : intrinsic ≤ transactionEnvelope)
    (p : proxy ≤ proxyEnvelope) :
    let a := cap - intrinsic - proxy
    33 ≤ a - netParent a := by
  dsimp [cap, netParent, transactionEnvelope, proxyEnvelope] at *
  omega

theorem sufficient (registered prefixCost : Nat) (registeredCap : registered ≤ 6000000)
    (before : prefixCost ≤ 10309777) :
    let need := registered + 180548 + prefixCost
    minimum need ≤ cap ∧ netParent (minimum need - transactionEnvelope - proxyEnvelope)
      ≥ need ∧ netParent (minimum need - transactionEnvelope - proxyEnvelope) - prefixCost
      > registered + 180547 := by
  dsimp [minimum, cap, netParent, transactionEnvelope, proxyEnvelope]
  omega

-- Compose the production dispatch induction at a direct public recovery.
-- 'before' is the complete implementation prefix including successful subcalls,
-- up to and including the batch entry GAS; 'prelude' is inside BatchWindow.
theorem recovery (ops : List Slot) (registered intrinsic proxy before prelude : Nat)
    (admission : budget ops ≤ registered) (registeredCap : registered ≤ 6000000)
    (source : ∀ op ∈ ops, priced op)
    (tx : intrinsic ≤ transactionEnvelope) (clone : proxy ≤ proxyEnvelope)
    (prefixBound : before ≤ 10309777)
    (localBound : prelude ≤ entryGas + getterGas + memCost 5 + 800) :
    let entry := netParent (cap - intrinsic - proxy) - before
    entry > registered + 100000 ∧
    ∃ left, run (entry - prelude) ops = some left ∧ left > finishGas + recoveryGas + 15800 := by
  have funded := cappedStart intrinsic proxy tx clone
  dsimp only
  constructor
  · omega
  · obtain ⟨left, success, spare⟩ := dispatchFromEntry ops (netParent (cap - intrinsic - proxy) - before) prelude source localBound (by omega)
    exact ⟨left, success, finish left (by omega)⟩

-- Choose an eligible slot at any declared suffix after a failed operation.
-- The prefix already includes the failed slot's actual charged allowance.
theorem later {prior after : List Slot} {op : Slot} {registered intrinsic proxy before prelude : Nat}
    (admission : budget (prior ++ op :: after) ≤ registered) (maximum : registered ≤ 6000000)
    (source : ∀ a ∈ prior ++ op :: after, priced a)
    (tx : intrinsic ≤ transactionEnvelope) (clone : proxy ≤ proxyEnvelope)
    (prefixBound : before ≤ 10309777)
    (localBound : prelude ≤ entryGas + getterGas + memCost 5 + 800)
    (eligible : op.eligible = true) :
    remainingAfter (netParent (cap - intrinsic - proxy) - before - prelude) prior - op.before >
      op.allowance + (op.allowance + 62) / 63 + 100000 := by
  obtain ⟨_, left, completed, _⟩ := recovery (prior ++ op :: after) registered intrinsic proxy before prelude
    admission maximum source tx clone prefixBound localBound
  exact laterGuard prior after op _ left completed eligible

-- Charge more than the observed successful reference prefix.
theorem referenceFamily (ops : List Slot) (registered before prelude : Nat)
    (admission : budget ops ≤ registered) (maximum : registered ≤ 6000000)
    (source : ∀ op ∈ ops, priced op) (referenceUpper : before ≤ 610000)
    (localBound : prelude ≤ entryGas + getterGas + memCost 5 + 800) :
    let entry := 16490325 - before
    entry > registered + 100000 ∧
    ∃ left, run (entry - prelude) ops = some left ∧ left > finishGas + recoveryGas + 15800 := by
  dsimp only
  constructor
  · omega
  · obtain ⟨left, success, spare⟩ :=
      dispatchFromEntry ops (16490325 - before) prelude source localBound (by omega)
    exact ⟨left, success, finish left (by omega)⟩

#print axioms later
#print axioms referenceFamily
#print axioms ordinaryEvent
#print axioms errorLength
#print axioms returnFits
#print axioms cappedStart
#print axioms cloneExit
#print axioms sufficient
#print axioms recovery
end OrdinaryRecovery
