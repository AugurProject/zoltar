import InstalledPayments

namespace Inv59InstalledPayments.Examples
open Inv59Installation Inv59EntryReads Inv59CanonicalDelivery Inv59ServiceWrites Inv59.Payout

private def setup : Setup :=
  ⟨1, 0, 20, 33, 21, 22, 34, 23, 24, 25, 2, 3, 26, 27, 28, 29, 30⟩

private def origin : CapitalCreation := ⟨4, 5, 31⟩
private def child : CapitalCreation := ⟨6, 7, 32⟩
private def before : Registry := fun _ => none

-- Supplied independently of the replay function.
private def observed : Observed where
  shared :=
    ⟨⟨1, 21⟩, ⟨1, 22⟩, ⟨1, 34⟩, ⟨1, 23⟩, ⟨1, 25⟩, 30, 2, 3, 1, 1,
      20, 20, ⟨1, 3⟩, 26, 2, 0, 27, 1, 29⟩
  origin := ⟨⟨1, 23⟩, ⟨1, 24⟩, 27, 28, 0, 31, 4, ⟨24, 5⟩, ⟨1, 4⟩, 2, 5, 30, (0, 4)⟩
  childPrepare := ⟨⟨30, 1⟩, ⟨0, 3⟩⟩
  childIdRead := ⟨⟨⟨1, 33⟩, ⟨0, 3⟩⟩, 1⟩
  originAfterSetup := some 4
  childBeforePrepare := none
  child := ⟨⟨1, 23⟩, ⟨1, 24⟩, 27, 28, 1, 32, 6, ⟨24, 7⟩, ⟨1, 6⟩, 2, 7, 30, (1, 6)⟩
  beginImport := ⟨1, 6⟩
  originLookup := some 4
  childLookup := some 6

theorem origin_and_child : Installed setup ⟨0, 3⟩ origin child before observed :=
  ⟨rfl, by decide, rfl, by decide, by decide, by decide, rfl⟩

private def checkpoint : Checkpoint := ⟨1, 4, 5, 6⟩

private def history : CreationHistory :=
  ⟨⟨1, 2, 3, 0, 1⟩, checkpoint, setup, ⟨0, 3⟩, origin, child, before, observed⟩

-- Synthetic identities exercise the equalities. These are fixture data.
private def moduleCode (_ : Address) : String := "01"

private def snapshot : RuntimeSnapshot where
  deployment := history.deployment
  checkpoint := checkpoint
  code address :=
    if address = 20 then some compiledWeth
    else if address = 4 then some (ledgerRuntime setup 0 origin)
    else if address = 5 then some (indexRuntime setup origin)
    else if address = 6 then some (ledgerRuntime setup 1 child)
    else if address = 7 then some (indexRuntime setup child)
    else some (moduleCode address)

theorem fixture_correspondence : Corresponds history snapshot checkpoint moduleCode := by
  refine ⟨rfl, rfl, rfl, rfl, rfl, ?_, rfl, rfl, rfl, rfl, rfl⟩
  intro address member
  simp [history, setup, moduleAddresses] at member
  rcases member with h | h | h | h | h | h | h | h | h | h | h | h | h | h | h <;>
    subst address <;> decide

private def words : Storage
  | .assigned 2 6 => 9
  | .assigned 2 4 => 20
  | .localService 6 => 8
  | .localService 4 => 23
  | .localBurn 6 => 10
  | .localBurn 4 => 19
  | .settlementFees 3 => 12
  | _ => 0

private def seeded : Storage
  | .serviceBurn 2 1 => 13
  | .serviceBurn 2 0 => 7
  | slot => words slot

private def tokenBalances (settlement ledger services : Nat) : TokenBalances :=
  fun token account =>
    if token ≠ 20 then 0
    else if account = 3 then settlement
    else if account = 6 then ledger
    else if account = 2 then services
    else if account = 31 then 23 else 0

private def withdrawal : Frame :=
  ⟨checkpoint, ⟨6, 2⟩, .withdrawCapitalCash, words, tokenBalances 12 0 0⟩

private def ledgerBurn : Frame :=
  ⟨checkpoint, ⟨99, 6⟩, .ledgerFlushBurn, words, tokenBalances 12 0 0⟩

