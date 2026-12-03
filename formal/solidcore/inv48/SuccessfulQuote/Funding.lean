import Ledger

namespace Inv48.SuccessfulQuote
set_option maxRecDepth 65536

open Inv32Division (R)
open Inv48.CurrentFunding (scale)

inductive Route where
  | plain
  | operations

abbrev Address := Fin (2^160)

/-- The nonce and code observations used by CREATE's collision rule. -/
structure AccountAtCreation where
  nonce : Nat
  hasCode : Bool

def AccountAtCreation.occupied (account : AccountAtCreation) : Prop :=
  account.nonce ≠ 0 ∨ account.hasCode = true

instance (account : AccountAtCreation) : Decidable account.occupied :=
  inferInstanceAs (Decidable (account.nonce ≠ 0 ∨ account.hasCode = true))

structure CreationAttempt where
  target : Address
  accounts : Address → AccountAtCreation

/-- Only the nonce/code collision check is modeled here. The creation cut
    supplies the projection of the remaining CREATE and constructor behavior. -/
def createEscrow (attempt : CreationAttempt) : Option Address :=
  if (attempt.accounts attempt.target).occupied then none else some attempt.target

theorem created_distinct (attempt : CreationAttempt) (sponsor escrow : Address)
    (active : (attempt.accounts sponsor).occupied) (created : createEscrow attempt = some escrow) :
    sponsor ≠ escrow := by
  unfold createEscrow at created
  split at created
  · contradiction
  · rename_i vacant
    intro same
    cases created
    exact vacant (same ▸ active)

/-- State at the REP call, after escrow creation and the collateral pull. -/
structure EscrowSnapshot where
  allowance : Word
  sponsorBalance : Word
  escrowBalance : Word

structure RepCall extends EscrowSnapshot where
  token : Address
  sponsor : Address
  escrow : Address

structure Transfer where
  token : Fin (2^160)
  sender : Fin (2^160)
  recipient : Fin (2^160)
  value : Nat
  allowanceAfter : Nat
  fromAfter : Nat
  toAfter : Nat

/-- Canonical ERC20 transferFrom on the non-mint/non-burn branch.
    Model the unchecked credit as word arithmetic and use the debited slot
    as the credit's input when the addresses alias. -/
def transferFrom (call : RepCall) (amount : Nat) : Option Transfer := do
  let unlimited := call.allowance.val = R - 1
  if ¬ unlimited ∧ call.allowance.val < amount then none else
    if call.sponsor.val = 0 ∨ call.escrow.val = 0 ∨ call.sponsorBalance.val < amount then none else
      let debited := call.sponsorBalance.val - amount
      let same := call.sponsor = call.escrow
      let credited := ((if same then debited else call.escrowBalance.val) + amount) % R
      some {
        token := call.token
        sender := call.sponsor
        recipient := call.escrow
        value := amount
        allowanceAfter := if unlimited then call.allowance.val else call.allowance.val - amount
        fromAfter := if same then credited else debited
        toAfter := credited
      }

theorem transfer_effect (call : RepCall) (amount : Nat) (event : Transfer)
    (run : transferFrom call amount = some event) :
    event.token = call.token ∧ event.sender = call.sponsor ∧ event.recipient = call.escrow ∧
    event.value = amount ∧ amount ≤ call.sponsorBalance.val ∧
    (call.sponsor ≠ call.escrow →
      event.fromAfter + amount = call.sponsorBalance.val ∧
      event.toAfter = (call.escrowBalance.val + amount) % R) := by
  unfold transferFrom at run
  dsimp only at run
  split at run
  · contradiction
  split at run
  · contradiction
  rename_i valid
  cases run
  have enough : amount ≤ call.sponsorBalance.val := by omega
  exact ⟨rfl, rfl, rfl, rfl, enough, fun distinct => by
    simp [distinct, Nat.sub_add_cancel enough]⟩

/-- The non-aliasing case has an exact credit in an ordinary ERC20 ledger.
    The two-balance bound follows when both balances are included in a
    representable total supply. -/
