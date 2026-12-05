import Inv43.NamedRuntime

open SolidCore.Solidity.Source EvmCompiler.Simulation EvmYul
open SolidCore.Solidity.TypeCheck (CheckedContract)
open Inv43Creation Inv43Creation.CheckedEntry Inv43StoreSuffix Inv43StoreLoad Inv43NamedRuntime

namespace Inv43NamedDeposit

/-- Deposit the bytes collected from a successful source constructor. This
models the zero-value inert-constructor fragment of the source world's reply.
Zero returned gas is a source model convention. -/
def deposit (world : OpenWorld) (request : CreateRequest)
    (address : AccountAddress) (substate : Substate) (image : ByteArray) : CreateResponse :=
  { address := addressWord address
    returnData := .empty
    returnedGas := wordToU256 0
    postWorld := install world request.creator address image substate }

/-- Run the checked constructor selected by the request and deposit its
collected image. Absence of dispatch or of a returned image supplies no reply. -/
def respond (base : Context) (initial : State) (world : OpenWorld) (request : CreateRequest)
    (address : AccountAddress) (substate : Substate) : Option (SolI (Option CreateResponse)) :=
  Functor.map (fun image => image.map (deposit world request address substate)) <$>
    (invoke base initial request).map collectedImage

structure Fresh (world : OpenWorld) (request : CreateRequest) (address : AccountAddress) : Prop where
  creatorPresent : (world.accounts.find? request.creator).isSome = true
  nonzero : address.val ≠ 0
  distinct : address ≠ request.creator
  nonce : (world.accounts.findD address default).nonce = UInt256.ofNat 0
  code : (world.accounts.findD address default).codeBytes = .empty
  storage : (world.accounts.findD address default).storage = default

theorem depositCanonical (world : OpenWorld) (request : CreateRequest)
    (address : AccountAddress) (substate : Substate) (image : ByteArray)
    (ordinary : request.kind = .create) (zeroValue : request.value = UInt256.ofNat 0)
    (unsalted : request.salt = none) (permitted : request.permission = true)
    (fresh : Fresh world request address) :
    CanonicalReply world request image (deposit world request address substate image) :=
  ⟨ordinary, zeroValue, unsalted, permitted, fresh.creatorPresent,
    address, fresh.nonzero, fresh.distinct, fresh.nonce, fresh.code, fresh.storage, rfl, rfl, rfl⟩

private theorem reachedDeposit (c base : Context) (initial : State) (world : OpenWorld)
    (half : List UInt8) (address : AccountAddress) (substate : Substate)
    (collected : (invoke base initial (reachedRequest c half)).map collectedImage =
      some (pure (some (0 :: half).toByteArray)))
    (fresh : Fresh world (reachedRequest c half) address) :
    ∃ answer : CreateResponse,
      respond base initial world (reachedRequest c half) address substate =
        some (pure (some answer)) ∧
      answer.address = addressWord address ∧
      CanonicalReply world (reachedRequest c half) (0 :: half).toByteArray answer := by
  refine ⟨deposit world (reachedRequest c half) address substate (0 :: half).toByteArray,
    ?_, rfl, depositCanonical _ _ _ _ _ rfl rfl rfl rfl fresh⟩
  unfold respond
  rw [collected]
  rfl