private def servicesBurn : Frame :=
  ⟨checkpoint, ⟨99, 2⟩, .servicesFlushBurn 1, words, tokenBalances 12 0 0⟩

private def seededBurn : Frame := {servicesBurn with words := seeded}

private def inspect (ledger : Nat) (r : Readout × Committed) :=
  let (r, s) := r
  (r.amount, r.recipient, s.trace.map (fun (p : Payment) => (p.sender, p.recipient, p.amount)),
    s.queues.settlementFees, s.queues.capital 4, s.queues.capital 6,
    s.queues.localService 4, s.queues.localService 6, s.queues.localBurn 4,
    s.queues.localBurn 6, s.queues.serviceBurn 0, s.queues.serviceBurn 1,
    s.balances 3, s.balances 2, s.balances ledger, s.balances burnAddress, s.balances 31)

theorem assignment_delivery :
    (executePayment history withdrawal).map (inspect 6) =
      some (9, 6, [(3, 2, 12), (2, 6, 9)], 0, 20, 0, 23, 8, 19, 10, 0, 0, 0, 3, 9, 0, 23) := by
  have bound : PaymentAt history snapshot moduleCode withdrawal :=
    ⟨origin_and_child, fixture_correspondence, rfl⟩
  have read := withdrawal_read bound rfl (by decide)
  have success := (installed_delivery bound read (by decide) rfl).1
  rw [success]
  rfl

private def later : Checkpoint := {checkpoint with step := 7}

private theorem distinct_steps : later ≠ checkpoint :=
  fun eq => (by decide : (7 : Nat) ≠ 6) (congrArg Checkpoint.step eq)

private def laterSnapshot : RuntimeSnapshot := {snapshot with checkpoint := later}

private theorem later_correspondence :
    Corresponds {history with through := later} laterSnapshot later moduleCode :=
  {fixture_correspondence with historyThrough := rfl, atCheckpoint := rfl}

private def shortWithdrawal : Frame := {withdrawal with balances := tokenBalances 8 0 0}

private def withdrawalRetry : Frame := {withdrawal with checkpoint := later}

theorem assignment_retry :
    executePayment history shortWithdrawal = none ∧
    commit (opening history shortWithdrawal) ((executePayment history shortWithdrawal).map Prod.snd) =
      opening history shortWithdrawal ∧
    (executePayment {history with through := later} withdrawalRetry).map (inspect 6) =
      some (9, 6, [(3, 2, 12), (2, 6, 9)], 0, 20, 0, 23, 8, 19, 10, 0, 0, 0, 3, 9, 0, 23) := by
  have bound : PaymentAt history snapshot moduleCode shortWithdrawal :=
    ⟨origin_and_child, fixture_correspondence, rfl⟩
  have retryBound : PaymentAt {history with through := later} laterSnapshot moduleCode withdrawalRetry :=
    ⟨origin_and_child, later_correspondence, rfl⟩
  have read := withdrawal_read bound rfl (by decide)
  obtain ⟨failure, restored, delivered, _⟩ :=
    installed_retry_at (retryFrame := withdrawalRetry) bound ⟨retryBound, distinct_steps⟩ rfl rfl rfl read (by decide) rfl rfl
  exact ⟨failure, restored, congrArg (Option.map (inspect 6)) delivered⟩

private def ledgerRetry : Frame :=
  {ledgerBurn with checkpoint := later, balances := tokenBalances 12 1 0}

theorem ledger_burn_retry :
    executePayment history ledgerBurn = none ∧
    commit (opening history ledgerBurn) ((executePayment history ledgerBurn).map Prod.snd) =
      opening history ledgerBurn ∧
    (executePayment {history with through := later} ledgerRetry).map (inspect 6) =
      some (10, burnAddress, [(3, 2, 12), (2, 6, 9), (6, burnAddress, 10)],
        0, 20, 0, 23, 0, 19, 0, 0, 0, 0, 3, 0, 10, 23) := by
  have bound : PaymentAt history snapshot moduleCode ledgerBurn :=
    ⟨origin_and_child, fixture_correspondence, Or.inr rfl⟩
  have retryBound : PaymentAt {history with through := later} laterSnapshot moduleCode ledgerRetry :=
    ⟨origin_and_child, later_correspondence, Or.inr rfl⟩
  have read := ledger_burn_read bound rfl (fun _ _ => by decide)
  have nonzero : (opening history ledgerBurn).queues.localBurn ledgerBurn.call.receiver.val ≠ 0 := by decide
  simp only [nonzero, ite_false] at read
  have aborted := installed_failure_after_funding
    (funding := [⟨3, 2, 12⟩, ⟨2, 6, 9⟩]) (payment := ⟨6, burnAddress, 10⟩)
    bound read rfl (by decide) (by decide) rfl rfl
  have retried := installed_retry_at (retryFrame := ledgerRetry)
    bound ⟨retryBound, distinct_steps⟩ rfl rfl rfl read (by decide) rfl rfl
  exact ⟨aborted.1, aborted.2, congrArg (Option.map (inspect 6)) retried.2.2.1⟩

