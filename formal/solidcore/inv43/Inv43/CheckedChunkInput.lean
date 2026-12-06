import Inv43.InstalledRead

open SolidCore.Solidity.TypeCheck (CheckedContract)
open SolidCore.Solidity.Source EvmCompiler.Simulation EvmYul

namespace Inv43Creation.CheckedEntry

def constructorBody : Stmt :=
  .block [.memoryLocalize .bytesCalldata "data", .block [.returnPrefixedCode (.var "data")]]

def constructor : FunctionDef :=
  { name := "__constructor", selector? := none
    params := [{ name := "data", ty := .bytesCalldata }]
    paramAbiCleanups := [.memoryEager .none]
    returns := [], body := constructorBody }


def matchesConstructor : Option FunctionDef → Bool
  | some ⟨name, none, false, [⟨param, .bytesCalldata, false⟩], [.memoryEager .none], [],
      .block [.memoryLocalize .bytesCalldata localized,
        .block [.returnPrefixedCode (.var read)]], none⟩ =>
      name == "__constructor" && param == "data" && localized == "data" && read == "data"
  | _ => false

theorem matchesConstructor_sound (fn : Option FunctionDef) :
    matchesConstructor fn = true → fn = some constructor := by
  intro matched
  unfold matchesConstructor at matched
  split at matched
  next =>
    simp only [Bool.and_eq_true, beq_iff_eq] at matched
    obtain ⟨⟨⟨rfl, rfl⟩, rfl⟩, rfl⟩ := matched
    rfl
  next => contradiction

set_option maxRecDepth 8192 in
def bytesValue (payload : List UInt8) : Value := .bytes (payload.map UInt8.toNat)

def context (base : Context) (sender : Word) : Context :=
  { base with sender, value := 0, construction := true }

def initialFrame (payload : List UInt8) : Frame := [("data", bytesValue payload)]

theorem bindsPayload (payload : List UInt8) :
    constructor.initialFrame? [bytesValue payload] = some (initialFrame payload) := by rfl

def entryRuntime (base : Context) (sender : Word) (state : State) (payload : List UInt8) : Runtime :=
  let c := context base sender
  { state :=
      { state with
        selfBalance := SolidCore.Solidity.Shared.addWord
          (SolidCore.Solidity.Shared.Account.balanceAt c.accountBalances c.self) c.value
        worldMutatedSinceAdoption := true }
    locals := [initialFrame payload] }

def localizedRuntime (base : Context) (sender : Word) (state : State) (payload : List UInt8) : Runtime :=
  let (allocated, ref) := (entryRuntime base sender state payload).pushScope.allocMemory (bytesValue payload)
  { allocated with locals := [[], [("data", ref)]] }

theorem localizesPayload (base : Context) (sender : Word) (state : State) (payload : List UInt8) :
    (entryRuntime base sender state payload).pushScope.localizeMemoryLocal .bytesCalldata "data" =
      some (localizedRuntime base sender state payload) := by rfl

def readRuntime (base : Context) (sender : Word) (state : State) (payload : List UInt8) : Runtime :=
  (localizedRuntime base sender state payload).pushScope

theorem readsPayload (base : Context) (sender : Word) (state : State) (payload : List UInt8) :
    (Expr.eval (context base sender) (readRuntime base sender state payload) (.var "data")).caught =
      pure (.ok (bytesValue payload, readRuntime base sender state payload)) := by
  unfold Expr.eval
  rw [Expr.evalFuel]
  have localBinding : (readRuntime base sender state payload).lookupLocal? "data" = some (.memoryRef 0) := by rfl
  have storage : (readRuntime base sender state payload).lookupStorageBase? "data" = none := by rfl
  have deref : (readRuntime base sender state payload).derefMemoryValue (.memoryRef 0) = .ok (bytesValue payload) := by
    change (match Std.HashMap.get? ((∅ : MemoryMap).insert 0 (bytesValue payload)) 0 with
      | some stored => Except.ok stored
      | none => Except.error RevertData.typeMismatch) = _
    simp [Std.HashMap.get?_eq_getElem?]
  rw [storage, localBinding]
  simp only [deref]
  rfl

