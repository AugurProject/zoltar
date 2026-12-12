import Delivery

namespace Inv59EntryReads
open Inv59.Payout Inv59ServiceWrites Inv59CanonicalDelivery

-- Logical storage keys after ABI decoding and Solidity storage addressing.
-- The ledger component of index keys names the index installed for that ledger.
inductive Slot where
  | assigned (services ledger : Nat)
  | serviceBurn (services universeId : Nat)
  | localBurn (ledger : Nat)
  | localService (ledger : Nat)
  | settlementFees (settlement : Nat)
  | reportOwner (ledger : Nat)
  | ownerFees (ledger owner : Nat)
  | ownerPosition (ledger owner : Nat)
  | positionNode (ledger position : Nat)
  | leafFees (ledger node : Nat)
  deriving DecidableEq

abbrev Word := Fin (2 ^ 256)
abbrev Storage := Slot → Word

def decode (c : Custody) (words : Storage) : State :=
  ⟨fun ledger => words (.assigned c.services ledger),
    fun universeId => words (.serviceBurn c.services universeId),
    fun ledger => words (.localBurn ledger),
    fun ledger => words (.localService ledger),
    words (.settlementFees c.settlement),
    fun (ledger, owner) => words (.ownerFees ledger owner),
    fun (ledger, owner) => words (.ownerPosition ledger owner),
    fun (ledger, position) => words (.positionNode ledger position),
    fun (ledger, node) => words (.leafFees ledger node)⟩

inductive Entry where
  | withdraw (caller : Nat)
  | claim (ledger caller reportOwner recipient : Nat)
  | flushLedger (ledger : Nat)
  | flushServices (universeId : Nat)

def claimFromStorage (words : Storage) (ledger caller recipient : Nat) : Entry :=
  .claim ledger caller (words (.reportOwner ledger)) recipient

def capitalOwner (ledger caller reportOwner : Nat) : Nat :=
  if caller = ledger ∧ reportOwner ≠ 0 then reportOwner else caller

def route : Entry → Route
  | .withdraw caller => .assigned caller
  | .claim ledger caller reportOwner recipient =>
    .owner ledger (capitalOwner ledger caller reportOwner) recipient
  | .flushLedger ledger => .ledgerBurn ledger
  | .flushServices universeId => .serviceBurn universeId

structure Readout where
  amount : Nat
  recipient : Nat
  queues : State
  trace : List Payment

def Readout.planned (r : Readout) : State × List Payment := (r.queues, r.trace)

def settleFees (c : Custody) (s : State) : State × List Payment :=
  let amount := s.settlementFees
  let cleared := {s with settlementFees := 0}
  (cleared, if amount = 0 then [] else [⟨c.settlement, c.services, amount⟩])

def assigned (c : Custody) (caller : Nat) (s : State) : Option Readout := do
  let amount := s.capital caller
  if amount = 0 then none else
    let cleared := {s with capital := put s.capital caller 0}
    let (funded, funding) := settleFees c cleared
    pure ⟨amount, caller, funded, funding ++ [⟨c.services, caller, amount⟩]⟩

def readFunding (c : Custody) (ledger : Nat) (s : State) : Attempt :=
  if s.localService ledger = 0 then some (s, [])
  else (assigned c ledger {s with localService := put s.localService ledger 0}).map Readout.planned

def ledgerSend (c : Custody) (ledger recipient amount : Nat) (s : State) : Option Readout := do
  if amount = 0 then some ⟨amount, recipient, s, []⟩ else
    let (funded, funding) ← readFunding c ledger s
    pure ⟨amount, recipient, funded, funding ++ [⟨ledger, recipient, amount⟩]⟩

-- The leaf word is read after the successful index touch.
def readOwner (ledger owner : Nat) (s : State) : Option State :=
  let key := (ledger, owner)
  let position := s.positionOf key
  if position = 0 then some s else do
    let leaf := (ledger, s.positionNodes (ledger, position))
    let fees := s.leafFees leaf
    let claimed := {s with leafFees := put s.leafFees leaf 0}
    let total ← checkedAdd (claimed.owners key) fees
    pure {claimed with owners := put claimed.owners key total}

