import Trading38TokenHistory
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Auth
private structure TokenSnapshot where
  locked : Nat
  ownerBalance : Nat
  supply : Nat
  nonce : Nat
  allowance : Nat
  lockedAllowance : Nat
  deriving DecidableEq
private inductive TokenObservation where
  | returned : TokenSnapshot → TokenObservation
  | error : String → TokenSnapshot → TokenObservation
  | panic : Nat → TokenSnapshot → TokenObservation
  | empty : TokenSnapshot → TokenObservation
  deriving DecidableEq
private def signer : Nat := 721457446580647751014191829380889690493307935711
private def snapshot (s : State) : TokenSnapshot :=
  ⟨s.loadSlot (balanceSlot lock),s.loadSlot (balanceSlot signer),s.loadSlot 2,
    s.loadSlot (nonceSlot signer),s.loadSlot (Trading38.Allowance.slot signer 3),s.loadSlot (Trading38.Allowance.slot lock 3)⟩
private def context (time msgValue : Nat) :=
  {pairModel.core.context with
    sender:=2
    self:=4
    value:=msgValue
    blockEnv:={pairModel.core.context.blockEnv with chainid:=1,timestamp:=time}}
private def observe (tree : Option (SolI CallResult)) : Option TokenObservation := do
  let some tree := tree | none
  match SolI.runWith [] tree with
  | .ok (.returned s []) | .ok (.returned s [.word 1]) => some (.returned (snapshot s))
  | .ok (.reverted s (.error reason)) => some (.error reason (snapshot s))
  | .ok (.reverted s (.panic code)) => some (.panic code (snapshot s))
  | .ok (.reverted s .empty) => some (.empty (snapshot s))
  | _ => none
private def seed := ((State.empty.storeSlot 2 1001).storeSlot (balanceSlot lock) 1000).storeSlot (balanceSlot signer) 1
private def invoke (s : State) (owner value vv rr ss time msgValue : Nat) :=
  pairModel.callTargetWithContextTree 50000 (.name "permit") (context time msgValue) s
    (permitArgs owner 3 value 100 vv rr ss)
private def seven : Nat × Nat × Nat := ⟨27,87930029239319193140799807342790720084280638812145875648394904125694191106410,10098112970091208156497626241374892897901515892019777079672235978399911906808⟩
private def maximum : Nat × Nat × Nat := ⟨27,45204942220106241049092198333087287693786630020655858408921567831678842993058,49167131557559258999720408347091144913653855695525736506243615011452077839680⟩
private def callSigned (s : State) (value : Nat) (signature : Nat × Nat × Nat) (time := 100) (msgValue := 0) :=
  invoke s signer value signature.1 signature.2.1 signature.2.2 time msgValue
private def nextState (tree : Option (SolI CallResult)) : Option State := do
  let some tree := tree | none
  match SolI.runWith [] tree with
  | .ok (.returned s _) => some s
  | _ => none
private def transferFrom (s : State) (owner dst value : Nat) :=
  pairModel.callTargetWithContextTree 50000 (.name "transferFrom") {context 100 0 with sender:=3} s [.word owner,.word dst,.word value]
private def direct (s : State) :=
  pairModel.callTargetWithContextTree 50000 (.name "transfer") {context 100 0 with sender:=signer} s [.word lock,.word 1]
private def clear (s : State) :=
  pairModel.callTargetWithContextTree 50000 (.name "approve") {context 100 0 with sender:=signer} s [.word 3,.word 0]
private def afterPermit (value : Nat) (signature : Nat × Nat × Nat) (next : State → Option (SolI CallResult)) : Option TokenObservation := do
  let state ← nextState (callSigned seed value signature)
  observe (next state)
private def clearThenLock : Option TokenObservation := do
  let state ← nextState (callSigned seed 7 seven)
  let cleared ← nextState (clear state)
  observe (transferFrom cleared lock signer 1)
private def clearThenOwner : Option TokenObservation := do
  let state ← nextState (callSigned seed (R-1) maximum)
  let cleared ← nextState (clear state)
  observe (transferFrom cleared signer lock 1)
set_option maxHeartbeats 3000000 in
theorem tokenBoundaries :
    afterPermit 7 seven (fun s=>transferFrom s signer lock 1)=some (.returned ⟨1001,0,1001,1,6,0⟩) ∧
    afterPermit (R-1) maximum (fun s=>transferFrom s signer lock 1)=some (.returned ⟨1001,0,1001,1,R-1,0⟩) ∧
    afterPermit 7 seven direct=some (.returned ⟨1001,0,1001,1,7,0⟩) ∧
    clearThenLock=some (.error "ERC20 transfer amount exceeds spender allowance" ⟨1000,1,1001,1,0,0⟩) ∧
    afterPermit 7 seven (fun s=>transferFrom s signer signer 1)=some (.returned ⟨1000,1,1001,1,6,0⟩) ∧
    clearThenOwner=some (.error "ERC20 transfer amount exceeds spender allowance" ⟨1000,1,1001,1,0,0⟩) := by native_decide
end Trading38.Auth
