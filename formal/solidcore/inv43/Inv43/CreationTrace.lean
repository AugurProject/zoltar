import Inv43.CreationWorld

open SolidCore.Solidity.Source EvmCompiler.Simulation EvmYul

namespace Inv43Creation

private theorem pureBind {α β : Type} (a : α) (next : α → SolI β) :
    pure a >>= next = next a := rfl

private theorem requestBind {α β : Type} (q : Query) (resume : Answer q → SolI α)
    (next : α → SolI β) :
    (.request q resume : SolI α) >>= next =
      .request q (fun answer => resume answer >>= next) := rfl

def creation (encodedArgs : List Byte) : Expr :=
  .contractCreate "CreationCodeChunk" (.byteArray encodedArgs) (.word 0) none true

def resumed (c : Context) (r : Runtime) (args : List Byte) (response : CreateResponse) : Runtime :=
  Runtime.recordExternalInteraction
    { r with state := adoptWorld response.postWorld c r.state } (.contractCreation (decodeCreateResponse response "CreationCodeChunk" args 0 none))

def reply (c : Context) (r : Runtime) (args : List Byte) (response : CreateResponse) :
    SolI (Value × Runtime) :=
  if (decodeCreateResponse response "CreationCodeChunk" args 0 none).success then
    pure (.word (u256ToWord response.address), resumed c r args response)
  else
    throw (SolidityFailure.revert (.fromRawBytes (byteArrayToBytes response.returnData)))

theorem creationTree (fuel : Nat) (c : Context) (r : Runtime) (args : List Byte) :
    Expr.evalFuel (fuel+2) c r (creation args) =
      .request (.external (snapshotWorld c r.state) (.create (chunkRequest c (args.map normByte))))
        (reply c r (args.map normByte)) := by
  rw [creation, Expr.evalFuel]
  simp only [Expr.evalFuel]
  have raw : isRawCreateName "CreationCodeChunk" = false := by decide
  have zero : (liftM (Value.word (normWord 0)).expectWord : SolI Word) = pure 0 := rfl
  simp only [raw, Bool.false_eq_true, ite_false, pureBind, zero, Value.asBytes?]
  have normalized : (args.map normByte).map normByte = args.map normByte := by
    induction args with
    | nil => rfl
    | cons b rest ih => simp [normByte, SolidCore.Solidity.Shared.Account.byte, ih]
  rw [normalized]
  change (emitContractCreation c r.state "CreationCodeChunk" (args.map normByte) 0 none >>= _) = _
  unfold emitContractCreation chunkRequest
  dsimp only
  rw [requestBind]
  congr 1
  funext response
  change (if (decodeCreateResponse response "CreationCodeChunk" (args.map normByte) 0 none).success
    || false || (false && _) then _ else _) = _
  simp only [Bool.false_and, Bool.or_false]
  rfl

theorem resumeSnapshot (c : Context) (r : Runtime) (args : List Byte) (response : CreateResponse) :
    snapshotWorld c (resumed c r args response).state = response.postWorld := rfl

theorem replySuccess (c : Context) (r : Runtime) (args : List Byte) (response : CreateResponse)
    (nonzero : response.address.toNat ≠ 0) :
    reply c r args response = pure (.word (u256ToWord response.address), resumed c r args response) := by
  have success : (decodeCreateResponse response "CreationCodeChunk" args 0 none).success = true := by
    simpa [decodeCreateResponse, u256ToWord] using nonzero
  simp only [reply, success, ite_true]

def sequential (fuel : Nat) (c : Context) (r : Runtime) (left right : List Byte) :
    SolI (Value × Value × Runtime) := do
  let (a, mid) ← Expr.evalFuel (fuel+2) c r (creation left)
  let (b, last) ← Expr.evalFuel (fuel+2) c mid (creation right)
  pure (a, b, last)

/-- Exposes the actual second request after feeding the first successful
    answer. Its world is the first answer's adopted post-world. -/
theorem afterFirst (fuel : Nat) (c : Context) (r : Runtime) (left right : List Byte)
    (first : CreateResponse) (nonzero : first.address.toNat ≠ 0) :
    (reply c r left first >>= fun (a, mid) => do
      let (b, last) ← Expr.evalFuel (fuel+2) c mid (creation right)
      pure (a, b, last)) =
    .request (.external first.postWorld (.create (chunkRequest c (right.map normByte))))
      (fun second => reply c (resumed c r left first) (right.map normByte) second >>= fun (b, last) =>
        pure (.word (u256ToWord first.address), b, last)) := by
  rw [replySuccess c r left first nonzero]
  change (Expr.evalFuel (fuel+2) c (resumed c r left first) (creation right) >>= _) = _
  rw [creationTree, resumeSnapshot]
  rfl

theorem afterSecond (c : Context) (r : Runtime) (left right : List Byte)
    (first second : CreateResponse) (nonzero : second.address.toNat ≠ 0) :
    (reply c (resumed c r left first) (right.map normByte) second >>= fun (b, last) =>
        pure (Value.word (u256ToWord first.address), b, last)) =
    pure (.word (u256ToWord first.address), .word (u256ToWord second.address),
      resumed c (resumed c r left first) (right.map normByte) second) := by
  rw [replySuccess c _ (right.map normByte) second nonzero]
  rfl

end Inv43Creation
