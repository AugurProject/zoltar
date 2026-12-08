import Installation

namespace Inv59InstalledPayments
open Inv59Installation Inv59EntryReads Inv59CanonicalDelivery Inv59ServiceWrites Inv59.Payout

inductive Invocation where
  | withdrawCapitalCash
  | ledgerFlushBurn
  | servicesFlushBurn (universeId : Universe)

structure Frame where
  checkpoint : Checkpoint
  call : Call
  invocation : Invocation
  words : Storage
  balances : TokenBalances

def Addressed (h : CreationHistory) (f : Frame) : Prop :=
  match f.invocation with
  | .ledgerFlushBurn =>
    h.observed.originLookup = some f.call.receiver ∨ h.observed.childLookup = some f.call.receiver
  | .withdrawCapitalCash | .servicesFlushBurn _ => f.call.receiver = h.observed.shared.poolServices

structure PaymentAt (h : CreationHistory) (runtime : RuntimeSnapshot)
    (modules : Address → String) (f : Frame) : Prop where
  installed : Installed h.setup h.args h.origin h.child h.before h.observed
  corresponds : Corresponds h runtime f.checkpoint modules
  addressed : Addressed h f

def custody (h : CreationHistory) : Custody :=
  (endpoints h.observed.shared h.observed.origin).custody

def opening (h : CreationHistory) (f : Frame) : Committed :=
  ⟨decode (custody h) f.words, f.balances h.observed.shared.poolCollateral, []⟩

def entry (f : Frame) : Entry :=
  match f.invocation with
  | .withdrawCapitalCash => .withdraw f.call.caller.val
  | .ledgerFlushBurn => .flushLedger f.call.receiver.val
  | .servicesFlushBurn u => .flushServices u.val

def readPayment (h : CreationHistory) (f : Frame) : Option Readout :=
  readEntry (custody h) (opening h f).queues (entry f)

def executePayment (h : CreationHistory) (f : Frame) : Option (Readout × Committed) :=
  executeEntry (custody h) (opening h f) (entry f)

theorem installed_custody (atCall : PaymentAt h runtime modules f) :
    custody h = ⟨h.setup.settlementCreated.val, h.setup.servicesCreated.val⟩ ∧
    h.observed.shared.poolCollateral = h.setup.configuredToken ∧
    h.observed.shared.settlementCollateral = h.setup.configuredToken ∧
    h.observed.shared.settlementAllowed = h.setup.servicesCreated := by
  obtain ⟨_, _, _, _, _, _, replayed⟩ := atCall.installed
  rw [show custody h = (endpoints h.observed.shared h.observed.origin).custody from rfl, replayed]
  exact ⟨rfl, rfl, rfl, rfl⟩

theorem installed_ledger (atCall : PaymentAt h runtime modules f)
    (invocation : f.invocation = .ledgerFlushBurn) :
    (f.call.receiver = h.origin.ledgerCreated ∧ h.observed.origin.ledgerUniverseRead = h.setup.origin) ∨
    (f.call.receiver = h.child.ledgerCreated ∧
      h.observed.child.ledgerUniverseRead = h.observed.childIdRead.returned) := by
  have addressed := atCall.addressed
  simp only [Addressed, invocation] at addressed
  have registry := installed_registry atCall.installed
  have ends := installed_endpoints atCall.installed
  rcases addressed with origin | child
  · exact Or.inl ⟨(Option.some.inj (origin.symm.trans registry.2.2.1)).trans
      (congrArg Endpoints.ledger ends.1), ends.2.2.1⟩
  · exact Or.inr ⟨(Option.some.inj (child.symm.trans registry.2.2.2.1)).trans
      (congrArg Endpoints.ledger ends.2.1), ends.2.2.2.1⟩

theorem withdrawal_read (_atCall : PaymentAt h runtime modules f)
    (invocation : f.invocation = .withdrawCapitalCash)
    (positive : (opening h f).queues.capital f.call.caller.val ≠ 0) :
    let s := (opening h f).queues
    let c := custody h
    let caller := f.call.caller.val
    readPayment h f = some ⟨s.capital caller, caller,
      {s with capital := put s.capital caller 0, settlementFees := 0},
      settlementTrace c s ++ [assignedPayment c caller s]⟩ := by
  simpa only [readPayment, entry, invocation, readEntry] using assigned_exact (c := custody h) positive

theorem empty_withdrawal (_atCall : PaymentAt h runtime modules f)
    (invocation : f.invocation = .withdrawCapitalCash)
    (empty : (opening h f).queues.capital f.call.caller.val = 0) :
    executePayment h f = none := by
  simp [executePayment, executeEntry, entry, invocation, readEntry, assigned, empty]

