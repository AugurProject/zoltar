import Inv64

namespace Inv64.CanonicalRescue

def maxWord : Nat := 2 ^ 256 - 1

structure TokenState where
  balanceOf : Nat → Nat
  allowance : Nat → Nat → Nat
  totalSupply : Nat

-- These origins describe creation/binding evidence, with the addresses
-- supplied by the deployment under consideration.
inductive Origin where
  | child (universeId token : Nat)
  | genesisStandIn (token : Nat)

def Origin.universeId : Origin → Nat
  | .child universeId _ => universeId
  | .genesisStandIn _ => 0

def Origin.token : Origin → Nat
  | .child _ token | .genesisStandIn token => token

-- These reads and creation receipts belong to the same committed deployment.
structure Observation where
  cloneUniverse : Nat → Option Nat
  cloneToken : Nat → Option Nat
  snapshot : Nat → Nat → Option (Market × (Nat → Position))
  tokenState : Nat → Option TokenState
  childCreatedByZoltar : Nat → Nat → Prop
  genesisStandInDeployed : Nat → Prop
  genesisRegistryToken : Option Nat

def Origin.installed (obs : Observation) : Origin → Prop
  | .child u t => obs.childCreatedByZoltar u t
  | .genesisStandIn t => obs.genesisStandInDeployed t ∧ obs.genesisRegistryToken = some t

structure Binding (obs : Observation) (market : Market) (positions : Nat → Position)
    (tokens : Nat → TokenState) where
  ledger : Nat
  universeId : Nat
  token : Nat
  origin : Origin
  universeMatches : universeId = origin.universeId
  tokenMatches : token = origin.token
  decodedUniverse : obs.cloneUniverse ledger = some universeId
  decodedToken : obs.cloneToken ledger = some token
  sameSnapshot : obs.snapshot ledger universeId = some (market, positions)
  selectedPrestate : obs.tokenState token = some (tokens token)
  provenance : origin.installed obs

def writeBalance (balances : Nat → Nat) (account value : Nat) : Nat → Nat :=
  fun a => if a = account then value else balances a

-- ERC20.transferFrom spends allowance before _transfer. The credit reads the
-- post-debit slot, and unchecked addition is a uint256 addition.
def transferFrom (s : TokenState) (spender source receiver amount : Nat) : Option TokenState :=
  let approved := s.allowance source spender
  if (approved < maxWord ∧ (approved < amount ∨ source = 0 ∨ spender = 0)) ∨
      source = 0 ∨ receiver = 0 ∨ s.balanceOf source < amount then none
  else
    let debited := writeBalance s.balanceOf source (s.balanceOf source - amount)
    some {
      balanceOf := writeBalance debited receiver ((debited receiver + amount) % (maxWord + 1))
      allowance := fun owner operator =>
        if approved < maxWord ∧ owner = source ∧ operator = spender
        then approved - amount else s.allowance owner operator
      totalSupply := s.totalSupply
    }

theorem transferFrom_success {s t : TokenState} {ledger owner amount : Nat}
    (distinct : owner ≠ ledger)
    (pairBound : s.balanceOf owner + s.balanceOf ledger ≤ s.totalSupply)
    (supplyBound : s.totalSupply ≤ maxWord)
    (h : transferFrom s ledger owner ledger amount = some t) :
    t.balanceOf owner + amount = s.balanceOf owner ∧
    t.balanceOf ledger = s.balanceOf ledger + amount ∧
    t.totalSupply = s.totalSupply ∧
    t.allowance owner ledger =
      (if s.allowance owner ledger < maxWord then s.allowance owner ledger - amount
       else s.allowance owner ledger) ∧
    (∀ a b, a ≠ owner ∨ b ≠ ledger → t.allowance a b = s.allowance a b) ∧
    (∀ a, a ≠ owner → a ≠ ledger → t.balanceOf a = s.balanceOf a) := by
  simp only [transferFrom] at h
  split at h
  · contradiction
  next guards =>
    have funds : amount ≤ s.balanceOf owner := by omega
    have credit : s.balanceOf ledger + amount < maxWord + 1 := by omega
    simp only [Option.some.injEq] at h
    subst t
    refine ⟨?_, ?_, rfl, ?_, ?_, ?_⟩
    · simp [writeBalance, distinct, Nat.sub_add_cancel funds]
    · simp [writeBalance, Ne.symm distinct, Nat.mod_eq_of_lt credit]
    · simp
    · intro a b other
      rcases other with ha | hb
      · simp [ha]
      · simp [hb]
    · intro a ha hl
      simp [writeBalance, ha, hl]

