import Activation
import CanonicalFunding
import Inv49ChildActivationSource

set_option autoImplicit false

namespace Inv49.ChildActivation

open FundingHistory CanonicalFunding
open Inv39.FactoryHistory (Child Factory Entry)
open Inv64.CanonicalRescue (maxWord)

structure Invocation where
  route : Route
  call : Call
  factory : Factory
  child : Child
  entries : List Entry
  registry : Nat → Nat
  allowance : Nat → Nat → Nat
  storage : ReporterStorage
  thresholdDivisor : Nat
  burnDivisor : Nat
  inventory : Nat
  moved : Rep
  wall : Nat
  clock : Nat → Nat → Nat
  clockRegistered : Bool
  clockReady : Bool
  liveAppend : Bool
  sealAppend : Bool

def Invocation.key (i : Invocation) : Key := (i.route.ledgerAt i.call.ledger).key
def Invocation.threshold (i : Invocation) : Nat := thresholdAt i.child.token.theoretical i.thresholdDivisor
def Invocation.escrow (i : Invocation) : Nat := readBalance i.storage.project i.key
def Invocation.due (i : Invocation) : Nat := i.threshold - i.escrow
def Invocation.clocks (i : Invocation) : Clocks :=
  let tick := i.clock i.key.1 i.wall
  ⟨tick, i.liveAppend, tick, i.sealAppend⟩

def Invocation.nativeThreshold (i : Invocation) : Nat :=
  thresholdAt (i.moved.approve i.route.reporter i.factory.address i.threshold).theoretical i.thresholdDivisor

def Invocation.admissionCredit (i : Invocation) : Nat :=
  i.nativeThreshold - i.nativeThreshold / i.burnDivisor

def Invocation.conversion (i : Invocation) : Nat := i.inventory - i.admissionCredit

def Invocation.admittedRep (i : Invocation) : Rep :=
  let approved := i.moved.approve i.route.reporter i.factory.address i.threshold
  approved.burn i.route.reporter i.nativeThreshold

structure ReporterBook where
  storage : ReporterStorage
  inventory : Nat
  sealed : Bool

structure Native where
  forkTime : Nat
  forkQuestion : Nat
  childSupply : Nat
  credit : Nat

/-- Projections at the authenticated ledger's universe and reporter. -/
structure World where
  rep : Rep
  book : ReporterBook
  native : Native
  clock : Nat → Nat → Nat

def firstReturn (i : Invocation) : World :=
  ⟨i.admittedRep.seal i.route.reporter i.factory.address i.conversion,
    ⟨i.storage.final i.key i.threshold i.burnDivisor i.clocks, i.inventory, true⟩,
    ⟨i.wall, i.key.2, i.admittedRep.theoretical + i.admissionCredit,
      i.admissionCredit + i.conversion⟩, i.clock⟩

def patch (writes : List String) (before replacement : World) : World where
  rep := if Source.tokenOwner ∈ writes then replacement.rep else before.rep
  book := if "SecurityPoolReporterLedger" ∈ writes then replacement.book else before.book
  native := if "Zoltar" ∈ writes then replacement.native else before.native
  clock := if "CoordinatorClock" ∈ writes then replacement.clock else before.clock

/-- Each pinned call can produce arbitrary writes in its footprint. The
    projection omits unrelated storage, including the final fork record. -/
inductive Calls : List (List String) → World → World → Prop where
  | done (w : World) : Calls [] w w
  | next {writes : List String} {rest : List (List String)} {w final : World}
      (replacement : World) (tail : Calls rest (patch writes w replacement) final) :
      Calls (writes :: rest) w final

private theorem Calls.eq {path : List (List String)} {before after : World}
    (calls : Calls path before after)
    (rep : Source.tokenOwner ∉ path.flatten)
    (book : "SecurityPoolReporterLedger" ∉ path.flatten)
    (native : "Zoltar" ∉ path.flatten)
    (clock : "CoordinatorClock" ∉ path.flatten) : after = before := by
  induction calls with
  | done => rfl
  | next replacement tail ih =>
    simp only [List.flatten_cons, List.mem_append, not_or] at rep book native clock
    rw [ih rep.2 book.2 native.2 clock.2]
    simp [patch, rep.1, book.1, native.1, clock.1]

