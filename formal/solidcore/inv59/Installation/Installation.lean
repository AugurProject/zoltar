import EntryReads
import WethRuntime

namespace Inv59Installation
open Inv59EntryReads Inv59ServiceWrites Inv59CanonicalDelivery Inv59.Payout

abbrev Address := Fin (2 ^ 160)
abbrev Universe := Fin (2 ^ 248)

-- Successful CREATE results and the immutable implementation bindings used by the deployers.
structure Setup where
  pool : Address
  origin : Universe
  configuredToken : Address
  zoltar : Address
  serviceDeployer : Address
  settlementDeployer : Address
  bookDeployer : Address
  capitalDeployer : Address
  indexDeployer : Address
  coordinatorDeployer : Address
  servicesCreated : Address
  settlementCreated : Address
  bookCreated : Address
  capitalImplementationCreated : Address
  indexImplementation : Address
  lifecycleCreated : Address
  coordinator : Address

structure CapitalCreation where
  ledgerCreated : Address
  indexCreated : Address
  repRead : Address

structure Call where
  caller : Address
  receiver : Address
  deriving DecidableEq

structure SharedObserved where
  servicesCreate : Call
  settlementCreate : Call
  bookCreate : Call
  implementationCreate : Call
  coordinatorCreate : Call
  poolCoordinator : Address
  poolServices : Address
  poolSettlement : Address
  servicesPool : Address
  settlementPool : Address
  poolCollateral : Address
  settlementCollateral : Address
  settlementInit : Call
  settlementBook : Address
  settlementAllowed : Address
  openedBookUniverse : Universe
  poolImplementation : Address
  implementationPool : Address
  implementationLifecycle : Address
  deriving DecidableEq

def installShared (s : Setup) : SharedObserved where
  servicesCreate := ⟨s.pool, s.serviceDeployer⟩
  settlementCreate := ⟨s.pool, s.settlementDeployer⟩
  bookCreate := ⟨s.pool, s.bookDeployer⟩
  implementationCreate := ⟨s.pool, s.capitalDeployer⟩
  coordinatorCreate := ⟨s.pool, s.coordinatorDeployer⟩
  poolCoordinator := s.coordinator
  poolServices := s.servicesCreated
  poolSettlement := s.settlementCreated
  servicesPool := s.pool
  settlementPool := s.pool
  poolCollateral := s.configuredToken
  settlementCollateral := s.configuredToken
  settlementInit := ⟨s.pool, s.settlementCreated⟩
  settlementBook := s.bookCreated
  settlementAllowed := s.servicesCreated
  openedBookUniverse := s.origin
  poolImplementation := s.capitalImplementationCreated
  implementationPool := s.pool
  implementationLifecycle := s.lifecycleCreated

structure CapitalObserved where
  ledgerCreate : Call
  indexCreate : Call
  ledgerForwarderTarget : Address
  indexForwarderTarget : Address
  ledgerUniverseRead : Universe
  ledgerRepRead : Address
  indexAuthorityRead : Address
  indexInit : Call
  ledgerInit : Call
  ledgerServices : Address
  ledgerIndex : Address
  ledgerCoordinator : Address
  registryWrite : Universe × Address
  deriving DecidableEq

-- Big-endian integer projection of the 51 bytes after the 45-byte
-- forwarder. The two extcodecopy/mload/shr reads select the high 31
-- bytes and the low 20 bytes respectively.
def packUniverse (u : Universe) (rep : Address) : Nat :=
  2 ^ 160 * u.val + rep.val

def readUniverse (suffix : Nat) : Universe × Address :=
  (Fin.ofNat _ (suffix / 2 ^ 160), Fin.ofNat _ suffix)

theorem read_packed_universe (u : Universe) (rep : Address) :
    readUniverse (packUniverse u rep) = (u, rep) := by
  apply Prod.ext
  · apply Fin.ext
    simp [readUniverse, packUniverse, Nat.mul_add_div (by decide : 2 ^ 160 > 0),
      Nat.div_eq_of_lt rep.isLt]
  · apply Fin.ext
    simp [readUniverse, packUniverse, Nat.mod_eq_of_lt rep.isLt]

-- The index copies the 20 bytes starting at the same suffix offset.
def readAuthority (suffix : Nat) : Address := Fin.ofNat _ suffix

theorem read_packed_authority (authority : Address) :
    readAuthority authority.val = authority := by
  apply Fin.ext
  exact Nat.mod_eq_of_lt authority.isLt