theorem resolvesPayload (base : Context) (sender : Word) (state : State) (payload : List UInt8) :
    (readRuntime base sender state payload).derefMemoryValueDeep (bytesValue payload) =
      .ok (.bytes (payload.map UInt8.toNat)) := by
  unfold Runtime.derefMemoryValueDeep bytesValue
  rw [Runtime.derefMemoryValueWithFuel] <;> simp

def encodedPayload (payload : List UInt8) : List Byte :=
  wordToBytesBE wordBytes wordBytes ++
    wordToBytesBE wordBytes payload.length ++ abiPadRightWord (payload.map UInt8.toNat)

theorem encodesPayload (payload : List UInt8) :
    abiEncodeValues? [.bytesCalldata] [bytesValue payload] = some (encodedPayload payload) := by
  simp [abiEncodeValues?, Ty.listAbiHeadWords?, Ty.abiHeadWords?, abiEncodeValuesAux?,
    Ty.isDynamicAbi, abiEncodeDynamicPayload?, bytesValue, encodedPayload, List.append_assoc]

def chunkInput (base : Context) (sender : Word) (table : FunctionTable)
    (state : State) (payload : List UInt8) : ChunkInput payload where
  entry :=
    { fuel := 0, table, context := context base sender
      initial := readRuntime base sender state payload, value := bytesValue payload
      next := readRuntime base sender state payload
      constructing := rfl
      read := readsPayload base sender state payload
      resolved := resolvesPayload base sender state payload }
  fn := constructor
  initial := state
  encoded := encodedPayload payload
  encoding := encodesPayload payload

theorem evalEntry (base : Context) (sender : Word) (table : FunctionTable)
    (state : State) (payload : List UInt8) :
    constructor.evalBodyEntry 3 table (context base sender) state [bytesValue payload] =
      some (pure (Result.constructorReturned
        (readRuntime base sender state payload).popScope.popScope (0 :: payload.map UInt8.toNat))) := by
  unfold FunctionDef.evalBodyEntry
  have accepts : constructor.acceptsValue (context base sender).value = true := rfl
  simp only [accepts, ↓reduceIte, bindsPayload]
  change some (Stmt.eval 3 table (context base sender) (entryRuntime base sender state payload) constructorBody) = _
  rw [constructorBody]
  simp only [Stmt.eval, Stmt.evalList, localizesPayload]
  have pureBind {α β : Type} (x : α) (f : α → SolI β) :
      pure x >>= f = f x := rfl
  simp only [pureBind]
  have constructing : (!(context base sender).construction) = false := rfl
  simp only [constructing, Bool.false_eq_true, ite_false]
  rw [show (localizedRuntime base sender state payload).pushScope =
    readRuntime base sender state payload from rfl]
  simp only [readsPayload, pureBind, resolvesPayload]
  rfl

/-- Execute a checked constructor once its definition has been selected. -/
theorem checkedCallOf (contract : CheckedContract)
    (selected : contract.program.constructorFunctionFor? contract.decl = some constructor)
    (base : Context) (sender : Word) (state : State) (payload : List UInt8) :
    contract.constructWithContextTree 3 base state sender 0 [bytesValue payload] =
    some (pure (CallResult.returned
      { (entryRuntime base sender state payload).state with
          constructorOutput? := some (0 :: payload.map UInt8.toNat), rawReturnData? := none } [])) := by
  simp only [CheckedContract.constructWithContextTree, selected]
  unfold FunctionDef.call
  change (constructor.evalBodyEntry 3 contract.core.table (context base sender) state
    [bytesValue payload]).map (Functor.map (constructor.callBodyResult state)) = _
  rw [evalEntry]
  rfl

end Inv43Creation.CheckedEntry
