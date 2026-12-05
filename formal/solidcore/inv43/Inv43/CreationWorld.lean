import Inv43.ConstructorEdge
import Inv43.LoadProof

open SolidCore.Solidity.Source EvmCompiler.Simulation EvmYul

namespace Inv43Creation

def chunkRequest (c : Context) (args : List Byte) : CreateRequest :=
  buildCreateRequest c "CreationCodeChunk" args 0 none

/-- Zero-value successful CREATE fragment for the inert constructor. The
    constructor leaves the account map alone before code deposit. The address
    and final substate come from the external creation engine. -/
def install (w : OpenWorld) (creator address : AccountAddress)
    (runtimeCode : ByteArray) (substate : Substate) : OpenWorld :=
  let sender := w.accounts.findD creator default
  let recipient := w.accounts.findD address default
  { accounts := (w.accounts.insert creator { sender with nonce := sender.nonce + UInt256.ofNat 1 }).insert
      address { recipient with nonce := UInt256.ofNat 1, codeBytes := runtimeCode }
    substate := substate
    createdAccounts := w.createdAccounts.insert address }

def addressWord (a : AccountAddress) : UInt256 := UInt256.ofNat a.val

/-- Supplied attestation tying a responder's successful answer to the
    account update. The constructor output is a separate input from returndata. -/
structure CanonicalReply (w : OpenWorld) (req : CreateRequest)
    (runtimeCode : ByteArray) (answer : CreateResponse) : Prop where
  ordinary : req.kind = .create
  zeroValue : req.value = UInt256.ofNat 0
  unsalted : req.salt = none
  permitted : req.permission = true
  creatorPresent : (w.accounts.find? req.creator).isSome = true
  attested : ∃ address : AccountAddress,
    address.val ≠ 0 ∧ address ≠ req.creator ∧
    (w.accounts.findD address default).nonce = UInt256.ofNat 0 ∧
    (w.accounts.findD address default).codeBytes = .empty ∧
    (w.accounts.findD address default).storage = default ∧
    answer.address = addressWord address ∧
    answer.returnData = .empty ∧
    answer.postWorld = install w req.creator address runtimeCode answer.postWorld.substate

theorem addressWord_toNat (a : AccountAddress) : (addressWord a).toNat = a.val :=
  UInt256.toNat_ofNat_of_lt
    (Nat.lt_trans a.isLt (by decide : AccountAddress.size < UInt256.size))

theorem addressWord_lookup (a : AccountAddress) : AccountAddress.ofUInt256 (addressWord a) = a := by
  apply Fin.ext
  change (Fin.ofNat AccountAddress.size ((addressWord a).toNat % AccountAddress.size)).val = a.val
  rw [Fin.val_ofNat, addressWord_toNat, Nat.mod_eq_of_lt a.isLt, Nat.mod_eq_of_lt a.isLt]

theorem addressWord_roundTrip (a : AccountAddress) :
    wordToU256 (u256ToWord (addressWord a)) = addressWord a := by
  unfold wordToU256 u256ToWord
  rw [addressWord_toNat]
  rfl

private theorem cmpSelf (a : AccountAddress) : compare a a = .eq :=
  Std.LawfulEqCmp.compare_eq_iff_eq.mpr rfl

private theorem cmpOther {a b : AccountAddress} (ne : a ≠ b) : compare a b ≠ .eq :=
  fun eq => ne (Std.LawfulEqCmp.compare_eq_iff_eq.mp eq)

theorem installedAccount (w : OpenWorld) (creator a : AccountAddress)
    (code : ByteArray) (substate : Substate) :
    (install w creator a code substate).accounts.find? a =
      some { w.accounts.findD a default with nonce := UInt256.ofNat 1, codeBytes := code } :=
  Batteries.RBMap.find?_insert_of_eq _ (cmpSelf a)

theorem install_frames (w : OpenWorld) (creator a other : AccountAddress)
    (code : ByteArray) (substate : Substate) (ne : other ≠ a) :
    (install w creator a code substate).accounts.find? other =
      (w.accounts.insert creator
        { w.accounts.findD creator default with nonce := (w.accounts.findD creator default).nonce + UInt256.ofNat 1 }).find? other :=
  Batteries.RBMap.find?_insert_of_ne _ (cmpOther ne)

theorem twoInstalledImages (w : OpenWorld) (c : Context) (args₁ args₂ : List Byte)
    (code₁ code₂ : ByteArray) (first second : CreateResponse)
    (h₁ : CanonicalReply w (chunkRequest c args₁) code₁ first)
    (h₂ : CanonicalReply first.postWorld (chunkRequest c args₂) code₂ second)
    (base : SharedState .EVM) :
    first.address.toNat ≠ 0 ∧ second.address.toNat ≠ 0 ∧ first.address ≠ second.address ∧
    let world := OpenWorld.installEVMShared base second.postWorld
    CarrierLoad8614.codeImage world (wordToU256 (u256ToWord first.address)) = code₁ ∧
    CarrierLoad8614.codeImage world (wordToU256 (u256ToWord second.address)) = code₂ := by
  obtain ⟨a, aNonzero, aSender, _, _, _, ha, _, hw₁⟩ := h₁.attested
  obtain ⟨b, bNonzero, _, bFresh, _, _, hb, _, hw₂⟩ := h₂.attested
  have apart : a ≠ b := by
    intro same
    subst b
    rw [hw₁, Batteries.RBMap.findD, installedAccount] at bFresh
    exact (by decide : UInt256.ofNat 1 ≠ UInt256.ofNat 0) bFresh
  have aCreator : a ≠ (chunkRequest c args₂).creator := aSender
  have addrApart : first.address ≠ second.address := by
    intro eq
    rw [ha, hb] at eq
    exact apart (by simpa only [addressWord_lookup] using congrArg AccountAddress.ofUInt256 eq)
  refine ⟨by simpa only [ha, addressWord_toNat] using aNonzero,
    by simpa only [hb, addressWord_toNat] using bNonzero, addrApart, ?_⟩
  dsimp only
  rw [ha, hb, addressWord_roundTrip, addressWord_roundTrip]
  unfold CarrierLoad8614.codeImage State.lookupAccount OpenWorld.installEVMShared
    OpenWorld.installEVM OpenWorld.installEVMAccounts
  dsimp only
  rw [addressWord_lookup, addressWord_lookup, hw₂, hw₁]
  simp only [install, OpenWorld.mapVal_insert]
  rw [Batteries.RBMap.find?_insert_of_ne _ (cmpOther apart),
    Batteries.RBMap.find?_insert_of_ne _ (cmpOther aCreator),
    Batteries.RBMap.find?_insert_of_eq _ (cmpSelf a),
    Batteries.RBMap.find?_insert_of_eq _ (cmpSelf b)]
  exact ⟨rfl, rfl⟩

end Inv43Creation
