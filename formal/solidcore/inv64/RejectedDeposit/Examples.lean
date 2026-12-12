import RejectedDeposit

set_option autoImplicit false

namespace Inv64.RejectedDeposit.Examples

open DepositRead
open CombinedDeposit (Route ReportAttempt)

private def snapshot (expiry sponsorSlot : Nat) : Snapshot where
  context := ⟨2, 8, sponsorSlot, true, false, false, 0, 7, 9⟩
  storage :=
    ⟨fun owner => if owner = 1 then ⟨5, 0, 3⟩ else ⟨0, 0, 0⟩,
     fun id => if id = 5 then ⟨12, 1, 81, 100, maxHealthy 81 100 11000, false, false, 6, 3, 1⟩
       else ⟨0, 0, 0, 0, 0, false, false, 0, 0, 0⟩,
     ⟨0, 0⟩⟩
  prices :=
    ⟨⟨1002, expiry, 900000000000000000, 1000000, 11000, 818181818181818181, 7,
        1000, fun id epoch => if id = 5 ∧ epoch = 4 then 999 else 1001⟩,
      818181818181818181, 1000000000000000000⟩
  rep := ⟨fun owner => if owner = 1 then 53 else if owner = 2 then 81 else 0,
    fun owner spender => if owner = 1 ∧ spender = 2 then 53 else 0, 134⟩

private def fees (id : Nat) : Nat := if id = 5 then 6 else 0

private theorem live (expiry sponsorSlot : Nat) : LiveInputs (snapshot expiry sponsorSlot) fees 1 := by
  constructor <;> simp [snapshot, fees, positions, accountOf] <;> decide

private def sponsor : ReportAttempt :=
  ⟨8, 2, 1, true, false, .accepted, 1, 2, 1002, 1002,
    900000000000000000, 900000000000000000, 900000000000000000,
    500000, 701000, 400000, 601000⟩

private def checks (out : Trace) : Prop :=
  out.read.id = 5 ∧ out.read.rep = 81 ∧ out.read.commitment = 100 ∧
  (out.tentative.storage.owners 1).fees = 9 ∧ (out.tentative.storage.leaves 5).fees = 0 ∧
  (out.outer.committed.storage.owners 1).fees = 3 ∧ (out.outer.committed.storage.leaves 5).fees = 6 ∧
  out.outer.committed.rep.balanceOf 1 = 53 ∧ out.outer.committed.rep.balanceOf 2 = 81 ∧
  out.outer.committed.rep.allowance 1 2 = 53 ∧
  liquidationStarted out.outer.committed.prices.market out.read = 1000 ∧
  liquidationElapsed out.outer.committed.prices.market out.read = 3

private theorem readbacks {expiry sponsorSlot : Nat} {r : Route} {reason : Rejection} {out : Trace}
    (owner : r.owner = 1) (h : RollsBack (snapshot expiry sponsorSlot) r fees reason out) :
    checks out := by
  have credited := h.credited
  have claimed := h.claimed
  simp only [h.sameId, owner] at credited claimed
  change (out.tentative.storage.leaves 5).fees = 0 at claimed
  simp [checks, h.restored, h.sameRead, owner, snapshot, positions, accountOf,
    liquidationStarted, liquidationElapsed, distressObservation, credited, claimed, fees] <;> decide

theorem direct_stale_at_expiry :
    ∃ out, run (snapshot 1002 77) (.direct 1) fees 53 = some out ∧
      out.outer.reason = .stale ∧ out.outer.committed.context.reportOwner = 77 ∧ checks out := by
  have entry : EntryInputs (snapshot 1002 77) (.direct 1) 53 :=
    ⟨by change 1 ≠ 2; decide, rfl, rfl, ⟨rfl, rfl⟩, by decide⟩
  obtain ⟨out, ran, h⟩ := stale entry (live 1002 77) (by decide)
  exact ⟨out, ran, h.outerReason, congrArg (fun s => s.context.reportOwner) h.restored,
    readbacks rfl h⟩

private def attemptedRep := 28

theorem sponsored_one_unit_short :
    ∃ out, run (snapshot 1780 0) (.sponsored sponsor) fees attemptedRep = some out ∧
      attemptedRep + 1 = requiredPrincipal out.read.commitment (snapshot 1780 0).prices.conservativeSlot
        (snapshot 1780 0).prices.market.multiplier - out.read.rep ∧
      out.outer.reason = .short ∧ out.inner.committed.context.reportOwner = 1 ∧
      out.outer.committed.context.reportOwner = 0 ∧ checks out := by
  have auth : Route.authorized (.sponsored sponsor) (snapshot 1780 0).context
      (snapshot 1780 0).prices.market := by
    change sponsor.authorized _ _
    simp [ReportAttempt.authorized, CombinedDeposit.ReportAuthority.permits, sponsor, snapshot] <;> decide
  have entry : EntryInputs (snapshot 1780 0) (.sponsored sponsor) attemptedRep :=
    ⟨auth, rfl, rfl, ⟨rfl, rfl⟩, by decide⟩
  obtain ⟨out, ran, h⟩ := undersized entry (live 1780 0) (by decide)
    (by unfold replacementFits; decide) (by decide)
  refine ⟨out, ran, ?_, h.outerReason,
    congrArg (fun s => s.context.reportOwner) h.innerRestored,
    congrArg (fun s => s.context.reportOwner) h.restored, readbacks rfl h⟩
  rw [h.sameRead]
  decide

end Inv64.RejectedDeposit.Examples
