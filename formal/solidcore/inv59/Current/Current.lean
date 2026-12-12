import InstalledPayments

namespace Inv59Current
open Inv59Installation Inv59EntryReads Inv59CanonicalDelivery Inv59ServiceWrites
  Inv59InstalledPayments Inv59.Payout

-- Construction initializes this instance's mapping in the storage projection.
-- Slots outside it are supplied by the surrounding execution.
def constructServices (services : Nat) (words : Storage) : Storage
  | .serviceBurn owner key => if owner = services then 0 else words (.serviceBurn owner key)
  | slot => words slot

inductive StorageEffect (services : Nat) where
  | clear (key : Universe)
  | frame (slot : Slot) (value : Word) (outside : ∀ key, slot ≠ .serviceBurn services key)
  | sequence (first second : StorageEffect services)
  | rollback (attempt : StorageEffect services)

def applyEffect {services : Nat} (words : Storage) : StorageEffect services → Storage
  | .clear key => put words (.serviceBurn services key.val) 0
  | .frame slot value _ => put words slot value
  | .sequence first second => applyEffect (applyEffect words first) second
  | .rollback _ => words

inductive OpeningHistory (h : CreationHistory) : Checkpoint → Storage → Prop where
  | constructed (atCreation : checkpoint.chainId = h.deployment.chainId)
      (creationBlock : checkpoint.blockHash = h.deployment.creationBlock) (words : Storage) :
      OpeningHistory h checkpoint (constructServices h.setup.servicesCreated.val words)
  | committed (before : OpeningHistory h previous words)
      (effect : StorageEffect h.setup.servicesCreated.val) :
      OpeningHistory h checkpoint (applyEffect words effect)

theorem effect_history (effect : StorageEffect services)
    (history : ServicesBurnHistory (fun key => (words (.serviceBurn services key)).val)) :
    ServicesBurnHistory (fun key => (applyEffect words effect (.serviceBurn services key)).val) := by
  induction effect generalizing words with
  | clear selected =>
      have projected : (fun key => (applyEffect (services := services) words (.clear selected)
          (.serviceBurn services key)).val) =
          put (fun key => (words (.serviceBurn services key)).val) selected.val 0 := by
        funext key
        by_cases same : key = selected.val <;> simp [applyEffect, put, same]
      rw [projected]
      exact .clear history
  | frame slot value outside =>
      have projected : (fun key => (applyEffect words (.frame slot value outside)
          (.serviceBurn services key)).val) = fun key => (words (.serviceBurn services key)).val := by
        funext key
        simp [applyEffect, put, Ne.symm (outside key)]
      rw [projected]
      exact history
  | sequence first second firstIH secondIH => exact secondIH (firstIH history)
  | rollback attempt => exact history

theorem projected_history (history : OpeningHistory h checkpoint words) :
    ServicesBurnHistory (fun key => (words (.serviceBurn h.setup.servicesCreated.val key)).val) := by
  induction history with
  | constructed => simpa [constructServices] using ServicesBurnHistory.initialized
  | committed _ effect ih => exact effect_history effect ih

theorem positive_opening_impossible {f : Frame} (history : OpeningHistory h f.checkpoint f.words)
    (positive : 0 < (f.words (.serviceBurn h.setup.servicesCreated.val key)).val) : False := by
  have empty := services_history_empty (projected_history history) key
  omega

theorem installed_history (atCall : PaymentAt h runtime modules f)
    (history : OpeningHistory h f.checkpoint f.words) :
    ServicesBurnHistory (opening h f).queues.serviceBurn := by
  change ServicesBurnHistory (fun key => (f.words (.serviceBurn (custody h).services key)).val)
  rw [(installed_custody atCall).1]
  exact projected_history history

theorem fresh_services_zero (atCall : PaymentAt h runtime modules f)
    (history : OpeningHistory h f.checkpoint f.words) (key : Nat) :
    (opening h f).queues.serviceBurn key = 0 :=
  services_history_empty (installed_history atCall history) key

-- The decoded key is arbitrary, so this also covers keys untouched since creation.
theorem public_services_flush (atCall : PaymentAt h runtime modules f)
    (history : OpeningHistory h f.checkpoint f.words) (dispatch : f.invocation = .servicesFlushBurn selected) :
    executePayment h f = some
      (⟨0, burnAddress, (opening h f).queues, []⟩, opening h f) :=
  reachable_services_burn atCall dispatch (installed_history atCall history)

def capitalResult (h : CreationHistory) (f : Frame) : Readout :=
  let s := (opening h f).queues
  let ledger := f.call.receiver.val
  ⟨s.localBurn ledger, burnAddress,
    afterFunding ledger {s with localBurn := put s.localBurn ledger 0},
    ledgerFundingTrace (custody h) ledger s ++ [⟨ledger, burnAddress, s.localBurn ledger⟩]⟩

-- Selected installed ledger, observed at completed call boundaries. A timed
-- checkpoint can run while Services has posted the outer resolution credit
-- and Capital has yet to record it. Keep the two words independent here.
inductive TimedCredits : Nat → Nat → Nat → Nat → Prop where
  | empty : TimedCredits a m a m
  | credit : TimedCredits a m b n → b + x < 2^256 → n + x < 2^256 →
      TimedCredits a m (b + x) (n + x)

