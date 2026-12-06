import DepositRead

set_option autoImplicit false

namespace Inv64.CombinedDeposit

open DepositRead
open CanonicalRescue (Binding Observation TokenState maxWord writeBalance)

-- Only these rejected reports may reuse the independently secured price.
inductive ReusableRejection where
  | uneconomic
  | repBudget
  | oldReport

inductive ReportAuthority where
  | accepted
  | canonical (reason : ReusableRejection) (lastSettlementTimestamp validityWindow : Nat)

def ReportAuthority.permits (authority : ReportAuthority) (now lastPrice : Nat) : Prop :=
  match authority with
  | .accepted => True
  | .canonical _ settled window => lastPrice ≠ 0 ∧ settled ≠ 0 ∧ now < settled + window

-- Observations at a stored operation within the canonical feed's nonempty batch.
structure ReportAttempt where
  feed : Nat
  ledger : Nat
  sponsor : Nat
  pending : Bool
  processing : Bool
  authority : ReportAuthority
  baseFee : Nat
  maxSettlementBaseFee : Nat
  timestamp : Nat
  deadline : Nat
  lastPrice : Nat
  minimumPrice : Nat
  maximumPrice : Nat
  batchGas : Nat
  gasBeforeBatch : Nat
  operationGas : Nat
  gasBeforeCall : Nat

def ReportAttempt.authorized (r : ReportAttempt) (c : Context) (m : Market) : Prop :=
  r.feed = c.feed ∧ r.ledger = c.ledger ∧ r.sponsor ≠ 0 ∧ c.reportOwner = 0 ∧
  r.pending = true ∧ r.processing = false ∧ r.authority.permits r.timestamp r.lastPrice ∧
  r.baseFee ≤ r.maxSettlementBaseFee ∧ r.timestamp = m.now ∧ r.lastPrice = m.price ∧
  r.timestamp ≤ r.deadline ∧ r.minimumPrice ≤ r.lastPrice ∧ r.lastPrice ≤ r.maximumPrice ∧
  0 < r.operationGas ∧ r.operationGas + 100000 ≤ r.batchGas ∧
  r.batchGas + 100000 < r.gasBeforeBatch ∧
  r.operationGas + ceilDiv r.operationGas 63 + 100000 < r.gasBeforeCall

-- The calldata in both cases is the decoded depositAndSetHealthTarget(amount, target).
inductive Route where
  | direct (sender : Nat)
  | sponsored (attempt : ReportAttempt)

def Route.entry : Route → Entry
  | .direct sender => .direct sender
  | .sponsored r => .report r.feed r.sponsor

def Route.owner : Route → Nat
  | .direct sender => sender
  | .sponsored r => r.sponsor

def Route.authorized (r : Route) (c : Context) (m : Market) : Prop :=
  match r with
  | .direct sender => sender ≠ c.ledger
  | .sponsored attempt => attempt.authorized c m

-- delegatecall preserves the combined entry's msg.sender and its ledger storage.
def Route.delegateOwner (r : Route) (c : Context) : Nat :=
  match r with
  | .direct sender => capitalOwner c.ledger sender c.reportOwner
  | .sponsored attempt => capitalOwner c.ledger c.ledger attempt.sponsor

def Route.finalReportOwner (r : Route) (c : Context) : Nat :=
  match r with
  | .direct _ => c.reportOwner
  | .sponsored _ => 0

theorem route_owner {r : Route} {c : Context} {m : Market}
    (auth : r.authorized c m) (ready : c.initialized = true) (idle : c.entered = false) :
    resolve c r.entry = some r.owner ∧ r.delegateOwner c = r.owner := by
  cases r with
  | direct sender =>
    exact ⟨resolve_direct c sender ready idle auth, by simp [Route.delegateOwner, Route.owner, capitalOwner, show sender ≠ c.ledger from auth]⟩
  | sponsored attempt =>
    obtain ⟨feed, _, sponsor, vacant, _⟩ := auth
    exact ⟨resolve_report c _ _ ready idle feed vacant sponsor,
      by simp [Route.delegateOwner, Route.owner, capitalOwner, sponsor]⟩

structure Targets where
  saved : Nat → Nat
  fundingEpoch : Nat → Nat
  fundingFloor : Nat → Nat
  acceptedEpoch : Nat

def Targets.effective (t : Targets) (owner : Nat) : Nat :=
  if t.saved owner = 0 then bps else t.saved owner

def Targets.ownerPrice (t : Targets) (prices : Prices) (owner : Nat) : Nat :=
  if t.fundingEpoch owner = t.acceptedEpoch then
    max prices.conservativeSlot (t.fundingFloor owner)
  else prices.conservativeSlot

