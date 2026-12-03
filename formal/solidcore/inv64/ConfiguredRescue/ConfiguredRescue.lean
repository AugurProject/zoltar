import ExternalRep
import ConfiguredAddresses

namespace Inv64.ConfiguredRescue

open CanonicalRescue
open Inv49.GenesisFunding (externalTransfer external_movement Movement)

inductive Profile where | yes | no

def Profile.token : Profile → Nat
  | .yes => yesToken
  | .no => noToken

def Profile.universe : Profile → Nat
  | .yes => yesUniverse
  | .no => noUniverse

structure Deployment extends Observation where
  runtimeDigest : Nat → Nat
  tokenUniverse : Nat → Nat
  tokenLogger : Nat → Nat
  universeToken : Nat → Nat
  registeredAt : Nat → Nat → Bool

/-- All storage reads are from the addressed ledger's genesis universe at the
operation entry. The runtime binding includes the token's successful logger path. -/
structure Binding (obs : Deployment) (profile : Profile) (m : Market)
    (positions : Nat → Position) (token : TokenState) where
  ledger : Nat
  cloneUniverse : obs.cloneUniverse ledger = some 0
  cloneToken : obs.cloneToken ledger = some profile.token
  registry : obs.genesisRegistryToken = some profile.token
  runtime : obs.runtimeDigest profile.token = tokenDigest
  universeRuntime : obs.runtimeDigest profile.universe = universeDigest
  loggerRuntime : obs.runtimeDigest loggerAddress = loggerDigest
  universeLink : obs.tokenUniverse profile.token = profile.universe
  loggerLink : obs.tokenLogger profile.token = loggerAddress
  registration : obs.registeredAt loggerAddress profile.universe = true
  universeRead : obs.universeToken profile.universe = profile.token
  ledgerSnapshot : obs.snapshot ledger 0 = some (m, positions)
  tokenSnapshot : obs.tokenState profile.token = some token

def deposit {obs profile m positions token} (b : Binding obs profile m positions token)
    (caller : Caller) (amount : Nat) (suffixSucceeded : Bool) :
    Option ((Nat → Position) × TokenState) := do
  let indexed ← rescue m (project positions token b.ledger) caller amount true
  let paid ← externalTransfer token b.ledger caller.owner b.ledger amount
  if suffixSucceeded then some (indexed.positions, paid) else none

theorem successful {obs profile m positions token caller amount suffix after paid}
    {b : Binding obs profile m positions token}
    (valid : m.uncertainty < oraclePrecision)
    (owns : (positions caller.owner).owner = caller.owner)
    (epoch : (positions caller.owner).observedEpoch ≤ m.epoch)
    (distinct : caller.owner ≠ b.ledger)
    (run : deposit b caller amount suffix = some (after, paid)) :
    let owner := caller.owner
    m.fresh ∧ repair m.price m.uncertainty ≤ (after owner).maxPrice ∧
    (after owner).id = (positions owner).id ∧ (after owner).owner = owner ∧
    (after owner).commitment = (positions owner).commitment ∧
    (after owner).rep = (positions owner).rep + amount ∧
    liquidationStarted m (after owner) = 0 ∧ liquidationElapsed m (after owner) = 0 ∧
    (∀ a, a ≠ owner → after a = positions a) ∧
    Movement token paid b.ledger owner b.ledger amount false := by
  cases indexedEq : rescue m (project positions token b.ledger) caller amount true with
  | none => simp [deposit, indexedEq] at run
  | some indexed =>
    cases paidEq : externalTransfer token b.ledger caller.owner b.ledger amount with
    | none => simp [deposit, indexedEq, paidEq] at run
    | some moved =>
      cases suffix <;> simp [deposit, indexedEq, paidEq] at run
      obtain ⟨rfl, rfl⟩ := run
      have move := external_movement distinct paidEq
      have funds : amount ≤ token.balanceOf caller.owner := by have := move.debit; omega
      obtain ⟨fresh, backing, _, commitment, id, owner, rep, _, start, elapsed, _, _, frame⟩ :=
        rescue_success valid owns epoch funds indexedEq
      exact ⟨fresh, backing, id, owner, commitment, rep, start, elapsed,
        fun a ha => (frame a ha).1, move⟩

theorem rejected {obs profile m positions token} (b : Binding obs profile m positions token)
    (caller : Caller) (amount : Nat) (suffix : Bool)
    (failed : rescue m (project positions token b.ledger) caller amount true = none ∨
      externalTransfer token b.ledger caller.owner b.ledger amount = none ∨ suffix = false) :
    (deposit b caller amount suffix).getD (positions, token) = (positions, token) := by
  rcases failed with guard | transfer | tail
  · simp [deposit, guard]
  · cases h : rescue m (project positions token b.ledger) caller amount true <;>
      simp [deposit, h, transfer]
  · cases h : rescue m (project positions token b.ledger) caller amount true <;>
      cases t : externalTransfer token b.ledger caller.owner b.ledger amount <;>
      simp [deposit, h, t, tail]

theorem stale_or_short {obs profile m positions token} (b : Binding obs profile m positions token)
    (caller : Caller) (amount : Nat) (suffix : Bool)
    (live : 0 < (positions caller.owner).commitment) (multiplier : 0 < m.multiplier)
    (fails : m.validUntil ≤ m.now ∨ amount < requiredPrincipal (positions caller.owner).commitment
      (repair m.price m.uncertainty) m.multiplier - (positions caller.owner).rep) :
    deposit b caller amount suffix = none ∧
    (deposit b caller amount suffix).getD (positions, token) = (positions, token) := by
  let s := project positions token b.ledger
  have guard : rescue m s caller amount true = none := by
    rcases fails with expired | short
    · exact (stale_rollback expired).1
    · exact (short_rollback (s := s) (caller := caller) live multiplier short).1
  change rescue m (project positions token b.ledger) caller amount true = none at guard
  exact ⟨by simp [deposit, guard], rejected b caller amount suffix (.inl guard)⟩

end Inv64.ConfiguredRescue
