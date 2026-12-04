import Inv48CollateralCloneStageRecover
open SolidCore.Solidity.Source EvmCompiler.Simulation
namespace Inv48.CollateralCloneStage
open Inv48.CollateralMinimum Inv48.CloneRead Inv48.CloneGetters
set_option maxRecDepth 65536
set_option maxHeartbeats 20000000

/-- Original canonical code/config assumptions, at the actual helper caller.
No recovered runtime equality or successful helper execution is assumed. -/
structure Deployment (c : Context) (caller : Runtime) where
  /-- The 20 implementation-address bytes embedded in the EIP-1167 forwarder. -/
  implementation : List Nat
  /-- The 31 big-endian universe-id bytes appended as the first immutable argument. -/
  universeBytes : List Nat
  /-- The 20 reputation-token address bytes appended after the universe bytes. -/
  token : List Nat
  /-- The implementation address occupies exactly 20 bytes. -/
  hi : implementation.length = 20
  /-- The universe argument occupies exactly 31 bytes, so it decodes below `2^248`. -/
  hu : universeBytes.length = 31
  /-- The token argument occupies exactly 20 bytes. -/
  ht : token.length = 20
  /-- Every universe-argument entry is a byte. -/
  cu : ∀ b ∈ universeBytes, b < 256
  /-- Every token-argument entry is a byte. -/
  ct : ∀ b ∈ token, b < 256
  /-- The executing account address fits in one 256-bit word. -/
  selfFit : c.self < Inv48.SymbolicClone.R
  /-- At the helper caller, the executing account's code is the canonical clone runtime code. -/
  code : caller.state.envAccountCode c c.self = runtimeCode implementation universeBytes token
  /-- Address word stored in the `securityPool` immutable, the `oracleExposure` call target. -/
  root : Nat
  /-- Compiler metadata for the `securityPool` immutable. -/
  field : ImmutableField
  /-- The source context resolves `securityPool` to `field`. -/
  found : c.immutableField? "securityPool" = some field
  /-- The caller's immutable storage holds `root` under `securityPool`. -/
  stored : caller.state.immutable? "securityPool" = some (.word root)
  /-- Coercing `root` to the immutable's declared type returns it unchanged. -/
  coercion : field.ty.coerceValue? (.word root) = some (.word root)
  /-- The `securityPool` address word is below `2^256`. -/
  rootFit : root < Inv32Division.R
  /-- `securityPool` is not the executing account, so the staticcall leaves this contract. -/
  away : wordEq root c.self = false

/-- Calldata for `oracleExposure(uint248)`: selector `0x9b2a60db` followed by the decoded
universe id as one ABI word. -/
def bytes (d : Deployment c caller) := Inv12.wireBytes 2603245787 [decode d.universeBytes]

/-- The precise frame, heap allocation and world facts used at the suspension. -/
structure Facts (s : Slice trace out) (d : Deployment s.context s.caller) : Prop where
  /-- The `universeId()` prefix of the read slice performs no external interactions. -/
  prefixEmpty : s.prefixTrace = []
  /-- The `oracleExposure` argument local holds the decoded universe id. -/
  sourceLocal : s.start.lookupLocal? universeView = some (.word (decode d.universeBytes))
  /-- Exact scope stack: the newest `tmp` (zero, awaiting the call result) shadows the hoisted
  universe copy, two empty block scopes follow, and the outermost scope is the zeroed `_ret0`
  of `aggregateExposureAttoEth()`. -/
  locals : s.start.locals = [[(tmp,.word 0),(universeView,.word (decode d.universeBytes)),
    (tmp,.word (decode d.universeBytes))],[],[],[("_ret0",.word 0)]]
  /-- Chain state at the suspension equals the caller's: the prefix performs no writes. -/
  world : s.start.state = s.caller.state
  /-- Scratch state at the suspension equals the caller's. -/
  scratch : s.start.scratch = s.caller.scratch
  /-- The prefix allocates exactly one memory object, the copied clone code. -/
  nextMemory : s.start.nextMemory = s.caller.nextMemory+1
  /-- The free-memory byte pointer advances by 128 bytes for that allocation. -/
  nextMemoryByte : s.start.nextMemoryByte = s.caller.nextMemoryByte+128
  /-- The new memory object at the caller's former `nextMemory` holds the clone runtime code. -/
  memory : s.start.loadMemory? s.caller.nextMemory =
    some (.bytes (runtimeCode d.implementation d.universeBytes d.token))