theorem transfer_exact_balances (call : RepCall) (amount : Nat) (event : Transfer)
    (run : transferFrom call amount = some event) (distinct : call.sponsor ≠ call.escrow)
    (fit : call.sponsorBalance.val + call.escrowBalance.val < R) :
    event.fromAfter + amount = call.sponsorBalance.val ∧
    event.toAfter = call.escrowBalance.val + amount ∧ event.toAfter < R := by
  obtain ⟨_, _, _, _, enough, effects⟩ := transfer_effect call amount event run
  obtain ⟨debit, credit⟩ := effects distinct
  have creditFits : call.escrowBalance.val + amount < R := by omega
  have exactCredit := credit.trans (Nat.mod_eq_of_lt creditFits)
  exact ⟨debit, exactCredit, exactCredit.symm ▸ creditFits⟩

/-- Observations of the selected token at the same REP call checkpoint. -/
structure RepCheckpoint (call : RepCall) : Prop where
  reachable : ∃ ledger : Ledger, Reachable ledger ∧
    call.sponsorBalance.val = Inv39.balance call.sponsor.val ledger.rows ∧
    call.escrowBalance.val = Inv39.balance call.escrow.val ledger.rows

theorem checkpoint_pair_fits (call : RepCall) (checkpoint : RepCheckpoint call)
    (distinct : call.sponsor ≠ call.escrow) :
    call.sponsorBalance.val + call.escrowBalance.val < R := by
  obtain ⟨ledger, history, sponsor, escrow⟩ := checkpoint.reachable
  rw [sponsor, escrow]
  exact ledger_pair_fits history (fun same => distinct (Fin.ext same))

/-- The projections at the omitted cuts carry failure, or the observations
    supplied by that cut. The creation cut supplies the CREATE attempt. The
    collateral pull receives the resulting address and returns the REP call snapshot.
    The suffix receives the actual transfer result from this invocation. -/
structure RequestContext where
  universeRep : Fin (2^160)
  sender : Fin (2^160)
  beforeQuote : Route → Option Unit
  quoteTail : Nat → Nat → Option Unit
  creation : Nat → Nat → Option CreationAttempt
  pullCollateral : Address → Nat → Option EscrowSnapshot
  suffix : Route → Transfer → Option Unit

def RequestContext.repCall (ctx : RequestContext) (escrow : Address) (snapshot : EscrowSnapshot) : RepCall :=
  { toEscrowSnapshot := snapshot, token := ctx.universeRep, sponsor := ctx.sender, escrow := escrow }

def request (ctx : RequestContext) (route : Route) (p u supplied : Word)
    (reads : Reads) : Option (RepCall × Transfer) := do
  ctx.beforeQuote route
  let minimum ← getter p u reads
  if supplied.val < minimum then none else
    let amount ← rounded supplied p.val p.isLt ⟨scale, by decide⟩
    if supplied.val ≥ 2^128 ∨ amount ≥ 2^128 then none else
      ctx.quoteTail supplied.val amount
      let attempt ← ctx.creation supplied.val amount
      let escrow ← createEscrow attempt
      let snapshot ← ctx.pullCollateral escrow supplied.val
      let call := ctx.repCall escrow snapshot
      let event ← transferFrom call amount
      ctx.suffix route event
      pure (call, event)

