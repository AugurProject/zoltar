import ChildActivation
import Inv49OpeningSource

set_option autoImplicit false

namespace Inv49.OpeningState

open ChildActivation FundingHistory CanonicalFunding
open Inv64.CanonicalRescue (maxWord)

structure Installation where
  coordinator : Nat
  zoltar : Nat
  genesisToken : Nat

/-- Only the storage projection relevant to the opening guard. Before coordinator
construction the frozen mapping is at its default value. Zoltar may already have
installed tokens and timestamps by the time the coordinator is constructed. -/
structure State (_installation : Installation) where
  constructed : Bool
  tokenAt : Nat → Nat
  forkTime : Nat → Nat
  frozen : Nat → Bool

def initial (id : Installation) : State id :=
  ⟨false, fun u => if u = 0 then id.genesisToken else 0, fun _ => 0, fun _ => false⟩

private def put {α : Type} (f : Nat → α) (u : Nat) (v : α) : Nat → α :=
  fun k => if k = u then v else f k

def State.install {id : Installation} (s : State id) (u target : Nat) : State id :=
  { s with tokenAt := put s.tokenAt u target, forkTime := put s.forkTime u 0 }

def State.stamp {id : Installation} (s : State id) (u wall : Nat) : State id :=
  { s with forkTime := put s.forkTime u wall }

def State.freeze {id : Installation} (s : State id) (u : Nat) : State id :=
  { s with frozen := put s.frozen u true }

/-- Effects in execution order, including effects inside external calls. A stamp
is recorded at its store, even if a later burn or enclosing frame reverts. -/
inductive Journal {id : Installation} (childId : Nat → Nat → Nat) :
    State id → State id → Prop where
  | frame (s) : Journal childId s s
  | seq {s t v} : Journal childId s t → Journal childId t v → Journal childId s v
  | revert {s t} : Journal childId s t → Journal childId s s
  | construct {s} : s.constructed = false → Journal childId s { s with constructed := true }
  | nativeFork {s u wall} : s.tokenAt u ≠ 0 → s.forkTime u = 0 →
      Journal childId s (s.stamp u wall)
  | deployChild (entry : Source.DeployEntry) {s parent outcome target} :
      s.forkTime parent ≠ 0 → s.tokenAt (childId parent outcome) = 0 → target ≠ 0 →
      Journal childId s (s.install (childId parent outcome) target)
  | reuseChild (entry : Source.ReuseEntry) {s parent outcome} :
      s.tokenAt (childId parent outcome) ≠ 0 → Journal childId s s
  | reuseFreeze (entry : Source.FreezeEntry) {s u} :
      s.constructed = true → s.frozen u = true → Journal childId s s
  | writeFreeze (entry : Source.FreezeEntry) {s t u read} :
      s.constructed = true → s.frozen u = false → s.forkTime u = read → read ≠ 0 →
      Journal childId s t → Journal childId s (t.freeze u)

def NativeValid {id : Installation} (s : State id) : Prop :=
  ∀ u, s.forkTime u ≠ 0 → s.tokenAt u ≠ 0

def Persistent {id : Installation} (s t : State id) : Prop :=
  ∀ u, s.forkTime u ≠ 0 → t.forkTime u = s.forkTime u

theorem nativePersistence {id : Installation} {childId : Nat → Nat → Nat}
    {s t : State id} (history : Journal childId s t) (valid : NativeValid s) :
    NativeValid t ∧ Persistent s t := by
  induction history with
  | frame | revert | construct | reuseChild | reuseFreeze => exact ⟨valid, fun _ _ => rfl⟩
  | seq _ _ first second =>
    obtain ⟨mid, step⟩ := first valid
    obtain ⟨last, finish⟩ := second mid
    refine ⟨last, fun u nonzero => ?_⟩
    have midNonzero : _ := nonzero
    have stamp := step u midNonzero
    exact (finish u (fun zero => midNonzero (stamp.symm.trans zero))).trans stamp
  | nativeFork present zero =>
    refine ⟨?_, ?_⟩
    · intro u nonzero
      simp only [State.stamp, put] at nonzero
      split at nonzero
      · subst u
        exact present
      · exact valid u nonzero
    · intro u nonzero
      simp only [State.stamp, put]
      split
      · subst u
        exact (nonzero zero).elim
      · rfl
  | deployChild _ _ absent _ =>
    refine ⟨?_, ?_⟩
    · intro u nonzero
      simp only [State.install, put] at nonzero ⊢
      split at nonzero <;> rename_i eq
      · exact (nonzero rfl).elim
      · simp [eq, valid u nonzero]
    · intro u nonzero
      simp only [State.install, put]
      split
      · subst u
        exact (valid _ nonzero absent).elim
      · rfl
  | writeFreeze _ _ _ _ _ _ between => exact between valid

def FrozenRequiresFork {id : Installation} (s : State id) : Prop :=
  ∀ u, s.frozen u = true → s.forkTime u ≠ 0