def readEntry (c : Custody) (s : State) : Entry → Option Readout
  | .withdraw caller => assigned c caller s
  | .claim ledger caller reportOwner recipient => do
    if recipient = 0 ∨ recipient = ledger then none else
      let owner := capitalOwner ledger caller reportOwner
      let key := (ledger, owner)
      let settled ← readOwner ledger owner s
      let amount := settled.owners key
      ledgerSend c ledger recipient amount {settled with owners := put settled.owners key 0}
  | .flushLedger ledger =>
    let amount := s.localBurn ledger
    ledgerSend c ledger burnAddress amount {s with localBurn := put s.localBurn ledger 0}
  | .flushServices universeId =>
    let amount := s.serviceBurn universeId
    let cleared := {s with serviceBurn := put s.serviceBurn universeId 0}
    if amount = 0 then some ⟨amount, burnAddress, cleared, []⟩ else
      let (funded, funding) := settleFees c cleared
      some ⟨amount, burnAddress, funded, funding ++ [⟨c.services, burnAddress, amount⟩]⟩

theorem assigned_plan_from_read :
    (assigned c caller s).map Readout.planned = plan c s (.assigned caller) := by
  by_cases zero : s.capital caller = 0
  · simp [assigned, plan, withdrawCapitalCash, zero]
  · rw [assigned_plan zero]
    simp [assigned, zero, settleFees, settlementTrace, assignedPayment, Readout.planned]

theorem funding_plan_from_read :
    readFunding c ledger s = fundLedger accept accept c ledger s := by
  unfold readFunding fundLedger
  split
  · rfl
  · rw [assigned_plan_from_read]
    rfl

theorem ledgerSend_plan_from_read :
    (ledgerSend c ledger recipient amount s).map Readout.planned =
      sendCollateral accept accept accept c ledger recipient amount s := by
  by_cases zero : amount = 0
  · simp [ledgerSend, sendCollateral, zero, Readout.planned]
  · simp only [ledgerSend, sendCollateral, zero, ite_false, record, accept, funding_plan_from_read]
    cases fundLedger accept accept c ledger s <;> rfl

theorem plan_from_reads :
    (readEntry c s entry).map Readout.planned = plan c s (route entry) := by
  cases entry with
  | withdraw caller => exact assigned_plan_from_read
  | flushLedger ledger => exact ledgerSend_plan_from_read
  | flushServices universeId =>
    by_cases zero : s.serviceBurn universeId = 0
    · rw [route, service_burn_empty zero]
      simp [readEntry, zero, Readout.planned]
    · rw [route, service_burn_plan zero]
      simp [readEntry, zero, settleFees, settlementTrace, Readout.planned]
  | claim ledger caller reportOwner recipient =>
    simp only [readEntry, route, plan, claimEarnings]
    split
    · rfl
    · rw [show readOwner ledger (capitalOwner ledger caller reportOwner) s =
        settleOwner ledger (capitalOwner ledger caller reportOwner) s from rfl]
      cases settleOwner ledger (capitalOwner ledger caller reportOwner) s with
      | none => rfl
      | some state => exact ledgerSend_plan_from_read

theorem assigned_exact (nonzero : s.capital caller ≠ 0) :
    assigned c caller s = some ⟨s.capital caller, caller,
      {s with capital := put s.capital caller 0, settlementFees := 0},
      settlementTrace c s ++ [assignedPayment c caller s]⟩ := by
  simp [assigned, nonzero, settleFees, settlementTrace, assignedPayment]