theorem request_link (ctx : RequestContext) (route : Route) (p u supplied : Word)
    (reads : Reads) (call : RepCall) (event : Transfer)
    (run : request ctx route p u supplied reads = some (call, event)) :
    let amount := Inv03.ceilQuot (supplied.val * p.val) scale
    (∃ m, getter p u reads = some m ∧ m ≤ supplied.val) ∧ amount < 2^128 ∧
    (∃ attempt snapshot, ctx.creation supplied.val amount = some attempt ∧
      createEscrow attempt = some call.escrow ∧
      ctx.pullCollateral call.escrow supplied.val = some snapshot ∧
      call = ctx.repCall call.escrow snapshot) ∧ transferFrom call amount = some event := by
  unfold request at run
  cases hp : ctx.beforeQuote route <;> simp [hp] at run
  cases g : getter p u reads <;> simp [g] at run
  rename_i m
  obtain ⟨enough, run⟩ := run
  rw [rounded_eq] at run
  have nonzero : scale ≠ 0 := by decide
  simp only [nonzero, false_or] at run
  split at run
  · contradiction
  simp only [Option.bind_some] at run
  split at run
  · contradiction
  rename_i widths
  cases qt : ctx.quoteTail supplied.val (Inv03.ceilQuot (supplied.val * p.val) scale) <;>
    simp [qt] at run
  cases orig : ctx.creation supplied.val (Inv03.ceilQuot (supplied.val * p.val) scale) <;>
    simp [orig] at run
  rename_i attempt
  cases created : createEscrow attempt <;> simp [created] at run
  rename_i escrow
  cases pulled : ctx.pullCollateral escrow supplied.val <;> simp [pulled] at run
  rename_i prepared
  cases moved : transferFrom (ctx.repCall escrow prepared) (Inv03.ceilQuot (supplied.val * p.val) scale) <;>
    simp [moved] at run
  rename_i receipt
  cases sf : ctx.suffix route receipt <;> simp [sf] at run
  obtain ⟨rfl, rfl⟩ := run
  exact ⟨⟨m, rfl, enough⟩, by omega, ⟨attempt, prepared, orig, created, pulled, rfl⟩, moved⟩

/-- Both routes use the successful getter as the collateral guard and
    transfer the separately rounded amount for the supplied collateral. -/
theorem request_funds (ctx : RequestContext) (route : Route) (p u supplied : Word)
    (reads : Reads) (call : RepCall) (event : Transfer)
    (active : ∀ attempt, ctx.creation supplied.val
      (Inv03.ceilQuot (supplied.val * p.val) scale) = some attempt →
      (attempt.accounts ctx.sender).occupied)
    (checkpoint : RepCheckpoint call)
    (run : request ctx route p u supplied reads = some (call, event)) :
    let amount := Inv03.ceilQuot (supplied.val * p.val) scale
    event.token = ctx.universeRep ∧ event.sender = ctx.sender ∧ event.recipient = call.escrow ∧
    event.value = amount ∧ amount < 2^128 ∧
    (∀ r : Word, reads.rep = some r → r.val ≤ amount) ∧
    event.sender ≠ event.recipient ∧
    event.fromAfter + amount = call.sponsorBalance.val ∧
    event.toAfter = call.escrowBalance.val + amount ∧ event.toAfter < R := by
  obtain ⟨⟨m, g, enough⟩, width, ⟨attempt, snapshot, origin, created, _, linked⟩, moved⟩ :=
    request_link ctx route p u supplied reads call event run
  have sponsor : call.sponsor = ctx.sender := congrArg RepCall.sponsor linked
  have token : call.token = ctx.universeRep := congrArg RepCall.token linked
  have distinct : call.sponsor ≠ call.escrow :=
    sponsor.symm ▸ created_distinct attempt ctx.sender call.escrow (active attempt origin) created
  obtain ⟨eventToken, sender, receiver, value, _, _⟩ := transfer_effect call _ event moved
  obtain ⟨debit, credit, creditFits⟩ := transfer_exact_balances call _ event moved distinct
    (checkpoint_pair_fits call checkpoint distinct)
  refine ⟨eventToken.trans token, sender.trans sponsor, receiver, value, width, ?_,
    fun same => distinct (sender.symm.trans (same.trans receiver)), debit, credit, creditFits⟩
  intro r hr
  obtain ⟨c, actual, _, ha, _, least⟩ := getter_least p u reads m g
  rw [hr] at ha
  cases ha
  have backing := ((least supplied.val).mp enough).2
  have funding := (Inv48.initialRep supplied.val p.val _).mp (Nat.le_refl _)
  exact Nat.le_of_mul_le_mul_right (Nat.le_trans backing funding) (by decide)

end Inv48.SuccessfulQuote