-- solc resolves both concrete token classes to the same inherited entry.
def Origin.move (origin : Origin) (tokens : Nat → TokenState) (ledger owner amount : Nat) :
    Option TokenState :=
  match origin with
  | .child _ token | .genesisStandIn token =>
    transferFrom (tokens token) ledger owner ledger amount

private theorem bound_move {obs m positions} {tokens : Nat → TokenState} (binding : Binding obs m positions tokens) (owner amount : Nat) :
    binding.origin.move tokens binding.ledger owner amount =
      transferFrom (tokens binding.token) binding.ledger owner binding.ledger amount := by
  rw [binding.tokenMatches]
  cases binding.origin <;> rfl

def project (positions : Nat → Position) (s : TokenState) (ledger : Nat) : State :=
  ⟨positions, s.balanceOf, s.balanceOf ledger⟩

-- The direct caller is the effective capital owner. At the external token
-- call the ledger is both msg.sender (spender) and the destination.
def ordinaryRescue {obs : Observation} (m : Market) (positions : Nat → Position) (tokens : Nat → TokenState)
    (binding : Binding obs m positions tokens) (sender amount : Nat) : Option ((Nat → Position) × TokenState) := do
  let token := tokens binding.token
  let indexed ← rescue m (project positions token binding.ledger) (.direct sender) amount true
  let moved ← binding.origin.move tokens binding.ledger sender amount
  pure (indexed.positions, moved)

theorem ordinaryRescue_success {m : Market} {positions after : Nat → Position}
    {obs : Observation} {tokens : Nat → TokenState} {binding : Binding obs m positions tokens} {sender amount : Nat} {moved : TokenState}
    (hu : m.uncertainty < oraclePrecision)
    (owner : (positions sender).owner = sender)
    (epoch : (positions sender).observedEpoch ≤ m.epoch)
    (distinct : sender ≠ binding.ledger)
    (pairBound : (tokens binding.token).balanceOf sender +
      (tokens binding.token).balanceOf binding.ledger ≤ (tokens binding.token).totalSupply)
    (supplyBound : (tokens binding.token).totalSupply ≤ maxWord)
    (h : ordinaryRescue m positions tokens binding sender amount = some (after, moved)) :
    let before := positions sender
    let result := after sender
    let token := tokens binding.token
    m.fresh ∧ repair m.price m.uncertainty ≤ result.maxPrice ∧
    result.maxPrice = maxHealthy result.rep result.commitment m.multiplier ∧
    result.commitment = before.commitment ∧ result.id = before.id ∧
    result.owner = sender ∧ result.rep = before.rep + amount ∧
    result.mutationEpoch = m.epoch ∧
    liquidationStarted m result = 0 ∧ liquidationElapsed m result = 0 ∧
    moved.balanceOf sender + amount = token.balanceOf sender ∧
    moved.balanceOf binding.ledger = token.balanceOf binding.ledger + amount ∧
    moved.totalSupply = token.totalSupply ∧
    moved.allowance sender binding.ledger =
      (if token.allowance sender binding.ledger < maxWord
       then token.allowance sender binding.ledger - amount
       else token.allowance sender binding.ledger) ∧
    (∀ a b, a ≠ sender ∨ b ≠ binding.ledger → moved.allowance a b = token.allowance a b) ∧
    (∀ a, a ≠ sender → after a = positions a) ∧
    (∀ a, a ≠ sender → a ≠ binding.ledger → moved.balanceOf a = token.balanceOf a) := by
  simp only [ordinaryRescue, Option.bind_eq_bind, bound_move] at h
  cases indexedEq : rescue m (project positions (tokens binding.token) binding.ledger)
      (.direct sender) amount true with
  | none => simp [indexedEq] at h
  | some indexed =>
    cases transferEq : transferFrom (tokens binding.token) binding.ledger sender binding.ledger amount with
    | none => simp [indexedEq, transferEq] at h
    | some paid =>
      simp [indexedEq, transferEq] at h
      obtain ⟨rfl, rfl⟩ := h
      obtain ⟨debit, credit, supply, allowance, allowances, balances⟩ :=
        transferFrom_success distinct pairBound supplyBound transferEq
      have funds : amount ≤ (tokens binding.token).balanceOf sender := by omega
      obtain ⟨fresh, backing, maxPrice, commitment, id, keptOwner, rep, mutation, start,
        elapsed, _, _, other⟩ := rescue_success hu owner epoch funds indexedEq
      exact ⟨fresh, backing, maxPrice, commitment, id, keptOwner, rep, mutation, start,
        elapsed, debit, credit, supply, allowance, allowances, fun a ha => (other a ha).1, balances⟩

end Inv64.CanonicalRescue

#print axioms Inv64.CanonicalRescue.transferFrom_success
#print axioms Inv64.CanonicalRescue.ordinaryRescue_success
