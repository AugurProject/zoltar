import Installation

namespace Inv59Installation.Examples
open Inv59EntryReads Inv59ServiceWrites Inv59.Payout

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

theorem mismatched_receiver :
    ¬ Installed setup ⟨0, 3⟩ origin child before
      {observed with child := {observed.child with ledgerInit := ⟨1, 4⟩}} := by
  intro bad
  have wrong := congrArg (fun o : Observed => o.child.ledgerInit.receiver) bad.2.2.2.2.2.2
  exact (by decide : (4 : Address) ≠ 6) wrong

theorem mismatched_registry :
    ¬ Installed setup ⟨0, 3⟩ origin child before
      {observed with child := {observed.child with registryWrite := (1, 4)}} := by
  intro bad
  have wrong := congrArg (fun o : Observed => o.child.registryWrite.2) bad.2.2.2.2.2.2
  exact (by decide : (4 : Address) ≠ 6) wrong

theorem mismatched_index_authority :
    ¬ Installed setup ⟨0, 3⟩ origin child before
      {observed with child := {observed.child with indexAuthorityRead := 4}} := by
  intro bad
  exact (by decide : (4 : Address) ≠ 6) (installed_endpoints bad).2.2.2.2.2.1

theorem mismatched_prepare_parent :
    ¬ Installed setup ⟨0, 3⟩ origin child before
      {observed with childPrepare := ⟨⟨30, 1⟩, ⟨2, 3⟩⟩} := by
  intro bad
  exact (by decide : (2 : Universe) ≠ 0)
    (congrArg (fun o : Observed => o.childPrepare.args.parent) bad.2.2.2.2.2.2)

theorem mismatched_read_outcome :
    ¬ Installed setup ⟨0, 3⟩ origin child before
      {observed with childIdRead := ⟨⟨⟨1, 33⟩, ⟨0, 4⟩⟩, 1⟩} := by
  intro bad
  exact (by decide : (4 : Fin (2 ^ 256)) ≠ 3)
    (congrArg (fun c : ForkCall => c.args.outcome) bad.1)

theorem mismatched_read_receiver :
    ¬ Installed setup ⟨0, 3⟩ origin child before
      {observed with childIdRead := ⟨⟨⟨1, 35⟩, ⟨0, 3⟩⟩, 1⟩} := by
  intro bad
  exact (by decide : (35 : Address) ≠ 33)
    (congrArg (fun c : ForkCall => c.edge.receiver) bad.1)

theorem mismatched_return_key :
    ¬ Installed setup ⟨0, 3⟩ origin child before
      {observed with childIdRead := ⟨observed.childIdRead.toForkCall, 2⟩} := by
  intro bad
  exact (by decide : (1 : Universe) ≠ 2)
    (congrArg (fun o : Observed => o.child.registryWrite.1) bad.2.2.2.2.2.2)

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

theorem unrelated_collateral_runtime :
    ¬ Corresponds history
      {snapshot with code := fun address =>
        if address = 20 then some (compiledWeth ++ "00") else snapshot.code address}
      checkpoint moduleCode := by
  intro bad
  have wrong : some (compiledWeth ++ "00") = some compiledWeth := bad.weth
  have sizes := congrArg String.utf8ByteSize (Option.some.inj wrong)
  rw [String.utf8ByteSize_append] at sizes
  have extra : "00".utf8ByteSize = 2 := by decide
  omega

theorem unrelated_module_runtime :
    ¬ Corresponds history
      {snapshot with code := fun address => if address = 30 then some "00" else snapshot.code address}
      checkpoint moduleCode := by
  intro bad
  have wrong : some "00" = some "01" := (bad.modules 30 (by decide)).2
  exact (by decide : some "00" ≠ some "01") wrong

theorem mismatched_deployment :
    ¬ Corresponds history {snapshot with deployment := {history.deployment with traceIndex := 1}}
      checkpoint moduleCode := by
  intro bad
  exact (by decide : (1 : Nat) ≠ 0) (congrArg Deployment.traceIndex bad.sameDeployment)

