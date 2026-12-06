import Inv43.SuffixExecution

open SolidCore.Solidity.Source EvmCompiler.Simulation EvmYul
open Inv43Creation Inv43Creation.CheckedEntry

namespace Inv43StoreSuffix

private theorem pureBind {α β : Type} (x : α) (next : α → SolI β) :
    pure x >>= next = next x := rfl

private theorem requestBind {α β : Type} (q : Query) (k : Answer q → SolI α)
    (next : α → SolI β) :
    (.request q k : SolI α) >>= next = .request q (fun a => k a >>= next) := rfl

private theorem caughtPure {α : Type} (x : α) :
    (pure x : SolI α).caught = pure (.ok x) := rfl

def exchanges (c : Context) (r : Runtime) (leftPayload rightPayload : List UInt8)
    (first second : CreateResponse) : Interaction.Transcript :=
  [{ query := .external (snapshotWorld c r.state) (.create (chunkRequest c ((encodedPayload leftPayload).map normByte))),
     answer := first },
   { query := .external first.postWorld (.create (chunkRequest c ((encodedPayload rightPayload).map normByte))),
     answer := second }]

def afterBoth (c : Context) (r : Runtime) (leftPayload rightPayload : List UInt8) (first second : CreateResponse) : Runtime :=
  resumed c (resumed c r ((encodedPayload leftPayload).map normByte) first) ((encodedPayload rightPayload).map normByte) second

theorem suffixExecutes (fuel : Nat) (table : FunctionTable) (c : Context) (r : Runtime)
    (src left right : Nat) (half a b : Word) (leftPayload rightPayload : List UInt8) (first second : CreateResponse)
    (frame : r.locals = reachedLocals src left right half a b)
    (leftReached : r.loadMemory? left = some (bytesValue leftPayload))
    (rightReached : r.loadMemory? right = some (bytesValue rightPayload))
    (h₁ : first.address.toNat ≠ 0) (h₂ : second.address.toNat ≠ 0) :
    let final := withOutputs (afterBoth c r leftPayload rightPayload first second) src left right half
      (u256ToWord first.address) (u256ToWord second.address)
    (Stmt.evalList (fuel+1) table c r suffix).Executes (exchanges c r leftPayload rightPayload first second)
      (.ok (.normal final)) := by
  dsimp only [suffix, exchanges]
  rw [Stmt.evalList]
  have firstAssignment := assignBuffer fuel table c r src left right half a b leftPayload false frame leftReached
  simp only [Bool.false_eq_true, ite_false] at firstAssignment
  rw [firstAssignment, requestBind]
  refine Interaction.Executes.request ?_ ?_
  rw [replySuccess c r _ first h₁, caughtPure, pureBind, pureBind]
  let mid := withOutputs (resumed c r ((encodedPayload leftPayload).map normByte) first)
    src left right half (u256ToWord first.address) b
  change (Stmt.evalList (fuel+1) table c mid [put "secondChunk" "second"]).Executes _ _
  rw [Stmt.evalList]
  have secondAssignment := assignBuffer fuel table c mid src left right half
    (u256ToWord first.address) b rightPayload true rfl rightReached
  simp only [ite_true] at secondAssignment
  rw [secondAssignment, requestBind]
  refine Interaction.Executes.request ?_ ?_
  rw [replySuccess c mid _ second h₂, caughtPure, pureBind, pureBind]
  simp only [Stmt.evalList]
  exact .done _

theorem sequentialExecutes (fuel : Nat) (c : Context) (r : Runtime)
    (leftPayload rightPayload : List UInt8) (first second : CreateResponse)
    (h₁ : first.address.toNat ≠ 0) (h₂ : second.address.toNat ≠ 0) :
    (sequential fuel c r (encodedPayload leftPayload) (encodedPayload rightPayload)).Executes
      (exchanges c r leftPayload rightPayload first second)
      (.ok (.word (u256ToWord first.address), .word (u256ToWord second.address),
        afterBoth c r leftPayload rightPayload first second)) := by
  unfold sequential exchanges
  rw [creationTree, requestBind]
  refine Interaction.Executes.request ?_ ?_
  rw [afterFirst fuel c r ((encodedPayload leftPayload).map normByte) (encodedPayload rightPayload) first h₁]
  refine Interaction.Executes.request ?_ ?_
  rw [afterSecond c r ((encodedPayload leftPayload).map normByte) (encodedPayload rightPayload) first second h₂]
  exact .done _

theorem returnsAfterScopes (r : Runtime) (src left right : Nat) (half a b : Word) :
    collectReturnBindingsRef outputs (withOutputs r src left right half a b).popScope.popScope =
      .ok [.word a, .word b] := by
  have deref (rt : Runtime) (w : Word) : rt.derefMemoryValueDeep (.word w) = .ok (.word w) := by
    unfold Runtime.derefMemoryValueDeep
    rw [Runtime.derefMemoryValueWithFuel] <;> first | rfl | simp
  simp [collectReturnBindingsRef, collectReturnBindingsRef.collect, outputs,
    Runtime.lookupLocal?, Runtime.popScope, withOutputs, reachedLocals,
    LocalEnv.lookup?, Frame.lookup?, Bind.bind, Except.bind, deref, Ty.coerceValue?]

end Inv43StoreSuffix