def installCapital (s : Setup) (u : Universe) (c : CapitalCreation) : CapitalObserved where
  ledgerCreate := ⟨s.pool, s.capitalDeployer⟩
  indexCreate := ⟨s.pool, s.indexDeployer⟩
  ledgerForwarderTarget := s.capitalImplementationCreated
  indexForwarderTarget := s.indexImplementation
  ledgerUniverseRead := (readUniverse (packUniverse u c.repRead)).1
  ledgerRepRead := (readUniverse (packUniverse u c.repRead)).2
  indexAuthorityRead := readAuthority c.ledgerCreated.val
  indexInit := ⟨s.indexDeployer, c.indexCreated⟩
  ledgerInit := ⟨s.pool, c.ledgerCreated⟩
  ledgerServices := s.servicesCreated
  ledgerIndex := c.indexCreated
  ledgerCoordinator := s.coordinator
  registryWrite := (u, c.ledgerCreated)

abbrev Registry := Universe → Option Address

def register (registry : Registry) (write : Universe × Address) : Registry :=
  fun key => if key = write.1 then some write.2 else registry key

structure ForkArgs where
  parent : Universe
  outcome : Fin (2 ^ 256)
  deriving DecidableEq

structure ForkCall where
  edge : Call
  args : ForkArgs
  deriving DecidableEq

structure ChildRead extends ForkCall where
  returned : Universe
  deriving DecidableEq

structure Observed where
  shared : SharedObserved
  origin : CapitalObserved
  childPrepare : ForkCall
  childIdRead : ChildRead
  originAfterSetup : Option Address
  childBeforePrepare : Option Address
  child : CapitalObserved
  beginImport : Call
  originLookup : Option Address
  childLookup : Option Address
  deriving DecidableEq

-- Child is the result of the configured Zoltar child-ID read. The caller
-- and the post-registration import receiver belong to the separate child call.
def replay (s : Setup) (args : ForkArgs) (read : ChildRead) (origin child : CapitalCreation)
    (before : Registry) : Observed :=
  let u := read.returned
  let first := installCapital s s.origin origin
  let next := installCapital s u child
  let afterSetup := register before first.registryWrite
  let registry := register afterSetup next.registryWrite
  ⟨installShared s, first, ⟨⟨s.coordinator, s.pool⟩, args⟩, read,
    afterSetup s.origin, afterSetup u, next,
    ⟨s.pool, child.ledgerCreated⟩, registry s.origin, registry u⟩

def Installed (s : Setup) (args : ForkArgs) (origin child : CapitalCreation)
    (before : Registry) (observed : Observed) : Prop :=
  let read := observed.childIdRead
  read.toForkCall = ⟨⟨s.pool, s.zoltar⟩, args⟩ ∧
  read.returned ≠ s.origin ∧ before read.returned = none ∧
  origin.ledgerCreated ≠ child.ledgerCreated ∧ origin.indexCreated ≠ child.indexCreated ∧
  0 ∉ [s.servicesCreated, s.settlementCreated, s.bookCreated, s.capitalImplementationCreated,
    s.lifecycleCreated, s.coordinator, origin.ledgerCreated, origin.indexCreated,
    child.ledgerCreated, child.indexCreated] ∧
  observed = replay s args read origin child before

theorem installed_child_key (ok : Installed s args origin child before observed) :
    observed.child.registryWrite.1 = observed.childIdRead.returned := by
  obtain ⟨_, _, _, _, _, _, modeled⟩ := ok
  rw [modeled] <;> rfl

theorem installed_registry
    (ok : Installed s args origin child before observed) :
    observed.originAfterSetup = some observed.origin.ledgerInit.receiver ∧
    observed.childBeforePrepare = none ∧
    observed.originLookup = some observed.origin.ledgerInit.receiver ∧
    observed.childLookup = some observed.child.ledgerInit.receiver ∧
    observed.origin.ledgerInit.receiver ≠ observed.child.ledgerInit.receiver ∧
    observed.beginImport.receiver = observed.child.ledgerInit.receiver := by
  obtain ⟨_, different, absent, fresh, _, _, modeled⟩ := ok
  rw [modeled]
  simp [replay, installCapital, register, different, Ne.symm different, absent, fresh]

structure Endpoints where
  ledger : Address
  index : Address
  indexCaller : Address
  lifecycle : Address
  lifecycleContext : Address
  ledgerToServices : Call
  servicesToSettlement : Call
  servicesToken : Address
  settlementToken : Address
  ledgerToken : Address
  deriving DecidableEq