theorem empty_services_burn :
    executePayment history servicesBurn =
      some (⟨0, burnAddress, (opening history servicesBurn).queues, []⟩, opening history servicesBurn) :=
  reachable_services_burn ⟨origin_and_child, fixture_correspondence, rfl⟩ rfl
    ServicesBurnHistory.initialized

theorem seeded_services_burn_unreachable :
    ¬ ServicesBurnHistory (opening history seededBurn).queues.serviceBurn := by
  intro reachable
  exact (by decide : (13 : Nat) ≠ 0) (services_history_empty reachable 1)

private def servicesRetry : Frame :=
  {seededBurn with checkpoint := later, balances := tokenBalances 12 0 1}

theorem seeded_services_burn_retry :
    executePayment history seededBurn = none ∧
    (executePayment {history with through := later} servicesRetry).map (inspect 6) =
      some (13, burnAddress, [(3, 2, 12), (2, burnAddress, 13)],
        0, 20, 9, 23, 8, 19, 10, 7, 0, 0, 0, 0, 13, 23) := by
  have bound : PaymentAt history snapshot moduleCode seededBurn :=
    ⟨origin_and_child, fixture_correspondence, rfl⟩
  have retryBound : PaymentAt {history with through := later} laterSnapshot moduleCode servicesRetry :=
    ⟨origin_and_child, later_correspondence, rfl⟩
  have read := services_burn_read bound rfl
  obtain ⟨failure, _, delivered, _⟩ :=
    installed_retry_at (retryFrame := servicesRetry) bound ⟨retryBound, distinct_steps⟩ rfl rfl rfl read (by decide) rfl rfl
  exact ⟨failure, congrArg (Option.map (inspect 6)) delivered⟩

theorem wrong_services_target :
    ¬ PaymentAt history snapshot moduleCode {withdrawal with call := ⟨6, 3⟩} :=
  fun bound => (by decide : (3 : Address) ≠ 2) bound.addressed

theorem wrong_ledger_target :
    ¬ PaymentAt history snapshot moduleCode {ledgerBurn with call := ⟨99, 7⟩} := by
  intro bound
  rcases bound.addressed with wrong | wrong
  · exact (by decide : (4 : Address) ≠ 7) (Option.some.inj wrong)
  · exact (by decide : (6 : Address) ≠ 7) (Option.some.inj wrong)

theorem wrong_checkpoint :
    (¬ PaymentAt history snapshot moduleCode ledgerRetry) ∧
    PaymentAt history snapshot moduleCode {ledgerRetry with checkpoint := checkpoint} ∧
    ¬ RetryAt history snapshot moduleCode ledgerBurn
      {ledgerRetry with checkpoint := checkpoint} := by
  constructor
  · intro bound
    exact (by decide : (6 : Nat) ≠ 7) (congrArg Checkpoint.step bound.corresponds.atCheckpoint)
  · exact ⟨⟨origin_and_child, fixture_correspondence, Or.inr rfl⟩, fun reused => reused.2 rfl⟩

#print axioms origin_and_child
#print axioms fixture_correspondence
#print axioms assignment_delivery
#print axioms later_correspondence
#print axioms assignment_retry
#print axioms ledger_burn_retry
#print axioms empty_services_burn
#print axioms seeded_services_burn_unreachable
#print axioms seeded_services_burn_retry
#print axioms wrong_services_target
#print axioms wrong_ledger_target
#print axioms distinct_steps
#print axioms wrong_checkpoint
end Inv59InstalledPayments.Examples
