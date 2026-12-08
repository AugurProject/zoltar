import QuoteWrapperABI
import QuoteRead
import Inv48AbiPointers

set_option maxHeartbeats 1500000
set_option maxRecDepth 4096

namespace Inv54.QuoteWrapper

open SolidCore.Solidity SolidCore.Solidity.Source

def wordCalldata (sel key : Nat) : ABI.Bytes :=
  ABI.encodeSelector sel ++ ABI.encodeWord key

theorem word_calldata_drop (sel key : Nat) :
    (wordCalldata sel key).drop ABI.selectorBytes = ABI.encodeWord key := by
  unfold wordCalldata
  have length : (ABI.encodeSelector sel).length = ABI.selectorBytes := wordToBytes_length _ _
  rw [← length, List.drop_left]

theorem decode_entry (entry : FunctionDef) (key : BitVec 256)
    (entry_params : entry.params = [{ name := "bidId", ty := .uint256 }])
    (entry_cleanup : entry.paramAbiCleanups = [.uint 256]) :
    ABI.decodeFunctionArgs? entry (ABI.encodeWord key.toNat) =
      .ok [.word key.toNat] := by
  have read := read_encoded_word key
  have length : (ABI.encodeWord key.toNat).length = 32 := wordToBytes_length _ _
  have value : ABI.decodeValueAt? true (ABI.encodeWord key.toNat) 0 .uint256 =
      .ok (.word key.toNat) := by
    simp only [ABI.decodeValueAt?, ABI.Ty.abiDecodeFuel, ABI.decodeValueAtWithFuel?,
      Nat.mul_zero, read, ABI.abiArgOpt, Bind.bind, Except.bind]
  unfold ABI.decodeFunctionArgs? ABI.decodeArgsWith?
  simp [entry_params, entry_cleanup, ABI.AbiCleanup.decodeLazy,
    ABI.Ty.listAbiHeadWords?, ABI.Ty.abiHeadWords?, ABI.Ty.isDynamicAbi, ABI.Ty.staticAbiHeadWords?,
    ABI.abiArgOpt, Bind.bind, Option.bind, Except.bind, length, ABI.wordBytes,
    ABI.decodeArgsAux?, value]
  change ABI.abiArgOpt (AbiCleanups.lazyParamValues [.uint 256] [.word key.toNat]) = _
  have clean : Shared.norm key.toNat = key.toNat := Nat.mod_eq_of_lt key.isLt
  simp [ABI.abiArgOpt, AbiCleanups.lazyParamValues, AbiCleanup.lazyParamValue,
    AbiCleanup.accepts, clean, key.isLt]

theorem invoke_entry (fuel : Nat) (state : State) (key : BitVec 256)
    (contract : Contract) (entry : FunctionDef) (sel : Nat)
    (selector_fits : sel < 256 ^ 4)
    (selector_entry : contract.findFunctionBySelector? sel = some entry)
    (entry_params : entry.params = [{ name := "bidId", ty := .uint256 }])
    (entry_cleanup : entry.paramAbiCleanups = [.uint 256])
    (entry_value : entry.acceptsValue 0 = true) :
    ABI.Contract.callCalldata? fuel contract state (wordCalldata sel key.toNat) = (do
      let context := ABI.Contract.callContextAtWithBase contract contract.context 0 0 0 (wordCalldata sel key.toNat)
      match entry.call? fuel contract.table context state [.word key.toNat] with
      | some (.returned after values) =>
        let output ← after.rawReturnData?.orElse fun () =>
          ABI.encodeValues? (entry.returns.map BindingDecl.ty) values
        some { success := true, output, state := after }
      | some (.reverted after revert) =>
        let output ← ABI.Contract.encodeRevertData? contract revert
        some { success := false, exhaustsGas := revert.exhaustsGas, output, state := after }
      | none => none) := by
  change ABI.Contract.callCalldataAtFromWithContext? fuel contract contract.context state 0 0 0
    (wordCalldata sel key.toNat) = _
  have selector_read : ABI.readSelector? (wordCalldata sel key.toNat) = some sel :=
    read_encoded_selector sel (ABI.encodeWord key.toNat) selector_fits
  -- PR3 decodes through a private pointer-attaching helper; a single uint256 gets no pointer.
  have pointers : abiDecodeWithPointers% entry (ABI.encodeWord key.toNat) = .ok [.word key.toNat] :=
    Inv48.AbiPointers.decode entry _ _ (decode_entry entry key entry_params entry_cleanup) (by
      rw [entry_params]
      intro p mem
      rw [List.mem_singleton] at mem
      subst mem
      exact ⟨rfl, rfl⟩)
  unfold ABI.Contract.callCalldataAtFromWithContext?
  simp only [selector_read, selector_entry, word_calldata_drop, pointers, entry_value, ite_true]
  rfl