theorem ledger_burn_read (_atCall : PaymentAt h runtime modules f)
    (invocation : f.invocation = .ledgerFlushBurn)
    (assignedCash : (opening h f).queues.localBurn f.call.receiver.val ≠ 0 →
      (opening h f).queues.localService f.call.receiver.val ≠ 0 →
      (opening h f).queues.capital f.call.receiver.val ≠ 0) :
    let s := (opening h f).queues
    let c := custody h
    let ledger := f.call.receiver.val
    let amount := s.localBurn ledger
    let cleared := {s with localBurn := put s.localBurn ledger 0}
    readPayment h f =
      if amount = 0 then some ⟨0, burnAddress, cleared, []⟩
      else some ⟨amount, burnAddress, afterFunding ledger cleared,
        ledgerFundingTrace c ledger s ++ [⟨ledger, burnAddress, amount⟩]⟩ := by
  by_cases zero : (opening h f).queues.localBurn f.call.receiver.val = 0
  · simp [readPayment, entry, invocation, readEntry, ledgerSend, zero]
  · simpa only [readPayment, entry, invocation] using ledger_burn_exact (c := custody h) (assignedCash zero)

theorem services_burn_read (_atCall : PaymentAt h runtime modules f)
    (invocation : f.invocation = .servicesFlushBurn u) :
    let s := (opening h f).queues
    let c := custody h
    let amount := s.serviceBurn u.val
    let cleared := {s with serviceBurn := put s.serviceBurn u.val 0}
    readPayment h f =
      if amount = 0 then some ⟨0, burnAddress, cleared, []⟩
      else some ⟨amount, burnAddress, {cleared with settlementFees := 0},
        settlementTrace c s ++ [⟨c.services, burnAddress, amount⟩]⟩ := by
  simpa only [readPayment, entry, invocation] using
    services_burn_exact (c := custody h) (s := (opening h f).queues) (universeId := u.val)

theorem installed_plan (_atCall : PaymentAt h runtime modules f) :
    (readPayment h f).map Readout.planned =
      plan (custody h) (opening h f).queues (route (entry f)) :=
  plan_from_reads

theorem installed_execution (_atCall : PaymentAt h runtime modules f) :
    (executePayment h f).map Prod.snd =
      executeCanonical (custody h) (opening h f) (route (entry f)) :=
  execute_from_reads

theorem installed_delivery (_atCall : PaymentAt h runtime modules f)
    (read : readPayment h f = some result)
    (positive : ∀ p ∈ result.trace, p.amount ≠ 0)
    (delivered : sends (opening h f).balances result.trace = some after) :
    executePayment h f = some (result, ⟨result.queues, after, result.trace⟩) ∧
    (∀ a, after a + outgoing a result.trace = (opening h f).balances a + incoming a result.trace) ∧
    (∀ a, (∀ p ∈ result.trace, a ≠ p.sender ∧ a ≠ p.recipient) →
      after a = (opening h f).balances a) := by
  have writesOK := (sends_eq_writes positive).symm.trans delivered
  simp only [readPayment] at read
  exact ⟨by simp [executePayment, executeEntry, read, delivered],
    writes_balance writesOK, fun _ untouched => balance_neighbor positive untouched delivered⟩

theorem installed_payout (atCall : PaymentAt h runtime modules f)
    (read : readPayment h f = some result)
    (trace : result.trace = funding ++ [payment])
    (fundingPositive : ∀ p ∈ funding, p.amount ≠ 0) (positive : payment.amount ≠ 0)
    (funded : sends (opening h f).balances funding = some mid)
    (delivered : send mid payment = some after) :
    (executePayment h f).map Prod.snd = some ⟨result.queues, after, result.trace⟩ ∧
    after payment.recipient = mid payment.recipient + payment.amount ∧
    after payment.sender + payment.amount = mid payment.sender := by
  rw [installed_execution atCall]
  exact payout_from_reads read trace fundingPositive positive funded delivered

theorem installed_failure_after_funding (atCall : PaymentAt h runtime modules f)
    (read : readPayment h f = some result)
    (trace : result.trace = funding ++ [payment])
    (fundingPositive : ∀ p ∈ funding, p.amount ≠ 0) (positive : payment.amount ≠ 0)
    (funded : sends (opening h f).balances funding = some mid)
    (refused : send mid payment = none) :
    executePayment h f = none ∧
    commit (opening h f) ((executePayment h f).map Prod.snd) = opening h f := by
  have planned := (installed_plan atCall).symm
  rw [read] at planned
  have planOK := (show plan (custody h) (opening h f).queues (route (entry f)) =
      some (result.queues, funding ++ [payment]) by
    simpa only [Option.map_some, Readout.planned, trace] using planned)
  have failure := (canonical_failure_after_funding planOK fundingPositive positive funded refused).1
  have mapped := (installed_execution atCall).trans failure
  cases run : executePayment h f with
  | none => exact ⟨rfl, rfl⟩
  | some result => simp [run] at mapped

