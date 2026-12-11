import Trading38PermitBooks
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Auth
private structure PermitSnapshot where
  locked : Nat
  ownerBalance : Nat
  supply : Nat
  nonce : Nat
  allowance : Nat
  lockedAllowance : Nat
  deriving DecidableEq
private inductive PermitObservation where
  | returned : PermitSnapshot → PermitObservation
  | error : String → PermitSnapshot → PermitObservation
  | panic : Nat → PermitSnapshot → PermitObservation
  | empty : PermitSnapshot → PermitObservation
  deriving DecidableEq
private def signer : Nat := 721457446580647751014191829380889690493307935711
private def snapshot (s : State) : PermitSnapshot :=
  ⟨s.loadSlot (balanceSlot lock),s.loadSlot (balanceSlot signer),s.loadSlot 2,
    s.loadSlot (nonceSlot signer),s.loadSlot (Trading38.Allowance.slot signer 3),s.loadSlot (Trading38.Allowance.slot lock 3)⟩
private def context (time msgValue : Nat) :=
  {pairModel.core.context with
    sender:=2
    self:=4
    value:=msgValue
    blockEnv:={pairModel.core.context.blockEnv with chainid:=1,timestamp:=time}}
private def observe (tree : Option (SolI CallResult)) : Option PermitObservation := do
  let some tree := tree | none
  match SolI.runWith [] tree with
  | .ok (.returned s []) => some (.returned (snapshot s))
  | .ok (.reverted s (.error reason)) => some (.error reason (snapshot s))
  | .ok (.reverted s (.panic code)) => some (.panic code (snapshot s))
  | .ok (.reverted s .empty) => some (.empty (snapshot s))
  | _ => none
private def seed := ((State.empty.storeSlot 2 1001).storeSlot (balanceSlot lock) 1000).storeSlot (balanceSlot signer) 1
private def invoke (s : State) (owner value vv rr ss time msgValue : Nat) :=
  pairModel.callTargetWithContextTree 50000 (.name "permit") (context time msgValue) s
    (permitArgs owner 3 value 100 vv rr ss)
private def seven : Nat × Nat × Nat := ⟨27,87930029239319193140799807342790720084280638812145875648394904125694191106410,10098112970091208156497626241374892897901515892019777079672235978399911906808⟩
private def zero : Nat × Nat × Nat := ⟨28,86299484646448809784269289425301311456587904879008592354272253493481057019980,30350161622829311403633628534810438467361069829810914129594328510666069440006⟩
private def maximum : Nat × Nat × Nat := ⟨27,45204942220106241049092198333087287693786630020655858408921567831678842993058,49167131557559258999720408347091144913653855695525736506243615011452077839680⟩
private def callSigned (s : State) (value : Nat) (signature : Nat × Nat × Nat) (time := 100) (msgValue := 0) :=
  invoke s signer value signature.1 signature.2.1 signature.2.2 time msgValue
private def replay : Option PermitObservation := do
  let some first := callSigned seed 7 seven | none
  let .ok (.returned after []) := SolI.runWith [] first | none
  observe (callSigned after 7 seven)
-- Complete current permit calls use real secp256k1 test-vector signatures and the built-in precompile.
set_option maxHeartbeats 3000000 in
theorem permitBoundaries :
    observe (callSigned seed 7 seven)=some (.returned ⟨1000,1,1001,1,7,0⟩) ∧
    replay=some (.error "ERC2612 invalid signer" ⟨1000,1,1001,1,7,0⟩) ∧
    observe (callSigned seed 7 seven 101)=some (.error "ERC2612 permit expired" ⟨1000,1,1001,0,0,0⟩) ∧
    observe (invoke seed (signer+1) 7 seven.1 seven.2.1 seven.2.2 100 0)=some (.error "ERC2612 invalid signer" ⟨1000,1,1001,0,0,0⟩) ∧
    observe (callSigned seed (R-1) maximum)=some (.returned ⟨1000,1,1001,1,R-1,0⟩) ∧
    observe (callSigned (seed.storeSlot (nonceSlot signer) (R-1)) 7 seven)=some (.panic 17 ⟨1000,1,1001,R-1,0,0⟩) ∧
    observe (callSigned seed 0 zero)=some (.returned ⟨1000,1,1001,1,0,0⟩) ∧
    observe (invoke seed signer 7 seven.1 seven.2.1 (R-1) 100 0)=some (.error "Authorization signature has invalid s" ⟨1000,1,1001,0,0,0⟩) ∧
    observe (invoke seed signer 7 0 seven.2.1 seven.2.2 100 0)=some (.error "Authorization signature has invalid v" ⟨1000,1,1001,0,0,0⟩) ∧
    observe (callSigned seed 7 seven 100 1)=some (.empty ⟨1000,1,1001,0,0,0⟩) := by native_decide
end Trading38.Auth