theorem mismatched_checkpoint :
    ¬ Corresponds history {snapshot with checkpoint := {checkpoint with step := 7}}
      checkpoint moduleCode := by
  intro bad
  exact (by decide : (7 : Nat) ≠ 6) (congrArg Checkpoint.step bad.atCheckpoint)

theorem mismatched_child_clone :
    ¬ Corresponds history
      {snapshot with code := fun address =>
        if address = 6 then some (ledgerRuntime setup 0 origin) else snapshot.code address}
      checkpoint moduleCode := by
  intro bad
  have wrong : some (ledgerRuntime setup 0 origin) = some (ledgerRuntime setup 1 child) :=
    bad.childLedger
  exact (by decide : some (ledgerRuntime setup 0 origin) ≠ some (ledgerRuntime setup 1 child)) wrong

private def words : Storage
  | .settlementFees 3 => 12
  | .assigned 2 6 => 9
  | .assigned 2 4 => 20
  | .localService 6 => 8
  | .ownerFees 6 8 => 2
  | .ownerPosition 6 8 => 1
  | _ => 0

private def indices : IndexWords where
  positionNode index position := if index = 7 ∧ position = 1 then 11 else 12
  leafFees index node := if index = 7 ∧ node = 11 then 4 else 19

private def balances : TokenBalances :=
  fun token account => if token = 20 ∧ account = 3 then 12 else 0

theorem installed_child_payout :
    (decodedClaim observed words indices balances 8 9).map
      (fun (r, s) => (r.amount, s.trace.map (fun p => (p.sender, p.recipient, p.amount)),
        s.balances 3, s.balances 2, s.balances 6, s.balances 9, s.queues.capital 4)) =
      some (6, [(3, 2, 12), (2, 6, 9), (6, 9, 6)], 0, 3, 3, 6, 20) := rfl

private def childFrame : ClaimFrame := ⟨checkpoint, 6, 8, 9, words, indices, balances⟩

theorem addressed_child : ChildClaimAt history snapshot moduleCode childFrame :=
  ⟨fixture_correspondence, rfl⟩

theorem addressed_origin :
    ¬ ChildClaimAt history snapshot moduleCode {childFrame with target := origin.ledgerCreated} := by
  intro wrong
  exact (by decide : (6 : Address) ≠ 4) (Option.some.inj wrong.addressed)

#print axioms addressed_child
#print axioms addressed_origin

private def coherentInstall (s : Setup) (o c : CapitalCreation) : Prop :=
  Installed s ⟨0, 3⟩ o c before (replay s ⟨0, 3⟩ observed.childIdRead o c before)

theorem zero_creation_returns :
    ¬ coherentInstall {setup with servicesCreated := 0} origin child ∧
    ¬ coherentInstall {setup with settlementCreated := 0} origin child ∧
    ¬ coherentInstall {setup with bookCreated := 0} origin child ∧
    ¬ coherentInstall {setup with capitalImplementationCreated := 0} origin child ∧
    ¬ coherentInstall {setup with lifecycleCreated := 0} origin child ∧
    ¬ coherentInstall {setup with coordinator := 0} origin child ∧
    ¬ coherentInstall setup {origin with ledgerCreated := 0} child ∧
    ¬ coherentInstall setup {origin with indexCreated := 0} child ∧
    ¬ coherentInstall setup origin {child with ledgerCreated := 0} ∧
    ¬ coherentInstall setup origin {child with indexCreated := 0} := by
  repeat' apply And.intro
  all_goals intro bad; exact bad.2.2.2.2.2.1 (by decide)

#print axioms zero_creation_returns
#print axioms origin_and_child
#print axioms mismatched_receiver
#print axioms mismatched_registry
#print axioms mismatched_index_authority
#print axioms installed_child_payout
#print axioms mismatched_prepare_parent
#print axioms mismatched_read_outcome
#print axioms mismatched_read_receiver
#print axioms mismatched_return_key
#print axioms fixture_correspondence
#print axioms unrelated_collateral_runtime
#print axioms unrelated_module_runtime
#print axioms mismatched_deployment
#print axioms mismatched_checkpoint
#print axioms mismatched_child_clone

end Inv59Installation.Examples
