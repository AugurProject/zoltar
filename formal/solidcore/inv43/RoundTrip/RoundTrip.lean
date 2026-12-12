import Inv43.NamedDeposit
import Lean.Util.CollectAxioms

open SolidCore.Solidity.Source EvmCompiler.Simulation EvmYul
open SolidCore.Solidity.TypeCheck (CheckedContract)
open Inv43Creation Inv43Creation.CheckedEntry Inv43StoreSuffix Inv43StoreLoad
open Inv43NamedRuntime Inv43NamedDeposit

namespace Inv43RoundTrip

/-- Interpret this deposit rule for zero-value constructors whose body preserves
existing accounts. The pinned CreationCodeChunk body reads and writes memory
and returns a slice. collectedImage retains only the returned bytes; install
supplies the account update when depositing them at the fresh address. -/
inductive SuccessfulCreate (world : OpenWorld) (request : CreateRequest)
    (constructorResult : Option (SolI (Option ByteArray))) : CreateResponse → Prop where
  | returned (address : AccountAddress) (substate : Substate) (image : ByteArray)
      (ordinary : request.kind = .create) (zeroValue : request.value = UInt256.ofNat 0)
      (unsalted : request.salt = none) (permitted : request.permission = true)
      (fresh : Fresh world request address)
      (collected : constructorResult = some (pure (some image))) :
      SuccessfulCreate world request constructorResult (deposit world request address substate image)

abbrev SuccessfulNamedCreate (base : Context) (initial : State) (world : OpenWorld)
    (request : CreateRequest) (answer : CreateResponse) : Prop :=
  SuccessfulCreate world request ((invoke base initial request).map collectedImage) answer

private theorem asResponder {base : Context} {initial : State} {world : OpenWorld}
    {request : CreateRequest} {answer : CreateResponse}
    (success : SuccessfulNamedCreate base initial world request answer) :
    ∃ (address : AccountAddress) (substate : Substate),
      Fresh world request address ∧ answer.address.toNat ≠ 0 ∧
      respond base initial world request address substate = some (pure (some answer)) := by
  cases success with
  | returned address substate image _ _ _ _ fresh collected =>
    refine ⟨address, substate, fresh, ?_, ?_⟩
    · change (addressWord address).toNat ≠ 0
      rw [addressWord_toNat]
      exact fresh.nonzero
    · unfold respond
      rw [collected]
      rfl

