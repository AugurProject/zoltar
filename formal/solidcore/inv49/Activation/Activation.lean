import GenesisFunding
import Inv49ActivationSource

set_option autoImplicit false

namespace Inv49.Activation

open GenesisFunding
open Inv64.CanonicalRescue (TokenState)

/-- Logical locations in the source storage projection. The coordinator's
    clock slots are separate from its freeze record and reentrancy flag. -/
inductive Slot where
  | token | genesis | book | migration | clock
  | other (owner : String)

def Slot.owner : Slot → String
  | .token => "GenesisReputationToken"
  | .genesis | .migration => "Zoltar"
  | .book => "SecurityPoolReporterLedger"
  | .clock => "CoordinatorClock"
  | .other owner => owner

def Slot.Value : Slot → Type
  | .token => TokenState
  | .genesis => Genesis
  | .book => ReporterBook
  | .migration => Nat
  | .clock => Nat → Nat
  | .other _ => Nat

abbrev World := (slot : Slot) → slot.Value

def World.seal (w : World) : SealState :=
  ⟨w .token, w .genesis, w .book, w .migration⟩

def firstReturn (i : Invocation) (tr : Trace) (outside : String → Nat) : World
  | .token => (firstSeal i tr).token
  | .genesis => (firstSeal i tr).genesis
  | .book => (firstSeal i tr).book
  | .migration => (firstSeal i tr).migrationCredit
  | .clock => i.clockAt
  | .other owner => outside owner

def patch (writes : List String) (before replacement : World) : World :=
  fun slot => if slot.owner ∈ writes then replacement slot else before slot

/-- Successful calls may produce arbitrary values in their source write
    footprint. The footprint is generated from the pinned call graph. -/
inductive Calls : List (List String) → World → World → Prop where
  | done (w : World) : Calls [] w w
  | next {writes : List String} {rest : List (List String)} {w final : World}
      (replacement : World) (tail : Calls rest (patch writes w replacement) final) :
      Calls (writes :: rest) w final

theorem calls_read {path : List (List String)} {before after : World}
    (run : Calls path before after) (slot : Slot)
    (disjoint : slot.owner ∉ path.flatten) : after slot = before slot := by
  induction run with
  | done => rfl
  | next replacement tail ih =>
    simp only [List.flatten_cons, List.mem_append, not_or] at disjoint
    rw [ih disjoint.2]
    simp [patch, disjoint.1]

def beforeReporter : List (List String) :=
  [Source.admissionReturn, Source.wrapperReturn, Source.shell,
    Source.capitalFreeze, Source.settlementSeal, Source.demandSync]

def afterReporter : List (List String) := [Source.shell, Source.wrapperReturn]

/-- Endpoints resolve in the same deployment. The mutable dispatch inside
    the capital/settlement footprint assumes the corresponding canonical
    module installations and disjoint storage (including clone contexts). -/
structure Deployment where
  accountingOf : Nat → Nat
  coordinatorOf : Nat → Nat
  reporterOf : Nat → Nat
  protocolOf : Nat → Nat
  repAt : Nat → Nat → Nat

structure Installed (d : Deployment) (i : Invocation) : Prop where
  accounting : d.accountingOf i.call.ledger = i.route.reporterAuthority
  reporter : d.reporterOf (d.accountingOf i.call.ledger) = i.route.reporter
  protocol : d.protocolOf i.route.reporter = i.zoltar
  coordinatorProtocol : d.protocolOf (d.coordinatorOf (d.accountingOf i.call.ledger)) = i.zoltar
  token : d.repAt i.zoltar i.key.1 = i.registryZero

/-- The wrapper has returned from its first reporter seal and takes the
    coordinator's fresh-freeze branch. An already-frozen coordinator returns
    before reaching this reporter call. -/
structure ReachesReporter (b : TokenBehavior) (d : Deployment) (i : Invocation)
    (tr : Trace) (outside : String → Nat) (atReporter : World) : Prop where
  admission : Committed b i tr
  installed : Installed d i
  fresh : outside "CoordinatorForkFrozen" = 0
  ready : outside "CoordinatorClockReady" = 1
  intervening : Calls beforeReporter (firstReturn i tr outside) atReporter

theorem activationFrame {b : TokenBehavior} {d : Deployment} {i : Invocation}
    {tr : Trace} {outside : String → Nat} {atReporter : World}
    (run : ReachesReporter b d i tr outside atReporter) :
    ActivationFrame i tr atReporter.seal := by
  exact ⟨calls_read run.intervening .token (by decide),
    calls_read run.intervening .genesis (by decide),
    calls_read run.intervening .book (by decide),
    calls_read run.intervening .migration (by decide)⟩