private theorem preserveFrozen {id : Installation} {childId : Nat → Nat → Nat}
    {s t : State id} (history : Journal childId s t)
    (native : NativeValid s) (frozen : FrozenRequiresFork s) : FrozenRequiresFork t := by
  induction history with
  | frame | revert | construct | reuseChild | reuseFreeze => exact frozen
  | seq earlier _ first second =>
    exact second (nativePersistence earlier native).1 (first native frozen)
  | @nativeFork _ _ wall present zero =>
    exact fun u flag => by
      have persist := (nativePersistence (.nativeFork (wall := wall) present zero : Journal childId _ _) native).2
      rw [persist u (frozen u flag)]
      exact frozen u flag
  | deployChild entry parent absent created =>
    exact fun u flag => by
      have persist := (nativePersistence (.deployChild entry parent absent created : Journal childId _ _) native).2
      rw [persist u (frozen u flag)]
      exact frozen u flag
  | writeFreeze _ _ _ observed nonzero body ih =>
    intro k flag
    simp only [State.freeze, put] at flag
    split at flag
    · rename_i eq
      subst k
      have before := fun zero => nonzero (observed.symm.trans zero)
      intro zero
      exact before (((nativePersistence body native).2 _ before).symm.trans zero)
    · exact ih native frozen k flag

def Reachable {id : Installation} (childId : Nat → Nat → Nat) (s : State id) : Prop :=
  Journal childId (initial id) s

theorem reachableFrozenRequiresFork {id : Installation} {childId : Nat → Nat → Nat}
    {s : State id} (history : Reachable childId s) : FrozenRequiresFork s :=
  preserveFrozen history (fun _ nonzero => (nonzero rfl).elim)
    (fun _ flag => Bool.noConfusion flag)

theorem noFrozenZeroContinuation {id : Installation} {childId : Nat → Nat → Nat}
    {s t : State id} (opening : Reachable childId s) (continuation : Journal childId s t)
    (u : Nat) : ¬ (t.frozen u = true ∧ t.forkTime u = 0) :=
  fun ⟨flag, zero⟩ => reachableFrozenRequiresFork (.seq opening continuation) u flag zero

def installation (d : Deployment) (i : Invocation) : Installation :=
  ⟨d.coordinatorOf (d.accountingOf i.call.ledger), i.factory.address, d.repAt i.factory.address 0⟩

/-- The accounting and call observations of ChildActivation.PublicRun. The
opening observations come from the history and native admission guard below. -/
structure Checks (d : Deployment) (i : Invocation)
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
  wallPositive : 0 < i.wall
  registered : i.clockRegistered = true
  ready : i.clockReady = true
  nativeSubtraction : i.threshold ≤ i.child.token.theoretical
  intervening : Calls Activation.beforeReporter (firstReturn i) atReporter
  reporterReturn : reseal i atReporter = some afterReseal
  suffix : Calls Activation.afterReporter afterReseal final

/-- Observations at the same opening, on the journal's Zoltar and at the
authenticated ledger key. The funding and deployment registry reads meet here. -/
structure Opening (i : Invocation) {d : Deployment} (childId : Nat → Nat → Nat)
    (s : State (installation d i)) : Prop where
  history : Reachable childId s
  constructed : s.constructed = true
  unforked : s.forkTime i.key.1 = 0
  registryRead : s.tokenAt i.key.1 = d.repAt i.factory.address i.key.1

theorem openingToken {d : Deployment} {i : Invocation}
    {atReporter afterReseal final : World} {s : State (installation d i)}
    {childId : Nat → Nat → Nat} (opening : Opening i childId s)
    (run : Checks d i atReporter afterReseal final) :
    s.tokenAt i.key.1 = i.child.installation.target ∧ s.tokenAt i.key.1 ≠ 0 := by
  have observed : s.tokenAt i.key.1 = i.child.installation.target :=
    (opening.registryRead.trans run.registryRead).trans
      (run.funding.registryKey ▸ run.funding.registryRead)
  obtain ⟨snapshot, installed, _⟩ :=
    Inv39.FactoryHistory.installationFromVacant run.funding.history
  exact ⟨observed, by rw [observed, installed]; exact Nat.ne_of_gt i.factory.creationFit.1⟩

theorem publicRunFromHistory {d : Deployment} {i : Invocation}
    {atReporter afterReseal final : World} {s : State (installation d i)}
    {childId : Nat → Nat → Nat}
    (opening : Opening i childId s) (run : Checks d i atReporter afterReseal final) :
    PublicRun d i (s.forkTime i.key.1) (s.frozen i.key.1) atReporter afterReseal final :=
  ⟨run.funding, run.accounting, run.reporter, run.reporterClock, run.protocol,
    run.coordinatorProtocol, run.registryRead, run.nativeChild, opening.unforked,
    reachableFrozenRequiresFork opening.history i.key.1, run.wallPositive, run.registered, run.ready,
    run.nativeSubtraction, run.intervening, run.reporterReturn, run.suffix⟩

theorem successfulWrapperFromHistory {d : Deployment} {i : Invocation}
    {atReporter afterReseal final : World} {s : State (installation d i)}
    {childId : Nat → Nat → Nat}
    (opening : Opening i childId s) (run : Checks d i atReporter afterReseal final) :
    s.frozen i.key.1 = false ∧ i.key.1 ≠ 0 ∧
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
      readBalance final.book.storage.project other = readBalance i.storage.project other) :=
  successfulWrapper (publicRunFromHistory opening run)

end Inv49.OpeningState
