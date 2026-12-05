import OpeningState
import ExternalRep

set_option autoImplicit false

namespace Inv49.Admission

/-- All four catalogue observations refer to one payer, one ledger key and the
    reporter book at wrapper return. Nat subtraction saturates at zero. -/
structure Property (before after : ReporterState) (key : Key)
    (threshold divisor payerBefore payerAfter : Nat) : Prop where
  debit : payerAfter + (threshold - readBalance before key) = payerBefore
  claims : after.claims = before.claims
  balance : readBalance after key =
    max (readBalance before key) threshold - threshold / divisor
  frame : ∀ other, other ≠ key → readBalance after other = readBalance before other

open GenesisFunding

/-- The coordinator's flag and the native timestamp come from the same
    opening journal. Freshness follows from its writer invariant. -/
structure GenesisRun (b : TokenBehavior) (d : Activation.Deployment)
    (i : Invocation) (tr : Trace) (outside : String → Nat)
    (reporter resealed final : Activation.World) : Prop where
  admission : Committed b i tr
  installed : Activation.Installed d i
  opening : ∃ (childId : Nat → Nat → Nat)
      (s : OpeningState.State ⟨d.coordinatorOf (d.accountingOf i.call.ledger), i.zoltar, i.genesisToken⟩),
    OpeningState.Reachable childId s ∧ s.constructed = true ∧
    s.forkTime i.key.1 = i.genesis.forkTime ∧
    outside "CoordinatorForkFrozen" = (if s.frozen i.key.1 then 1 else 0)
  ready : outside "CoordinatorClockReady" = 1
  calls : Activation.Calls Activation.beforeReporter (Activation.firstReturn i tr outside) reporter
  returned : Activation.Returns b i reporter resealed final

def genesisProperty (i : Invocation) (tr : Trace) (final : Activation.World) : Prop :=
  Property i.reporters.project final.seal.book.storage.project i.key (reporterThreshold i tr)
    i.burnDivisor (tr.before.balanceOf i.call.caller) (final.seal.token.balanceOf i.call.caller)

theorem genesis {b : TokenBehavior} {d : Activation.Deployment} {i : Invocation}
    {tr : Trace} {outside : String → Nat} {reporter resealed final : Activation.World}
    (run : GenesisRun b d i tr outside reporter resealed final) : genesisProperty i tr final := by
  obtain ⟨_, s, history, _, time, flag⟩ := run.opening
  have fresh : outside "CoordinatorForkFrozen" = 0 := by
    cases h : s.frozen i.key.1 with
    | false => simp [flag, h]
    | true => exact (OpeningState.reachableFrozenRequiresFork history _ h
                        (time.trans run.admission.unforked)).elim
  have wrapper := Activation.successfulWrapper
    ⟨run.admission, run.installed, fresh, run.ready, run.calls⟩ run.returned
  unfold genesisProperty
  rw [wrapper.2.1]
  obtain ⟨_, _, _, _, threshold, _, _, _, _, _, _, _, _, _, _, _, debit, _, _, _, _,
    _, _, _, _, claims, balance, _, frame⟩ := successful run.admission
  simp only [firstSeal, threshold]
  exact ⟨debit, claims, balance, fun k other => (frame k other).2⟩

theorem configuredRep {d : Activation.Deployment} {i : Invocation} {tr : Trace}
    {outside : String → Nat} {reporter resealed final : Activation.World}
    (run : GenesisRun afterParentFork d i tr outside reporter resealed final) :
    genesisProperty i tr final := genesis run

theorem child {d : ChildActivation.Deployment} {i : ChildActivation.Invocation}
    {reporter resealed final : ChildActivation.World} {s : OpeningState.State (OpeningState.installation d i)}
    {childId : Nat → Nat → Nat} (opening : OpeningState.Opening i childId s)
    (run : OpeningState.Checks d i reporter resealed final) :
    Property i.storage.project final.book.storage.project i.key i.threshold i.burnDivisor
      ((CanonicalFunding.tokenView i.child i.allowance).balanceOf i.call.caller)
      (final.rep.erc20.balanceOf i.call.caller) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, _, _, debit, _, _, _, _, _, _, _, _,
    claims, balance, _, frame⟩ := OpeningState.successfulWrapperFromHistory opening run
  exact ⟨debit, claims, balance, fun k other => (frame k other).2⟩

end Inv49.Admission