def reporterRead (w : World) (key : Key) : Nat :=
  readBalance (w .book).storage.project key

/-- Coordinator settlement uses the fork wall time and clock of the very
    same universe as the first reporter seal. The reseal itself skips maturity. -/
theorem linkedReads {b : TokenBehavior} {d : Deployment} {i : Invocation}
    {tr : Trace} {outside : String → Nat} {atReporter : World}
    (run : ReachesReporter b d i tr outside atReporter) :
    d.accountingOf i.call.ledger = i.route.reporterAuthority ∧
    d.reporterOf (d.accountingOf i.call.ledger) = i.route.reporter ∧
    d.protocolOf i.route.reporter =
      d.protocolOf (d.coordinatorOf (d.accountingOf i.call.ledger)) ∧
    i.key.1 = 0 ∧ d.repAt i.zoltar i.key.1 = i.genesisToken ∧
    (atReporter .genesis).forkTime = i.time ∧
    (atReporter .clock) (atReporter .genesis).forkTime = i.clocks.sealTick ∧
    reporterRead atReporter i.key =
      max (readBalance i.reporters.project i.key) (reporterThreshold i tr) -
        reporterThreshold i tr / i.burnDivisor := by
  have frame := activationFrame run
  have clock := calls_read run.intervening .clock (by decide)
  change atReporter .clock = i.clockAt at clock
  have fork : (atReporter .genesis).forkTime = i.time := by
    change atReporter.seal.genesis.forkTime = i.time
    rw [frame.genesis]
    simp [firstSeal, sealedGenesis, admittedGenesis, forkSnapshot, Genesis.burn, Genesis.snapshot,
      Nat.ne_of_gt run.admission.timePositive]
  obtain ⟨_, _, _, _, threshold, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, balance, _⟩ :=
    successful run.admission
  refine ⟨run.installed.accounting, run.installed.reporter,
    run.installed.protocol.trans run.installed.coordinatorProtocol.symm,
    run.admission.zero, run.installed.token.trans run.admission.installed, fork, ?_, ?_⟩
  · rw [clock, fork, ← run.admission.liveClock, run.admission.sameTick]
  · change readBalance atReporter.seal.book.storage.project i.key = _
    rw [frame.book]
    simpa only [firstSeal, threshold] using balance

/-- Successful return from reporter reseal, then coordinator bookkeeping and
    the question ledger's fork-mode update. Only this suffix follows reseal. -/
structure Returns (b : TokenBehavior) (i : Invocation)
    (atReporter afterReseal final : World) : Prop where
  reseal : Reseal b i atReporter.seal afterReseal.seal
  zeroClock : resealRemaining atReporter.seal = some 0 → afterReseal .clock = atReporter .clock
  suffix : Calls afterReporter afterReseal final

theorem successfulWrapper {b : TokenBehavior} {d : Deployment} {i : Invocation}
    {tr : Trace} {outside : String → Nat} {atReporter afterReseal final : World}
    (run : ReachesReporter b d i tr outside atReporter)
    (returned : Returns b i atReporter afterReseal final) :
    resealRemaining atReporter.seal = some 0 ∧ final.seal = firstSeal i tr ∧
    final .clock = atReporter .clock ∧
    ∀ key, reporterRead final key = reporterRead atReporter key := by
  have frame := activationFrame run
  obtain ⟨zero, result⟩ := activationReseal run.admission frame
  have sealed := (result _).mp returned.reseal
  have token := calls_read returned.suffix .token (by decide)
  have genesis := calls_read returned.suffix .genesis (by decide)
  have book := calls_read returned.suffix .book (by decide)
  have migration := calls_read returned.suffix .migration (by decide)
  have finalSeal : final.seal = firstSeal i tr := by
    rw [← sealed]
    simp only [World.seal, SealState.mk.injEq]
    exact ⟨token, genesis, book, migration⟩
  have clock := calls_read returned.suffix .clock (by decide)
  refine ⟨zero, finalSeal, clock.trans (returned.zeroClock zero), fun key => ?_⟩
  change readBalance final.seal.book.storage.project key =
    readBalance atReporter.seal.book.storage.project key
  rw [finalSeal, frame.book]

end Inv49.Activation