theorem entry_returned_word (fuel : Nat) (state : State) (key : BitVec 256)
    (contract : Contract) (entry : FunctionDef) (sel : Nat)
    (selector_fits : sel < 256 ^ 4)
    (selector_entry : contract.findFunctionBySelector? sel = some entry)
    (entry_params : entry.params = [{ name := "bidId", ty := .uint256 }])
    (entry_cleanup : entry.paramAbiCleanups = [.uint 256])
    (entry_value : entry.acceptsValue 0 = true)
    (entry_returns : entry.returns = [{ name := "_ret0", ty := .uint256 }])
    (after : State) (amount : Nat) (raw : after.rawReturnData? = none)
    (call : let context := ABI.Contract.callContextAtWithBase contract contract.context 0 0 0
                    (wordCalldata sel key.toNat)
            entry.call? fuel contract.table context state [.word key.toNat] =
              some (.returned after [.word amount])) :
    ABI.Contract.callCalldata? fuel contract state (wordCalldata sel key.toNat) =
      some { success := true, output := ABI.encodeWord amount, state := after } := by
  rw [invoke_entry fuel state key contract entry sel selector_fits selector_entry
    entry_params entry_cleanup entry_value]
  simp only [call, raw, Option.orElse, entry_returns, List.map_cons, List.map_nil, encode_uint_return]
  rfl

open Inv54.QuoteRead

/-- Connect the generic ABI result to the published invocation under explicit
    checked-entry metadata and a single-word result from the source call. -/
theorem pinned_returned_word (fuel : Nat) (state : State) (key : BitVec 256)
    (model : TypeCheck.CheckedContract) (entry : FunctionDef)
    (checked_model : checked.toOption = some model)
    (selector_entry : model.core.findFunctionBySelector? selector = some entry)
    (entry_params : entry.params = [{ name := "bidId", ty := .uint256 }])
    (entry_cleanup : entry.paramAbiCleanups = [.uint 256])
    (entry_value : entry.acceptsValue 0 = true)
    (entry_returns : entry.returns = [{ name := "_ret0", ty := .uint256 }])
    (after : State) (amount : Nat) (raw : after.rawReturnData? = none)
    (call : let context := ABI.Contract.callContextAtWithBase model.core model.core.context 0 0 0
                    (calldata key.toNat)
            entry.call? fuel model.core.table context state [.word key.toNat] =
              some (.returned after [.word amount])) :
    observed fuel state key.toNat = some (ABI.encodeWord amount) := by
  have fits : selector < 256 ^ 4 := signature_selector_fits _
  unfold observed invoke
  rw [checked_model]
  have result := entry_returned_word fuel state key model.core entry selector fits selector_entry
    entry_params entry_cleanup entry_value entry_returns after amount raw call
  change (do
    let response ← ABI.Contract.callCalldata? fuel model.core state (wordCalldata selector key.toNat)
    if response.success then some response.output else none) = _
  rw [result]
  rfl

end Inv54.QuoteWrapper

#print axioms Inv54.QuoteWrapper.decode_entry
#print axioms Inv54.QuoteWrapper.invoke_entry
#print axioms Inv54.QuoteWrapper.entry_returned_word
#print axioms Inv54.QuoteWrapper.pinned_returned_word