theorem installed_retry (atCall : PaymentAt h runtime modules f)
    (read : readPayment h f = some result)
    (positive : ∀ p ∈ result.trace, p.amount ≠ 0)
    (failed : sends (opening h f).balances result.trace = none)
    (resumed : sends retryBalances result.trace = some after) :
    let before := opening h f
    let failure := executePayment h f
    let restored := commit before (failure.map Prod.snd)
    failure = none ∧ restored = {before with trace := []} ∧
    executeEntry (custody h) {restored with balances := retryBalances} (entry f) =
      some (result, ⟨result.queues, after, result.trace⟩) ∧
    ∀ a, after a + outgoing a result.trace = retryBalances a + incoming a result.trace := by
  obtain ⟨failure, restored, retry⟩ := retry_from_reads read failed resumed
  have planned := (installed_plan atCall).symm
  rw [read] at planned
  exact ⟨failure, restored, retry, (rollback_retry planned positive failed resumed).2.2.2⟩

def RetryAt (h : CreationHistory) (runtime : RuntimeSnapshot)
    (modules : Address → String) (original retry : Frame) : Prop :=
  PaymentAt {h with through := retry.checkpoint} runtime modules retry ∧
  retry.checkpoint ≠ original.checkpoint

-- A later invocation brings its own checkpoint and runtime evidence. Only
-- the installation data and the restored queue projection are carried over.
theorem installed_retry_at (atCall : PaymentAt h runtime modules f)
    (atRetry : RetryAt h retryRuntime modules f retryFrame)
    (sameCall : retryFrame.call = f.call) (sameSelector : retryFrame.invocation = f.invocation)
    (sameQueues : (opening {h with through := retryFrame.checkpoint} retryFrame).queues =
      (opening h f).queues)
    (read : readPayment h f = some result)
    (positive : ∀ p ∈ result.trace, p.amount ≠ 0)
    (failed : sends (opening h f).balances result.trace = none)
    (resumed : sends (opening {h with through := retryFrame.checkpoint} retryFrame).balances
      result.trace = some after) :
    executePayment h f = none ∧
    commit (opening h f) ((executePayment h f).map Prod.snd) = opening h f ∧
    executePayment {h with through := retryFrame.checkpoint} retryFrame =
      some (result, ⟨result.queues, after, result.trace⟩) ∧
    ∀ a, after a + outgoing a result.trace =
      (opening {h with through := retryFrame.checkpoint} retryFrame).balances a +
        incoming a result.trace := by
  have sameEntry : entry retryFrame = entry f := by simp [entry, sameCall, sameSelector]
  have retryRead : readPayment {h with through := retryFrame.checkpoint} retryFrame = some result := by
    simpa only [readPayment, sameQueues, sameEntry] using! read
  obtain ⟨failure, restored, _, _⟩ := installed_retry atCall read positive failed resumed
  obtain ⟨success, effects, _⟩ := installed_delivery atRetry.1 retryRead positive resumed
  exact ⟨failure, restored, success, effects⟩

-- Source writer census: other steps leave this projection unchanged.
inductive ServicesBurnHistory : (Nat → Nat) → Prop where
  | initialized : ServicesBurnHistory (fun _ => 0)
  | clear : ServicesBurnHistory queue → ServicesBurnHistory (put queue key 0)

theorem services_history_empty (reachable : ServicesBurnHistory queue) (key : Nat) :
    queue key = 0 := by
  induction reachable with
  | initialized => rfl
  | @clear queue selected _ ih =>
    by_cases same : key = selected <;> simp [put, same, ih]

theorem reachable_services_burn (atCall : PaymentAt h runtime modules f)
    (invocation : f.invocation = .servicesFlushBurn u)
    (reachable : ServicesBurnHistory (opening h f).queues.serviceBurn) :
    executePayment h f = some
      (⟨0, burnAddress, (opening h f).queues, []⟩, opening h f) := by
  have everyZero := services_history_empty reachable
  have unchanged : put (opening h f).queues.serviceBurn u.val 0 =
      (opening h f).queues.serviceBurn := by
    funext k
    simp [put, everyZero]
  have read := services_burn_read atCall invocation
  simp only [everyZero, unchanged] at read
  simp only [readPayment] at read
  simp [executePayment, executeEntry, read, sends]
  rfl

#print axioms installed_custody
#print axioms installed_ledger
#print axioms withdrawal_read
#print axioms empty_withdrawal
#print axioms ledger_burn_read
#print axioms services_burn_read
#print axioms installed_plan
#print axioms installed_execution
#print axioms installed_delivery
#print axioms installed_payout
#print axioms installed_failure_after_funding
#print axioms installed_retry
#print axioms installed_retry_at
#print axioms services_history_empty
#print axioms reachable_services_burn
end Inv59InstalledPayments