/-- The sealed branch of the public reporter freeze. Unsealed books take
    maturity before the credit read, so this projection is specific to reseal. -/
def reseal (i : Invocation) (w : World) : Option World :=
  if w.book.sealed && decide (w.native.credit ≤ w.book.inventory) then
    let remaining := w.book.inventory - w.native.credit
    some { w with
      rep := w.rep.seal i.route.reporter i.factory.address remaining
      native := { w.native with credit := w.native.credit + remaining } }
  else none

structure Deployment extends Activation.Deployment where
  reporterPool : Nat → Nat

/-- Successful source calls and their preconditions in one installation.
    The frozen implication is the opening reachable-state invariant. -/
structure PublicRun (d : Deployment) (i : Invocation)
    (openingForkTime : Nat) (openingFrozen : Bool)
    (atReporter afterReseal final : World) : Prop where
  funding : CommittedChildFunding i.route i.call i.clocks i.storage i.factory i.child
    i.entries i.registry i.allowance i.thresholdDivisor i.burnDivisor i.inventory i.moved
  accounting : d.accountingOf i.call.ledger = i.route.reporterAuthority
  reporter : d.reporterOf i.route.reporterAuthority = i.route.reporter
  reporterClock : d.reporterPool i.route.reporter = i.route.reporterAuthority
  protocol : d.protocolOf i.route.reporter = i.factory.address
  coordinatorProtocol : d.protocolOf (d.coordinatorOf i.route.reporterAuthority) = i.factory.address
  registryRead : d.repAt i.factory.address i.key.1 = i.registry i.key.1
  nativeChild : i.child.installation.target ≠ d.repAt i.factory.address 0
  openingUnforked : openingForkTime = 0
  frozenRequiresFork : openingFrozen = true → openingForkTime ≠ 0
  wallPositive : 0 < i.wall
  registered : i.clockRegistered = true
  ready : i.clockReady = true
  nativeSubtraction : i.threshold ≤ i.child.token.theoretical
  intervening : Calls Activation.beforeReporter (firstReturn i) atReporter
  reporterReturn : reseal i atReporter = some afterReseal
  suffix : Calls Activation.afterReporter afterReseal final

/-- Native admission and first-seal accounting survives the actual activation
    interlude, the reporter's second seal, and the public return. -/
