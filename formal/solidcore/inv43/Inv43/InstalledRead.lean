import Inv43.CarrierInstallation
open SolidCore.Solidity.Source EvmCompiler.Simulation EvmYul
namespace Inv43Creation

theorem installedRead (fuel : Nat) (c : Context) (r : Runtime)
    (payload : List UInt8)
    (left : ChunkInput (payload.take (payload.length / 2)))
    (right : ChunkInput (payload.drop (payload.length / 2)))
    (first second : CreateResponse) (base : SharedState .EVM)
    (leftReply : CanonicalReply (snapshotWorld c r.state) (chunkRequest c (left.encoded.map normByte))
      (collectedCode left) first)
    (rightReply : CanonicalReply first.postWorld (chunkRequest c (right.encoded.map normByte))
      (collectedCode right) second)
    (ptr : UInt256) (before : List UInt8) (supported : payload.length ≤ 49150)
    (room : ptr.toNat + 32 + payload.length < UInt256.size)
    (allocated : before.length = ptr.toNat + 32) :
    first.address ≠ second.address ∧
      CarrierLoad8614.load (OpenWorld.installEVMShared base second.postWorld)
        (wordToU256 (u256ToWord first.address)) (wordToU256 (u256ToWord second.address))
        ptr before = some payload := by
  obtain ⟨_, final, _, _, _, world, distinct, images⟩ :=
    carrierInstallation fuel c r payload left right first second base leftReply rightReply
  rw [← world]
  exact ⟨distinct, CarrierLoad8614.returnsPayload _ _ _ ptr before payload supported room allocated
    images.1 images.2⟩

#print axioms installedRead
end Inv43Creation