theorem ledgerSend_exact
    (assignedCash : s.localService ledger ≠ 0 → s.capital ledger ≠ 0) :
    ledgerSend c ledger recipient amount s =
      if amount = 0 then some ⟨0, recipient, s, []⟩
      else some ⟨amount, recipient, afterFunding ledger s,
        ledgerFundingTrace c ledger s ++ [⟨ledger, recipient, amount⟩]⟩ := by
  have funded : FundingAccepted accept accept c ledger s :=
    ⟨fun _ _ => rfl, fun pull => ⟨assignedCash pull, rfl⟩⟩
  rw [ledgerSend]
  simp [funding_plan_from_read, funding_succeeds _ _ _ _ _ funded]
  split <;> simp_all

theorem owner_exact (eligible : ¬ (recipient = 0 ∨ recipient = ledger))
    (nominal : materializedAmount ledger (capitalOwner ledger caller reportOwner) s = some amount)
    (assignedCash : s.localService ledger ≠ 0 → s.capital ledger ≠ 0) :
    let owner := capitalOwner ledger caller reportOwner
    let cleared := clearedEntitlement ledger owner s
    readEntry c s (.claim ledger caller reportOwner recipient) =
      if amount = 0 then some ⟨0, recipient, cleared, []⟩
      else some ⟨amount, recipient, afterFunding ledger cleared,
        ledgerFundingTrace c ledger s ++ [⟨ledger, recipient, amount⟩]⟩ := by
  dsimp only
  simp only [readEntry, eligible, ite_false]
  by_cases noPosition : s.positionOf (ledger, capitalOwner ledger caller reportOwner) = 0
  · have stored : s.owners (ledger, capitalOwner ledger caller reportOwner) = amount := by
      simpa [materializedAmount, noPosition] using nominal
    simpa [readOwner, noPosition, clearOwner, clearedEntitlement, stored] using!
      (ledgerSend_exact (c := c) (ledger := ledger) (recipient := recipient) (amount := amount)
        (s := clearOwner ledger (capitalOwner ledger caller reportOwner) s) assignedCash)
  · simp only [materializedAmount, noPosition, ite_false, selectedLeaf] at nominal
    simp [readOwner, noPosition, nominal]
    simpa [clearedEntitlement, clearOwner, noPosition, selectedLeaf] using!
      (ledgerSend_exact (c := c) (ledger := ledger) (recipient := recipient) (amount := amount)
        (s := clearedEntitlement ledger (capitalOwner ledger caller reportOwner) s) assignedCash)

theorem ledger_burn_exact
    (assignedCash : s.localService ledger ≠ 0 → s.capital ledger ≠ 0) :
    let amount := s.localBurn ledger
    let cleared := {s with localBurn := put s.localBurn ledger 0}
    readEntry c s (.flushLedger ledger) =
      if amount = 0 then some ⟨0, burnAddress, cleared, []⟩
      else some ⟨amount, burnAddress, afterFunding ledger cleared,
        ledgerFundingTrace c ledger s ++ [⟨ledger, burnAddress, amount⟩]⟩ :=
  ledgerSend_exact assignedCash

theorem services_burn_exact :
    let amount := s.serviceBurn universeId
    let cleared := {s with serviceBurn := put s.serviceBurn universeId 0}
    readEntry c s (.flushServices universeId) =
      if amount = 0 then some ⟨0, burnAddress, cleared, []⟩
      else some ⟨amount, burnAddress, {cleared with settlementFees := 0},
        settlementTrace c s ++ [⟨c.services, burnAddress, amount⟩]⟩ := by
  by_cases zero : s.serviceBurn universeId = 0 <;>
    simp [readEntry, settleFees, settlementTrace, zero]

theorem funding_slots :
    let funded := afterFunding ledger s
    (s.localService ledger ≠ 0 →
      funded.settlementFees = 0 ∧ funded.capital ledger = 0 ∧ funded.localService ledger = 0) ∧
    ∀ neighbor, neighbor ≠ ledger →
      funded.capital neighbor = s.capital neighbor ∧
      funded.localService neighbor = s.localService neighbor := by
  dsimp only
  by_cases zero : s.localService ledger = 0
  · simp [afterFunding, zero]
  · refine ⟨by simp [afterFunding, zero], ?_⟩
    intro neighbor different
    simp [afterFunding, zero, put, different]