def endpoints (common : SharedObserved) (branch : CapitalObserved) : Endpoints where
  ledger := branch.ledgerInit.receiver
  index := branch.ledgerIndex
  indexCaller := branch.ledgerInit.receiver
  lifecycle := common.implementationLifecycle
  lifecycleContext := branch.ledgerInit.receiver
  ledgerToServices := ⟨branch.ledgerInit.receiver, branch.ledgerServices⟩
  servicesToSettlement := ⟨branch.ledgerServices, common.poolSettlement⟩
  servicesToken := common.poolCollateral
  settlementToken := common.settlementCollateral
  ledgerToken := common.poolCollateral

def expectedEndpoints (s : Setup) (c : CapitalCreation) : Endpoints :=
  ⟨c.ledgerCreated, c.indexCreated, c.ledgerCreated, s.lifecycleCreated,
   c.ledgerCreated, ⟨c.ledgerCreated, s.servicesCreated⟩,
   ⟨s.servicesCreated, s.settlementCreated⟩, s.configuredToken, s.configuredToken,
   s.configuredToken⟩

theorem installed_endpoints (ok : Installed s args origin child before observed) :
    endpoints observed.shared observed.origin = expectedEndpoints s origin ∧
    endpoints observed.shared observed.child = expectedEndpoints s child ∧
    observed.origin.ledgerUniverseRead = s.origin ∧ observed.child.ledgerUniverseRead = observed.childIdRead.returned ∧
    observed.origin.indexAuthorityRead = (endpoints observed.shared observed.origin).indexCaller ∧
    observed.child.indexAuthorityRead = (endpoints observed.shared observed.child).indexCaller ∧
    observed.shared.settlementAllowed = s.servicesCreated ∧
    observed.shared.servicesPool = s.pool ∧ observed.shared.implementationPool = s.pool ∧
    observed.origin.ledgerForwarderTarget = observed.shared.poolImplementation ∧
    observed.child.ledgerForwarderTarget = observed.shared.poolImplementation := by
  obtain ⟨_, _, _, _, _, _, modeled⟩ := ok
  rw [modeled]
  simp [replay, installShared, installCapital, endpoints, expectedEndpoints,
    read_packed_universe, read_packed_authority]

def Endpoints.custody (e : Endpoints) : Custody :=
  ⟨e.servicesToSettlement.receiver.val, e.servicesToSettlement.caller.val⟩

-- Identities decoded from independently attested chain data. The trace index
-- distinguishes multiple creations in one transaction.
abbrev Hash := Fin (2 ^ 256)

structure Deployment where
  chainId : Nat
  creationBlock : Hash
  creationTx : Hash
  traceIndex : Nat
  pool : Address

structure Checkpoint where
  chainId : Nat
  blockHash : Hash
  transactionIndex : Nat
  step : Nat

structure CreationHistory where
  deployment : Deployment
  through : Checkpoint
  setup : Setup
  args : ForkArgs
  origin : CapitalCreation
  child : CapitalCreation
  before : Registry
  observed : Observed

structure RuntimeSnapshot where
  deployment : Deployment
  checkpoint : Checkpoint
  code : Address → Option String

def fixedHex (width value : Nat) : String :=
  let digits := Nat.toDigits 16 value
  String.ofList (List.replicate (width - digits.length) '0' ++ digits)

def cloneRuntime (implementation : Address) (suffix : String) : String :=
  "363d3d373d3d3d363d73" ++ fixedHex 40 implementation.val ++
    "5af43d82803e903d91602b57fd5bf3" ++ suffix

def ledgerRuntime (s : Setup) (u : Universe) (c : CapitalCreation) : String :=
  cloneRuntime s.capitalImplementationCreated (fixedHex 62 u.val ++ fixedHex 40 c.repRead.val)

def indexRuntime (s : Setup) (c : CapitalCreation) : String :=
  cloneRuntime s.indexImplementation (fixedHex 40 c.ledgerCreated.val)

def moduleAddresses (s : Setup) : List Address :=
  [s.pool, s.zoltar, s.serviceDeployer, s.settlementDeployer, s.bookDeployer,
    s.capitalDeployer, s.indexDeployer, s.coordinatorDeployer, s.servicesCreated,
    s.settlementCreated, s.bookCreated, s.capitalImplementationCreated,
    s.indexImplementation, s.lifecycleCreated, s.coordinator]

