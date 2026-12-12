import Inv43.CreationTrace

open SolidCore.Solidity.Source EvmCompiler.Simulation EvmYul

namespace Inv43Creation

/-- Constructor entry and successful resolution of the formal parameter. -/
structure ConstructorInput (payload : List UInt8) where
  fuel : Nat
  table : FunctionTable
  context : Context
  initial : Runtime
  value : Value
  next : Runtime
  constructing : context.construction = true
  read : (Expr.eval context initial (.var "data")).caught = pure (.ok (value, next))
  resolved : next.derefMemoryValueDeep value = .ok (.bytes (payload.map UInt8.toNat))

def carrierCode (payload : List UInt8) : ByteArray :=
  bytesToByteArray (0 :: payload.map UInt8.toNat)

theorem carrierCode_eq (payload : List UInt8) : carrierCode payload = (0 :: payload).toByteArray := by
  have roundTrip : (payload.map UInt8.toNat).map UInt8.ofNat = payload := by
    induction payload with
    | nil => rfl
    | cons b bs ih => simp [ih]
  change ByteArray.mk (List.toArray (UInt8.ofNat 0 :: (payload.map UInt8.toNat).map UInt8.ofNat)) = _
  rw [roundTrip]
  apply ByteArray.ext_iff.mpr
  apply Array.toList_inj.mp
  rw [List.toList_data_toByteArray]
  rfl

theorem constructorOutput {payload : List UInt8} (entry : ConstructorInput payload)
    (fn : FunctionDef) (initial : State) :
    Stmt.eval (entry.fuel+1) entry.table entry.context entry.initial
      (.returnPrefixedCode (.var "data")) =
      pure (Result.constructorReturned entry.next (0 :: payload.map UInt8.toNat)) ∧
    fn.callBodyResult initial (.constructorReturned entry.next (0 :: payload.map UInt8.toNat)) =
      .returned { entry.next.state with constructorOutput? := some (0 :: payload.map UInt8.toNat), rawReturnData? := none } [] :=
  ⟨CarrierEdge.output _ _ _ _ _ _ _ _ entry.constructing entry.read entry.resolved,
   CarrierEdge.collected fn initial entry.next (payload.map UInt8.toNat)⟩

/-- The payload and its ABI-encoded request identity share the same index.
    Constructor entry and argument evaluation are supplied at this cut. -/
structure ChunkInput (payload : List UInt8) where
  entry : ConstructorInput payload
  fn : FunctionDef
  initial : State
  encoded : List Byte
  encoding : abiEncodeValues? [.bytesCalldata] [.bytes (payload.map UInt8.toNat)] =
    some encoded

/-- Runtime code is taken from the successful constructor's collected state. -/
def collectedCode {payload : List UInt8} (input : ChunkInput payload) : ByteArray :=
  match input.fn.callBodyResult input.initial
      (.constructorReturned input.entry.next (0 :: payload.map UInt8.toNat)) with
  | .returned state _ => bytesToByteArray (state.constructorOutput?.getD [])
  | _ => .empty

theorem collectedCode_eq {payload : List UInt8} (input : ChunkInput payload) :
    collectedCode input = carrierCode payload := by
  unfold collectedCode
  rw [(constructorOutput input.entry input.fn input.initial).2]
  rfl

/-- The evaluator's second suspension and final values identify the same
    addresses used for both load-side code lookups in the final world. -/
theorem carrierInstallation (fuel : Nat) (c : Context) (r : Runtime)
    (payload : List UInt8)
    (left : ChunkInput (payload.take (payload.length / 2)))
    (right : ChunkInput (payload.drop (payload.length / 2)))
    (first second : CreateResponse) (base : SharedState .EVM)
    (leftReply : CanonicalReply (snapshotWorld c r.state) (chunkRequest c (left.encoded.map normByte))
      (collectedCode left) first)
    (rightReply : CanonicalReply first.postWorld (chunkRequest c (right.encoded.map normByte))
      (collectedCode right) second) :
    ∃ mid final,
      sequential fuel c r left.encoded right.encoded =
        .request (.external (snapshotWorld c r.state) (.create (chunkRequest c (left.encoded.map normByte))))
          (fun answer => reply c r (left.encoded.map normByte) answer >>= fun (a, next) => do
            let (b, last) ← Expr.evalFuel (fuel+2) c next (creation right.encoded)
            pure (a, b, last)) ∧
      (reply c r (left.encoded.map normByte) first >>= fun (a, next) => do
        let (b, last) ← Expr.evalFuel (fuel+2) c next (creation right.encoded)
        pure (a, b, last)) =
        .request (.external first.postWorld (.create (chunkRequest c (right.encoded.map normByte))))
          (fun answer => reply c mid (right.encoded.map normByte) answer >>= fun (b, last) =>
            pure (Value.word (u256ToWord first.address), b, last)) ∧
      (reply c mid (right.encoded.map normByte) second >>= fun (b, last) =>
        pure (Value.word (u256ToWord first.address), b, last)) =
        pure (Value.word (u256ToWord first.address), Value.word (u256ToWord second.address), final) ∧
      snapshotWorld c final.state = second.postWorld ∧
      first.address ≠ second.address ∧
      let world := OpenWorld.installEVMShared base (snapshotWorld c final.state)
      CarrierLoad8614.codeImage world (wordToU256 (u256ToWord first.address)) =
        (0 :: payload.take (payload.length / 2)).toByteArray ∧
      CarrierLoad8614.codeImage world (wordToU256 (u256ToWord second.address)) =
        (0 :: payload.drop (payload.length / 2)).toByteArray := by
  obtain ⟨firstNonzero, secondNonzero, different, images⟩ :=
    twoInstalledImages _ c _ _ _ _ first second leftReply rightReply base
  refine ⟨resumed c r (left.encoded.map normByte) first,
    resumed c (resumed c r (left.encoded.map normByte) first) (right.encoded.map normByte) second,
    ?_, afterFirst fuel c r _ _ first firstNonzero,
    afterSecond c r _ _ first second secondNonzero, rfl, different, ?_⟩
  · unfold sequential
    rw [creationTree]
    rfl
  · rw [resumeSnapshot]
    simpa only [collectedCode_eq, carrierCode_eq] using images

end Inv43Creation