theorem entitlement_slots :
    let cleared := clearedEntitlement ledger owner s
    let position := s.positionOf (ledger, owner)
    let leaf := selectedLeaf ledger position s
    cleared.owners (ledger, owner) = 0 ∧
    (position ≠ 0 → cleared.leafFees leaf = 0) ∧
    (∀ neighbor, neighbor ≠ (ledger, owner) → cleared.owners neighbor = s.owners neighbor) ∧
    (∀ neighbor, neighbor ≠ leaf → cleared.leafFees neighbor = s.leafFees neighbor) := by
  dsimp only
  refine ⟨by simp [clearedEntitlement, clearOwner], ?_, ?_, ?_⟩
  · intro nonzero
    simp [clearedEntitlement, nonzero]
  · intro neighbor different
    simp [clearedEntitlement, clearOwner, put, different]
  · intro neighbor different
    by_cases zero : s.positionOf (ledger, owner) = 0 <;>
      simp [clearedEntitlement, zero, put, different]

theorem burn_slots (s : State) (ledger universeId : Nat) :
    let localCleared := {s with localBurn := put s.localBurn ledger 0}
    let serviceCleared := {s with serviceBurn := put s.serviceBurn universeId 0}
    localCleared.localBurn ledger = 0 ∧
    (afterFunding ledger localCleared).localBurn = localCleared.localBurn ∧
    serviceCleared.serviceBurn universeId = 0 ∧
    (∀ neighbor, neighbor ≠ ledger → localCleared.localBurn neighbor = s.localBurn neighbor) ∧
    (∀ neighbor, neighbor ≠ universeId → serviceCleared.serviceBurn neighbor = s.serviceBurn neighbor) := by
  dsimp only
  refine ⟨put_same .., ?_, put_same .., ?_, ?_⟩
  · by_cases zero : s.localService ledger = 0 <;> simp [afterFunding, zero]
  · intro neighbor different
    simp [put, different]
  · intro neighbor different
    simp [put, different]

theorem nominal_from_words :
    let owner := capitalOwner ledger caller (words (.reportOwner ledger))
    let position := (words (.ownerPosition ledger owner)).val
    let amount := (words (.ownerFees ledger owner)).val
    materializedAmount ledger owner (decode c words) =
      if position = 0 then some amount else
        checkedAdd amount (words (.leafFees ledger (words (.positionNode ledger position)))) := by
  rfl

def executeEntry (c : Custody) (before : Committed) (entry : Entry) :
    Option (Readout × Committed) := do
  let readout ← readEntry c before.queues entry
  let balances ← sends before.balances readout.trace
  pure (readout, ⟨readout.queues, balances, readout.trace⟩)

theorem execute_from_reads :
    (executeEntry c before entry).map Prod.snd = executeCanonical c before (route entry) := by
  rw [executeCanonical, ← plan_from_reads]
  cases h : readEntry c before.queues entry with
  | none => simp [executeEntry, h]
  | some readout =>
    cases delivery : sends before.balances readout.trace <;>
      simp [executeEntry, h, Readout.planned, delivery]

theorem payout_from_reads
    (read : readEntry c before.queues entry = some result)
    (trace : result.trace = funding ++ [payment])
    (fundingPositive : ∀ p ∈ funding, p.amount ≠ 0) (positive : payment.amount ≠ 0)
    (funded : sends before.balances funding = some mid)
    (delivered : send mid payment = some after) :
    executeCanonical c before (route entry) = some ⟨result.queues, after, result.trace⟩ ∧
    after payment.recipient = mid payment.recipient + payment.amount ∧
    after payment.sender + payment.amount = mid payment.sender := by
  have planned := plan_from_reads (c := c) (s := before.queues) (entry := entry)
  rw [read] at planned
  have premise : plan c before.queues (route entry) =
      some (result.queues, funding ++ [payment]) := by
    simpa [Readout.planned, trace] using planned.symm
  simpa only [trace] using canonical_payout premise fundingPositive positive funded delivered