-- These are the three individual checked mulDiv(Ceil) results.
def targetBacked (prices : Prices) (t : Targets) (owner : Nat) (p : Position) (target : Nat) : Prop :=
  let price := t.ownerPrice prices owner
  let base := ceilDiv (p.commitment * price) precision
  let withMultiplier := ceilDiv (base * prices.market.multiplier) bps
  let required := ceilDiv (withMultiplier * target) bps
  0 < price ∧ base ≤ maxWord ∧ withMultiplier ≤ maxWord ∧
    required ≤ maxWord ∧ required ≤ p.rep

def targetGuard (prices : Prices) (t : Targets) (owner : Nat) (p : Position) (target : Nat) : Prop :=
  bps ≤ target ∧ target ≤ maxWord ∧
    (p.id ≠ 0 → t.effective owner < target →
      prices.market.fresh ∧ targetBacked prices t owner p target)

structure Result where
  positions : Nat → Position
  token : TokenState
  targets : Targets
  reportOwner : Nat

-- The suffix reads the post-replacement position, after transfer. Its only
-- projected write is the selected owner's target, followed by wrapper cleanup.
def Completes {obs : Observation} {s : Storage} {prices : Prices} {tokens : Nat → TokenState}
    (binding : Binding obs prices.market (positions s) tokens)
    (c : Context) (r : Route) (t : Targets) (amount target : Nat) (out : Result) : Prop :=
  binding.ledger = c.ledger ∧ r.authorized c prices.market ∧
  ∃ (settlement : Prefix) (before after : Position) (moved : TokenState),
    depositPrefix c s r.entry amount = some settlement ∧
    rescueRead prices settlement amount = some (before, after) ∧
    binding.origin.move tokens c.ledger settlement.owner amount = some moved ∧
    settlement.owner = r.delegateOwner c ∧
    targetGuard prices t (r.delegateOwner c) after target ∧
    out = ⟨fun a => if a = settlement.owner then after else positions s a, moved,
      { t with saved := writeBalance t.saved (r.delegateOwner c) target }, r.finalReportOwner c⟩

theorem completed_target_guard {obs : Observation} {s : Storage} {prices : Prices}
    {tokens : Nat → TokenState} {binding : Binding obs prices.market (positions s) tokens}
    {c : Context} {r : Route} {t : Targets} {amount target : Nat} {out : Result}
    (done : Completes binding c r t amount target out) :
    targetGuard prices t (r.delegateOwner c) (out.positions (r.delegateOwner c)) target := by
  obtain ⟨_, _, settlement, _, _, _, _, _, _, owner, guard, rfl⟩ := done
  simpa only [owner, ite_eq_left rfl] using guard

structure LiveInputs (s : Storage) (prices : Prices) (owner amount : Nat) : Prop where
  pointer : (s.owners owner).id ≠ 0
  node : (s.leaves (s.owners owner).id).node ≠ 0
  live : (s.leaves (s.owners owner).id).retired = false
  commitment : (s.leaves (s.owners owner).id).commitment ≠ 0
  words : (s.owners owner).free ≤ maxWord ∧ s.cash.free ≤ maxWord ∧
    (s.owners owner).fees + (s.leaves (s.owners owner).id).fees ≤ maxWord
  distressed : (positions s owner).maxPrice < prices.liquidationSlot
  fresh : prices.market.fresh
  fits : replacementFits prices.market (positions s owner) amount
  backs : prices.conservativeSlot ≤
    maxHealthy ((positions s owner).rep + amount) (positions s owner).commitment prices.market.multiplier

structure Accounting (s : Storage) (prices : Prices) (t : Targets) (token : TokenState)
    (ledger owner amount target : Nat) (out : Result) : Prop where
  id : (out.positions owner).id = (s.owners owner).id
  keptOwner : (out.positions owner).owner = owner
  commitment : (out.positions owner).commitment = (positions s owner).commitment
  principal : (out.positions owner).rep = (positions s owner).rep + amount
  repair : prices.conservativeSlot ≤ (out.positions owner).maxPrice
  mutation : (out.positions owner).mutationEpoch = prices.market.epoch
  funds : out.token.balanceOf owner + amount = token.balanceOf owner
  custody : out.token.balanceOf ledger = token.balanceOf ledger + amount
  supply : out.token.totalSupply = token.totalSupply
  allowance : out.token.allowance owner ledger =
    if token.allowance owner ledger < maxWord then token.allowance owner ledger - amount
    else token.allowance owner ledger
  otherAllowances : ∀ a b, a ≠ owner ∨ b ≠ ledger → out.token.allowance a b = token.allowance a b
  otherBalances : ∀ a, a ≠ owner → a ≠ ledger → out.token.balanceOf a = token.balanceOf a
  saved : out.targets.saved owner = target
  otherTargets : ∀ a, a ≠ owner → out.targets.saved a = t.saved a
  otherPositions : ∀ a, a ≠ owner → out.positions a = positions s a
  started : liquidationStarted prices.market (out.positions owner) = 0
  elapsed : liquidationElapsed prices.market (out.positions owner) = 0