-- `compiledModules` is the independently instantiated reference image.
-- The attestation must validate its artifact and immutable bindings.
structure Corresponds (history : CreationHistory) (snapshot : RuntimeSnapshot)
    (checkpoint : Checkpoint) (compiledModules : Address → String) : Prop where
  sameDeployment : snapshot.deployment = history.deployment
  samePool : history.deployment.pool = history.setup.pool
  sameChain : checkpoint.chainId = history.deployment.chainId
  historyThrough : history.through = checkpoint
  atCheckpoint : snapshot.checkpoint = checkpoint
  modules : ∀ address ∈ moduleAddresses history.setup,
    compiledModules address ≠ "" ∧ snapshot.code address = some (compiledModules address)
  originLedger : snapshot.code history.origin.ledgerCreated =
    some (ledgerRuntime history.setup history.setup.origin history.origin)
  childLedger : snapshot.code history.child.ledgerCreated =
    some (ledgerRuntime history.setup history.observed.childIdRead.returned history.child)
  originIndex : snapshot.code history.origin.indexCreated = some (indexRuntime history.setup history.origin)
  childIndex : snapshot.code history.child.indexCreated = some (indexRuntime history.setup history.child)
  weth : snapshot.code history.setup.configuredToken = some compiledWeth

abbrev TokenBalances := Address → Balances

structure IndexWords where
  positionNode : Address → Nat → Word
  leafFees : Address → Nat → Word

-- EntryReads names index slots by ledger. Resolve those logical slots at
-- each installed index address before calling its decoded-word interpreter.
def bindIndex (origin child : Endpoints) (words : Storage) (indices : IndexWords) : Storage
  | .positionNode ledger position =>
      if ledger = origin.ledger.val then indices.positionNode origin.index position
      else if ledger = child.ledger.val then indices.positionNode child.index position
      else words (.positionNode ledger position)
  | .leafFees ledger node =>
      if ledger = origin.ledger.val then indices.leafFees origin.index node
      else if ledger = child.ledger.val then indices.leafFees child.index node
      else words (.leafFees ledger node)
  | slot => words slot

def decodedClaim (observed : Observed)
    (words : Storage) (indices : IndexWords) (balances : TokenBalances) (caller recipient : Nat) :
    Option (Readout × Committed) := do
  let ledger ← observed.childLookup
  let e := endpoints observed.shared observed.child
  let storage := bindIndex (endpoints observed.shared observed.origin) e words indices
  executeClaim e.custody storage (balances e.ledgerToken) ledger.val caller recipient

theorem decoded_claim
    (ok : Installed s args origin child before observed) :
    decodedClaim observed words indices balances caller recipient =
      executeClaim ⟨s.settlementCreated.val, s.servicesCreated.val⟩
        (bindIndex (expectedEndpoints s origin) (expectedEndpoints s child) words indices)
        (balances s.configuredToken) child.ledgerCreated.val caller recipient := by
  obtain ⟨_, _, _, childAt, _, _⟩ := installed_registry ok
  have lookup : observed.childLookup = some child.ledgerCreated := by
    rw [childAt]
    exact congrArg (fun e : Endpoints => some e.ledger) (installed_endpoints ok).2.1
  simp only [decodedClaim, lookup, (installed_endpoints ok).1, (installed_endpoints ok).2.1]
  rfl

-- Values decoded from the addressed claim and the post-touch execution cut.
structure ClaimFrame where
  checkpoint : Checkpoint
  target : Address
  caller : Address
  recipient : Address
  words : Storage
  indices : IndexWords
  balances : TokenBalances

structure ChildClaimAt (history : CreationHistory) (snapshot : RuntimeSnapshot)
    (compiledModules : Address → String) (frame : ClaimFrame) : Prop where
  runtime : Corresponds history snapshot frame.checkpoint compiledModules
  addressed : history.observed.childLookup = some frame.target

theorem corresponding_claim
    (ok : Installed history.setup history.args history.origin history.child history.before history.observed)
    (claim : ChildClaimAt history snapshot compiledModules frame) :
    decodedClaim history.observed frame.words frame.indices frame.balances frame.caller.val frame.recipient.val =
      executeClaim ⟨history.setup.settlementCreated.val, history.setup.servicesCreated.val⟩
        (bindIndex (expectedEndpoints history.setup history.origin)
          (expectedEndpoints history.setup history.child) frame.words frame.indices)
        (frame.balances history.setup.configuredToken) frame.target.val frame.caller.val frame.recipient.val := by
  have childAt := (installed_registry ok).2.2.2.1
  have equality := Option.some.inj (claim.addressed.symm.trans childAt)
  have endpoint := congrArg Endpoints.ledger (installed_endpoints ok).2.1
  have target : frame.target = history.child.ledgerCreated := equality.trans endpoint
  rw [target]
  exact decoded_claim ok

#print axioms read_packed_universe
#print axioms read_packed_authority
#print axioms installed_child_key
#print axioms installed_registry
#print axioms installed_endpoints
#print axioms decoded_claim
#print axioms corresponding_claim

end Inv59Installation