theorem timed_difference (credits : TimedCredits a m b n) : b + m = n + a := by
  induction credits <;> omega

inductive AssignmentHistory : Nat → Nat → Prop where
  | constructed : AssignmentHistory 0 0
  | timed : AssignmentHistory a m → TimedCredits a m b n → AssignmentHistory b n
  | resolution : AssignmentHistory a m → a + x < 2^256 →
      TimedCredits (a + x) m b n → n + x < 2^256 → AssignmentHistory b (n + x)
  | withdrawal : AssignmentHistory a m → m ≠ 0 → a ≠ 0 → AssignmentHistory 0 0
  | rollback : AssignmentHistory a m → AssignmentHistory a m

theorem assignment_equal (history : AssignmentHistory a m) : a = m := by
  induction history with
  | constructed => rfl
  | timed _ credits ih => have := timed_difference credits; omega
  | resolution _ _ credits _ ih => have := timed_difference credits; omega
  | withdrawal => rfl
  | rollback _ ih => exact ih

theorem nested_assignment : AssignmentHistory 9 9 := by
  apply AssignmentHistory.resolution (x := 6) AssignmentHistory.constructed (by decide)
  · exact TimedCredits.credit (x := 3) TimedCredits.empty (by decide) (by decide)
  · decide

theorem capital_flush_retry (atCall : PaymentAt h runtime modules f)
    (history : OpeningHistory h f.checkpoint f.words) (dispatch : f.invocation = .ledgerFlushBurn)
    (positive : (opening h f).queues.localBurn f.call.receiver.val ≠ 0)
    (assignment : AssignmentHistory ((opening h f).queues.capital f.call.receiver.val)
      ((opening h f).queues.localService f.call.receiver.val))
    (atRetry : RetryAt h retryRuntime modules f retryFrame)
    (sameCall : retryFrame.call = f.call) (sameSelector : retryFrame.invocation = f.invocation)
    (sameQueues : (opening {h with through := retryFrame.checkpoint} retryFrame).queues =
      (opening h f).queues)
    (funded : sends (opening h f).balances (ledgerFundingTrace (custody h)
      f.call.receiver.val (opening h f).queues) = some mid)
    (refused : send mid ⟨f.call.receiver.val, burnAddress,
      (opening h f).queues.localBurn f.call.receiver.val⟩ = none)
    (resumed : sends (opening {h with through := retryFrame.checkpoint} retryFrame).balances
      (capitalResult h f).trace = some after) :
    (∀ key, (opening h f).queues.serviceBurn key = 0) ∧
    executePayment h f = none ∧
    commit (opening h f) ((executePayment h f).map Prod.snd) = opening h f ∧
    executePayment {h with through := retryFrame.checkpoint} retryFrame =
      some (capitalResult h f, ⟨(capitalResult h f).queues, after, (capitalResult h f).trace⟩) ∧
    (∀ key, (capitalResult h f).queues.serviceBurn key = 0) ∧
    (capitalResult h f).queues.localBurn f.call.receiver.val = 0 ∧
    ∀ a, after a + outgoing a (capitalResult h f).trace =
      (opening {h with through := retryFrame.checkpoint} retryFrame).balances a +
        incoming a (capitalResult h f).trace := by
  have assigned : (opening h f).queues.localService f.call.receiver.val ≠ 0 →
      (opening h f).queues.capital f.call.receiver.val ≠ 0 := by
    rw [assignment_equal assignment]
    exact id
  have read : readPayment h f = some (capitalResult h f) := by
    simpa [positive, capitalResult] using ledger_burn_read atCall dispatch (fun _ => assigned)
  have fundingPositive : ∀ p ∈ ledgerFundingTrace (custody h) f.call.receiver.val
      (opening h f).queues, p.amount ≠ 0 :=
    fun _ member => ledger_funding_positive assigned member
  have tracePositive : ∀ p ∈ (capitalResult h f).trace, p.amount ≠ 0 :=
    payout_trace_positive fundingPositive positive
  have failed : sends (opening h f).balances (capitalResult h f).trace = none := by
    rw [sends_eq_writes tracePositive]
    have fundingWrites := (sends_eq_writes fundingPositive).symm.trans funded
    have finalWrite := (send_eq_write positive).symm.trans refused
    simp [capitalResult, writes_append, fundingWrites, writes, finalWrite]
  obtain ⟨failure, restored, retry, balance⟩ :=
    installed_retry_at atCall atRetry sameCall sameSelector sameQueues read tracePositive failed resumed
  have zero := fresh_services_zero atCall history
  refine ⟨zero, failure, restored, retry, ?_, ?_, balance⟩
  · intro key
    by_cases empty : (opening h f).queues.localService f.call.receiver.val = 0 <;>
      simpa [capitalResult, afterFunding, empty] using zero key
  · by_cases empty : (opening h f).queues.localService f.call.receiver.val = 0 <;>
      simp [capitalResult, afterFunding, empty, put]

#print axioms effect_history
#print axioms projected_history
#print axioms positive_opening_impossible
#print axioms installed_history
#print axioms fresh_services_zero
#print axioms public_services_flush
#print axioms timed_difference
#print axioms assignment_equal
#print axioms nested_assignment
#print axioms capital_flush_retry
end Inv59Current