/-- Compose source dispatch, collection and deposit with checked store and
load. The successful addresses and substates are supplied externally, with
freshness tested against each request's actual pre-world. The load uses the
existing EVM-shared world projection. Linking these source replies to EVM
CREATE execution and bytecode deposit is a separate obligation. -/
theorem checkedNamedDepositToLoad (f : Nat) (c constructorContext : Context)
    (state leftState rightState : State) (payload : List UInt8)
    (base : SharedState .EVM) (ptr : UInt256) (before : List UInt8)
    (leftAddress rightAddress : AccountAddress) (leftSubstate rightSubstate : Substate)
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
      Stmt.evalList (f+1) contract.core.table c (localized c state payload).pushScope storePrefix =
        pure (.normal cut) ∧
      contract.callFunctionWithContextTree (f+3) storeName c state [bytesValue payload] =
        some (.request (.external (snapshotWorld c cut.state) (.create leftRequest)) next) ∧
      (Fresh (snapshotWorld c cut.state) leftRequest leftAddress →
        ∃ first : CreateResponse, ∃ finish : CreateResponse → SolI CallResult,
          respond constructorContext leftState (snapshotWorld c cut.state)
            leftRequest leftAddress leftSubstate = some (pure (some first)) ∧
          first.address = addressWord leftAddress ∧
          CanonicalReply (snapshotWorld c cut.state) leftRequest (0 :: left).toByteArray first ∧
          next first = .request (.external first.postWorld (.create rightRequest)) finish ∧
          (Fresh first.postWorld rightRequest rightAddress →
            ∃ second : CreateResponse, ∃ final : State,
              respond constructorContext rightState first.postWorld
                rightRequest rightAddress rightSubstate = some (pure (some second)) ∧
              second.address = addressWord rightAddress ∧
              CanonicalReply first.postWorld rightRequest (0 :: right).toByteArray second ∧
              (Interaction.request (.external (snapshotWorld c cut.state) (.create leftRequest)) next).Executes
                (exchanges c cut left right first second)
                (.ok (.returned final [.word (u256ToWord first.address), .word (u256ToWord second.address)])) ∧
              snapshotWorld c final = second.postWorld ∧ first.address ≠ second.address ∧
              CarrierLoad8614.load (OpenWorld.installEVMShared base (snapshotWorld c final))
                (wordToU256 (u256ToWord first.address)) (wordToU256 (u256ToWord second.address))
                ptr before = some payload)) := by
  dsimp only
  obtain ⟨contract, cut, next, selected, entry, prefixRun, call, collectLeft, nextRequest⟩ :=
    reachedSplitImages f c constructorContext state payload zeroValue nonempty bounded allowed enough
  obtain ⟨otherContract, otherCut, tree, selected', _, prefixRun', _, _, _, call', _, _, run⟩ :=
    checkedStoreToLoad f c constructorContext state leftState rightState payload base ptr before
      zeroValue nonempty bounded allowed enough room allocated
  have sameContract : otherContract = contract := Option.some.inj (selected'.symm.trans selected)
  subst otherContract
  have sameCut : otherCut = cut := by
    have sameResult := prefixRun'.symm.trans prefixRun
    injection sameResult with sameOutcome
    exact Result.normal.inj (Except.ok.inj sameOutcome)
  subst otherCut
  have sameTree := Option.some.inj (call'.symm.trans call)
  subst tree
  refine ⟨contract, cut, next, selected, entry, prefixRun, call, ?_⟩
  intro freshLeft
  obtain ⟨first, replyLeft, firstAddress, canonicalLeft⟩ :=
    reachedDeposit c constructorContext leftState _ _ leftAddress leftSubstate (collectLeft leftState) freshLeft
  have nonzeroLeft : first.address.toNat ≠ 0 := by
    rw [firstAddress, addressWord_toNat]
    exact freshLeft.nonzero
  obtain ⟨finish, secondRequest, collectRight⟩ := nextRequest first nonzeroLeft
  refine ⟨first, finish, replyLeft, firstAddress, canonicalLeft, secondRequest, ?_⟩
  intro freshRight
  obtain ⟨second, replyRight, secondAddress, canonicalRight⟩ :=
    reachedDeposit c constructorContext rightState _ _ rightAddress rightSubstate
      (collectRight rightState) freshRight
  obtain ⟨final, executes, world, distinct, load⟩ := run first second canonicalLeft canonicalRight
  exact ⟨second, final, replyRight, secondAddress, canonicalRight, executes, world, distinct, load⟩

#print axioms Inv43NamedRuntime.reachedSplitImages
#print axioms Inv43StoreLoad.checkedStoreToLoad
#print axioms depositCanonical
#print axioms checkedNamedDepositToLoad

end Inv43NamedDeposit