theorem successfulWrapper {d : Deployment} {i : Invocation}
    {openingForkTime : Nat} {openingFrozen : Bool} {atReporter afterReseal final : World}
    (run : PublicRun d i openingForkTime openingFrozen atReporter afterReseal final) :
    openingFrozen = false ∧ i.key.1 ≠ 0 ∧
    d.repAt i.factory.address i.key.1 = i.factory.creationAddress ∧
    d.protocolOf i.route.reporter =
      d.protocolOf (d.coordinatorOf (d.accountingOf i.call.ledger)) ∧
    final.native.forkTime = i.wall ∧ 0 < final.native.forkTime ∧
    final.native.forkQuestion = i.key.2 ∧
    final.native.childSupply = i.child.token.theoretical - i.threshold / i.burnDivisor ∧
    atReporter.clock i.key.1 atReporter.native.forkTime = i.clocks.sealTick ∧
    final.clock i.key.1 final.native.forkTime = i.clocks.liveTick ∧
    atReporter.book.sealed = true ∧ atReporter.book.inventory - atReporter.native.credit = 0 ∧
    final.native.credit = i.inventory ∧ final.book.inventory = i.inventory ∧
    i.moved.erc20.balanceOf i.route.reporter =
      (tokenView i.child i.allowance).balanceOf i.route.reporter + i.due ∧
    final.rep.erc20.balanceOf i.call.caller + i.due =
      (tokenView i.child i.allowance).balanceOf i.call.caller ∧
    final.rep.erc20.allowance i.call.caller i.route.reporter =
      (if i.allowance i.call.caller i.route.reporter < maxWord then
        i.allowance i.call.caller i.route.reporter - i.due else i.allowance i.call.caller i.route.reporter) ∧
    i.admittedRep.erc20.balanceOf i.route.reporter + i.threshold =
      i.moved.erc20.balanceOf i.route.reporter ∧
    i.admittedRep.theoretical = i.child.token.theoretical - i.threshold ∧
    i.admittedRep.erc20.totalSupply = i.child.token.circulating - i.threshold ∧
    final.rep.erc20.balanceOf i.route.reporter + i.threshold + i.conversion =
      i.moved.erc20.balanceOf i.route.reporter ∧
    final.rep.erc20.allowance i.route.reporter i.factory.address =
      (if i.conversion = 0 then i.threshold else i.conversion) ∧
    final.rep.theoretical = i.child.token.theoretical - i.threshold - i.conversion ∧
    final.rep.erc20.totalSupply = i.child.token.circulating - i.threshold - i.conversion ∧
    final.book.storage.project.claims = i.storage.project.claims ∧
    readBalance final.book.storage.project i.key = max i.escrow i.threshold - i.threshold / i.burnDivisor ∧
    (final.book.storage.project.questions i.key).haircutPaid = true ∧
    (∀ other, other ≠ i.key →
      final.book.storage.project.questions other = i.storage.project.questions other ∧
      readBalance final.book.storage.project other = readBalance i.storage.project other) := by
  obtain ⟨nonzero, token, _, _, _, _, stable, reread, supply, credit, debit, spent, custody,
    approval, theoretical, circulating, converted, claims, visible, haircut, neighbors⟩ :=
    CanonicalFunding.successful run.funding
  have full : i.admissionCredit + i.conversion = i.inventory := by
    simpa only [Invocation.admissionCredit, Invocation.conversion, Invocation.threshold,
      Invocation.key, Invocation.nativeThreshold, reread] using converted
  have beforeEq := run.intervening.eq (by decide) (by decide) (by decide) (by decide)
  have returnEq : afterReseal = firstReturn i := by
    have h := run.reporterReturn
    rw [beforeEq] at h
    simpa [reseal, firstReturn, full, Rep.seal] using h.symm
  have finalEq := (run.suffix.eq (by decide) (by decide) (by decide) (by decide)).trans returnEq
  have fresh : openingFrozen = false := by
    cases openingFrozen with
    | false => rfl
    | true => exact (run.frozenRequiresFork rfl run.openingUnforked).elim
  have snapshot : (firstReturn i).native.childSupply =
      i.child.token.theoretical - i.threshold / i.burnDivisor := by
    have bound := run.nativeSubtraction
    have haircutBound := Nat.div_le_self i.threshold i.burnDivisor
    change i.admittedRep.theoretical + i.admissionCredit = _
    simp only [Invocation.admittedRep, Invocation.threshold, Invocation.nativeThreshold, Rep.burn, stable,
      Invocation.admissionCredit]
    unfold Invocation.threshold at bound haircutBound
    omega
  have nativeThreshold : i.nativeThreshold = i.threshold := reread
  have nativeDebit : i.admittedRep.erc20.balanceOf i.route.reporter + i.threshold =
      i.moved.erc20.balanceOf i.route.reporter := by
    simpa [Invocation.admittedRep, nativeThreshold, Rep.burn, Rep.approve, approve,
      Inv64.CanonicalRescue.writeBalance] using! Nat.sub_add_cancel run.funding.burnFunded
  have nativeTheoretical : i.admittedRep.theoretical = i.child.token.theoretical - i.threshold := by
    simp only [Invocation.admittedRep, nativeThreshold, Rep.burn, Invocation.threshold, stable]
  have nativeSupply : i.admittedRep.erc20.totalSupply = i.child.token.circulating - i.threshold := by
    change (i.moved.approve i.route.reporter i.factory.address i.threshold).erc20.totalSupply -
      i.nativeThreshold = _
    rw [nativeThreshold]
    exact congrArg (· - i.threshold) supply
  rw [finalEq, beforeEq]
  exact ⟨fresh, nonzero, run.registryRead.trans token, by
    rw [run.accounting, run.protocol, run.coordinatorProtocol],
    rfl, run.wallPositive, rfl, snapshot, rfl, rfl, rfl, by simp [firstReturn, full],
    full, rfl, credit, debit, spent, nativeDebit, nativeTheoretical, nativeSupply, custody, approval, theoretical, circulating,
    claims, visible, haircut, neighbors⟩

end Inv49.ChildActivation