theorem succeeds {obs : Observation} {s : Storage} {prices : Prices} {tokens : Nat → TokenState}
    (binding : Binding obs prices.market (positions s) tokens)
    (c : Context) (r : Route) (t : Targets) (amount target : Nat)
    (ledger : binding.ledger = c.ledger)
    (auth : r.authorized c prices.market)
    (ready : c.initialized = true) (idle : c.entered = false)
    (openUniverse : c.importing = false ∧ c.forkTime = 0)
    (allowed : r.owner ≠ c.forkAuthority ∧ r.owner ≠ c.adapter ∧ 0 < amount)
    (live : LiveInputs s prices r.owner amount)
    (cache : prices.coherent) (uncertainty : prices.market.uncertainty < oraclePrecision)
    (ownership : (positions s r.owner).owner = r.owner)
    (epoch : (positions s r.owner).observedEpoch ≤ prices.market.epoch)
    (distinct : r.owner ≠ binding.ledger)
    (pairBound : (tokens binding.token).balanceOf r.owner + (tokens binding.token).balanceOf binding.ledger
      ≤ (tokens binding.token).totalSupply)
    (supplyBound : (tokens binding.token).totalSupply ≤ maxWord)
    {moved : TokenState}
    (pay : binding.origin.move tokens c.ledger r.owner amount = some moved)
    (targetOK : targetGuard prices t r.owner (healed prices.market (positions s r.owner) amount) target) :
    ∃ out, Completes binding c r t amount target out ∧
      Accounting s prices t (tokens binding.token) binding.ledger r.owner amount target out ∧
      out.reportOwner = r.finalReportOwner c := by
  obtain ⟨entryOwner, delegateOwner⟩ := route_owner auth ready idle
  obtain ⟨settlement, opened, owner, read⟩ := entry_to_live_rescue entryOwner openUniverse allowed
    live.pointer live.node live.live live.commitment live.words live.distressed live.fresh live.fits live.backs
  have indexed := live_replacement opened read cache uncertainty
  have canonical := canonical_execution binding ledger opened read cache uncertainty
    (show binding.origin.move tokens c.ledger settlement.owner amount = some moved from owner ▸ pay)
  rw [owner] at canonical
  obtain ⟨_, _, _, commitment, id, keptOwner, rep, mutation, start, elapsed,
    debit, credit, supply, allowance, allowances, other, balances⟩ :=
    CanonicalRescue.ordinaryRescue_success uncertainty ownership epoch distinct pairBound supplyBound canonical
  have pointer : (positions s r.owner).id = (s.owners r.owner).id := by
    simp [positions, accountOf, live.node]
  let after := replacement prices.market (positions s r.owner) amount prices.liquidationSlot
  let out : Result := ⟨fun a => if a = r.owner then after else positions s a, moved,
    { t with saved := writeBalance t.saved r.owner target }, r.finalReportOwner c⟩
  refine ⟨out, ?_, ?_, rfl⟩
  · refine ⟨ledger, auth, settlement, positions s r.owner, after, moved, opened, read, owner ▸ pay,
      owner.trans delegateOwner.symm, ?_, ?_⟩
    · simpa only [delegateOwner, after, indexed.2.2.2.2.2.2] using targetOK
    · simp [out, after, owner, delegateOwner]
  · have backing := indexed.2.2.2.2.2.1
    rw [← cache.2] at backing
    refine ⟨?_, ?_, ?_, ?_, ?_, ?_, debit, credit, supply, allowance, allowances, balances,
      ?_, ?_, ?_, ?_, ?_⟩
    · simpa [out, after, pointer] using id
    · simpa [out, after] using keptOwner
    · simpa [out, after] using commitment
    · simpa [out, after] using rep
    · simpa [out, after] using backing
    · simpa [out, after] using mutation
    · simp [out, writeBalance]
    · intro a ha
      simp [out, writeBalance, ha]
    · exact other
    · simpa [out, after] using start
    · simpa [out, after] using elapsed

-- Specialize the accounting premises to deployed readers at a committed child history.
theorem child_budget {obs : Observation} {s : Storage} {prices : Prices} {tokens : Nat → TokenState}
    (binding : Binding obs prices.market (positions s) tokens) (owner : Nat)
    (checkpoint : SupplyHistory.ChildCheckpoint (fun token => (tokens token).balanceOf)
      (fun token => (tokens token).totalSupply))
    (origin : binding.origin = .child checkpoint.factory.key checkpoint.factory.creationAddress)
    (distinct : owner ≠ binding.ledger) :
    (tokens binding.token).balanceOf owner + (tokens binding.token).balanceOf binding.ledger
      ≤ (tokens binding.token).totalSupply ∧ (tokens binding.token).totalSupply ≤ maxWord := by
  have selected : binding.token = checkpoint.factory.creationAddress := by
    simpa [origin, CanonicalRescue.Origin.token] using binding.tokenMatches
  rw [selected]
  simpa using SupplyHistory.balanceBudget checkpoint owner binding.ledger distinct owner distinct

end Inv64.CombinedDeposit