theorem facts (s : Slice trace out) (d : Deployment s.context s.caller)
    (enough : 46 ≤ s.n) : Facts s d := by
  have entry := s.entry
  have inner : s.inner = scalarFrame s.caller := by
    simpa [internalCallEnter?,InternalFunction.initialFrame?,aggregateFn,
      InternalFunction.returnDefaultBindings,BindingDecl.bindArgsRef?,BindingDecl.defaultBinding,
      Ty.defaultValue,scalarFrame] using (congrArg (Option.map Prod.fst) entry).symm
  obtain ⟨n,eq⟩ := Nat.exists_eq_add_of_le' enough
  have run := s.prefixRun
  rw [eq,inner,prefixPure n s.context (scalarFrame s.caller).pushScope.pushScope.pushScope d.implementation d.universeBytes d.token
    d.hi d.hu d.ht d.cu d.ct d.selfFit d.code] at run
  have pureResult {a : Result} {tr : Interaction.Transcript} {b : Result}
      (h : Interaction.Executes (pure a : SolI Result) tr (.ok b)) : tr = [] ∧ b = a := by
    cases h
    exact ⟨rfl,rfl⟩
  obtain ⟨empty,same⟩ := pureResult run
  have start : s.start = oracleStage (scalarFrame s.caller).pushScope.pushScope.pushScope
      (runtimeCode d.implementation d.universeBytes d.token) (decode d.universeBytes) := Result.normal.inj same
  constructor
  · exact empty
  · rw [start]
    simp [oracleStage,universeStage,scalarFrame,post,
      Runtime.allocMemory,Runtime.declareLocal,LocalEnv.declare,Runtime.pushScope,
      Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?,tmp,Inv03.Bodies.tmp,
      Inv32CeilFlags.h0,universeView]
  · rw [start]
    simp [oracleStage,universeStage,scalarFrame,post,Runtime.allocMemory,
      Runtime.declareLocal,LocalEnv.declare,Runtime.pushScope]
  · rw [start]; rfl
  · rw [start]; rfl
  · rw [start]; rfl
  · rw [start]
    simpa [oracleStage,universeStage,Runtime.declareLocal,Runtime.pushScope,scalarFrame] using
      canonical_memory_bytes s.caller d.implementation d.universeBytes d.token d.hi d.hu d.ht
  · rw [start]
    simp [oracleStage,universeStage,scalarFrame,post,Runtime.allocMemory,
      Runtime.declareLocal,Runtime.pushScope,Runtime.loadMemory?,MemoryMap.lookup?,MemoryMap.insertLoop]

theorem bindings (s : Slice trace out) (d : Deployment s.context s.caller)
    (enough : 46 ≤ s.n) :
    (Inv48.Minima.oracleData 2603245787 universeView).evalWithRuntimeByContext s.context s.start =
      .ok (.bytes (bytes d),s.start) ∧
    (Expr.immutable "securityPool").evalWithRuntimeByContext s.context s.start =
      .ok (.word d.root,s.start) := by
  have f := facts s d enough
  exact ⟨Inv48.Minima.oracleCalldata s.context s.start _ _ _ (by decide)
      (universe_bounds _ d.hu d.cu) f.sourceLocal,
    Inv48.Minima.immutableRead s.context s.start _ d.field d.root d.found
      (by rw [f.world]; exact d.stored) d.coercion⟩
end Inv48.CollateralCloneStage