/-- Every pair of ordinary successful creations on the reached requests
returns the two carrier addresses. In the final store world their code is
exactly the two STOP-prefixed halves, and loading through those addresses
reconstructs the payload. -/
theorem checkedRoundTrip (f : Nat) (c constructorContext : Context)
    (state leftState rightState : State) (payload : List UInt8)
    (base : SharedState .EVM) (ptr : UInt256) (before : List UInt8)
    (zeroValue : c.value = 0)
    (nonempty : 0 < payload.length) (bounded : payload.length ≤ 49150)
    (allowed : ∀ limit, c.memoryAllocationLimit? = some limit →
      payload.length - payload.length / 2 ≤ limit)
    (enough : sufficientFuel payload.length ≤ f + 2)
    (room : ptr.toNat + 32 + payload.length < UInt256.size)
    (allocated : before.length = ptr.toNat + 32) :
    let left := payload.take (payload.length / 2)
    let right := payload.drop (payload.length / 2)
    let leftRequest := reachedRequest c left
    let rightRequest := reachedRequest c right
    ∃ contract : CheckedContract, ∃ cut : Runtime, ∃ next : CreateResponse → SolI CallResult,
      storeContract? = some contract ∧
      contract.coreFunction? storeName = some store ∧
      contract.callFunctionWithContextTree (f+3) storeName c state [bytesValue payload] =
        some (.request (.external (snapshotWorld c cut.state) (.create leftRequest)) next) ∧
      ∀ first : CreateResponse,
        SuccessfulNamedCreate constructorContext leftState (snapshotWorld c cut.state) leftRequest first →
        ∃ finish : CreateResponse → SolI CallResult,
          next first = .request (.external first.postWorld (.create rightRequest)) finish ∧
          ∀ second : CreateResponse,
            SuccessfulNamedCreate constructorContext rightState first.postWorld rightRequest second →
            ∃ final : State,
              (Interaction.request (.external (snapshotWorld c cut.state) (.create leftRequest)) next).Executes
                (exchanges c cut left right first second)
                (.ok (.returned final [.word (u256ToWord first.address), .word (u256ToWord second.address)])) ∧
              snapshotWorld c final = second.postWorld ∧ first.address ≠ second.address ∧
              let world := OpenWorld.installEVMShared base (snapshotWorld c final)
              let a := wordToU256 (u256ToWord first.address)
              let b := wordToU256 (u256ToWord second.address)
              CarrierLoad8614.codeImage world a = (0 :: left).toByteArray ∧
              CarrierLoad8614.codeImage world b = (0 :: right).toByteArray ∧
              (payload.length = 1 → CarrierLoad8614.codeImage world a = ([0] : List UInt8).toByteArray) ∧
              CarrierLoad8614.load world a b ptr before = some payload := by
  dsimp only
  obtain ⟨contract, cut, next, selected, entry, prefixRun, call, _, rightReached⟩ :=
    reachedSplitImages f c constructorContext state payload zeroValue nonempty bounded allowed enough
  refine ⟨contract, cut, next, selected, entry, call, ?_⟩
  intro first firstSuccess
  obtain ⟨a, sa, freshA, nonzeroA, responseA⟩ := asResponder firstSuccess
  obtain ⟨finish, nextRequest, _⟩ := rightReached first nonzeroA
  refine ⟨finish, nextRequest, ?_⟩
  intro second secondSuccess
  obtain ⟨b, sb, freshB, _, responseB⟩ := asResponder secondSuccess
  obtain ⟨contract', cut', next', selected', _, prefixRun', call', rest⟩ :=
    checkedNamedDepositToLoad f c constructorContext state leftState rightState payload base ptr before
      a b sa sb zeroValue nonempty bounded allowed enough room allocated
  have sameContract := Option.some.inj (selected'.symm.trans selected)
  subst contract'
  have sameCut : cut' = cut := by
    have sameResult := prefixRun'.symm.trans prefixRun
    injection sameResult with sameOutcome
    exact Result.normal.inj (Except.ok.inj sameOutcome)
  subst cut'
  have sameTree := Option.some.inj (call'.symm.trans call)
  cases sameTree
  obtain ⟨first', _, responseA', _, canonicalA, _, rest⟩ := rest freshA
  have sameFirst : first' = first := by
    rw [responseA] at responseA'
    cases responseA'
    rfl
  subst first'
  obtain ⟨second', final, responseB', _, canonicalB, executes, finalWorld, distinct, load⟩ := rest freshB
  have sameSecond : second' = second := by
    rw [responseB] at responseB'
    cases responseB'
    rfl
  subst second'
  obtain ⟨_, _, _, codeA, codeB⟩ := twoInstalledImages _ c _ _ _ _ first second canonicalA canonicalB base
  rw [← finalWorld] at codeA codeB
  refine ⟨final, executes, finalWorld, distinct, codeA, codeB, ?_, load⟩
  intro singleton
  simpa only [singleton] using codeA

#print axioms checkedRoundTrip

open Lean in
run_cmd do
  let allowed : List Name := [`propext, `Classical.choice, `Quot.sound,
    `Lean.ofReduceBool, `Lean.trustCompiler]
  let (_, report) := ((CollectAxioms.collect `Inv43RoundTrip.checkedRoundTrip).run (← getEnv)).run {}
  for name in report.axioms do
    unless allowed.contains name do
      throwError "Unexpected axiom: {name}"

end Inv43RoundTrip