theorem balance_neighbor
    (positive : ∀ p ∈ trace, p.amount ≠ 0)
    (untouched : ∀ p ∈ trace, neighbor ≠ p.sender ∧ neighbor ≠ p.recipient)
    (delivered : sends before trace = some after) :
    after neighbor = before neighbor := by
  have emptyDeltas (payments : List Payment)
      (frame : ∀ p ∈ payments, neighbor ≠ p.sender ∧ neighbor ≠ p.recipient) :
      outgoing neighbor payments = 0 ∧ incoming neighbor payments = 0 := by
    induction payments with
    | nil => exact ⟨rfl, rfl⟩
    | cons p rest ih =>
      have ends := frame p (by simp)
      have restFrame := ih (fun q mem => frame q (List.mem_cons_of_mem _ mem))
      simp [outgoing, incoming, ends.1, ends.2, restFrame.1, restFrame.2]
  rw [sends_eq_writes positive] at delivered
  obtain ⟨outbound, inbound⟩ := emptyDeltas trace untouched
  simpa only [outbound, inbound, Nat.add_zero] using writes_balance delivered neighbor

theorem retry_from_reads
    (read : readEntry c before.queues entry = some result)
    (failed : sends before.balances result.trace = none)
    (resumed : sends retryBalances result.trace = some after) :
    let failure := executeEntry c before entry
    let restored := commit before (failure.map Prod.snd)
    failure = none ∧ restored = {before with trace := []} ∧
    executeEntry c {restored with balances := retryBalances} entry =
      some (result, ⟨result.queues, after, result.trace⟩) := by
  have failure : executeEntry c before entry = none := by
    simp [executeEntry, read, failed]
  dsimp only
  rw [failure]
  refine ⟨rfl, rfl, ?_⟩
  simp [commit, executeEntry, read, resumed]

/-- The public claim uses one post-touch snapshot for both owner selection
    and the queues from which the payment is materialized. -/
def executeClaim (c : Custody) (words : Storage) (balances : Balances)
    (ledger caller recipient : Nat) : Option (Readout × Committed) :=
  executeEntry c ⟨decode c words, balances, []⟩ (claimFromStorage words ledger caller recipient)

theorem claim_execution (c : Custody) (words : Storage) (balances : Balances)
    (ledger caller recipient : Nat) :
    (executeClaim c words balances ledger caller recipient).map Prod.snd =
      executeCanonical c ⟨decode c words, balances, []⟩
        (.owner ledger (capitalOwner ledger caller (words (.reportOwner ledger))) recipient) :=
  execute_from_reads

theorem claim_retry
    (read : readEntry c (decode c words) (claimFromStorage words ledger caller recipient) = some result)
    (failed : sends balances result.trace = none)
    (resumed : sends retryBalances result.trace = some after) :
    executeClaim c words balances ledger caller recipient = none ∧
    executeClaim c words retryBalances ledger caller recipient =
      some (result, ⟨result.queues, after, result.trace⟩) := by
  simp [executeClaim, executeEntry, read, failed, resumed]

#print axioms claim_execution
#print axioms claim_retry
#print axioms assigned_plan_from_read
#print axioms funding_plan_from_read
#print axioms ledgerSend_plan_from_read
#print axioms plan_from_reads
#print axioms assigned_exact
#print axioms ledgerSend_exact
#print axioms owner_exact
#print axioms ledger_burn_exact
#print axioms services_burn_exact
#print axioms funding_slots
#print axioms entitlement_slots
#print axioms burn_slots
#print axioms nominal_from_words
#print axioms execute_from_reads
#print axioms payout_from_reads
#print axioms balance_neighbor
#print axioms retry_from_reads

end Inv59EntryReads
