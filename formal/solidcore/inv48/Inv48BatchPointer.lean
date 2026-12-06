import Inv48PreLoopJoinDecode
import Inv48AbiPointers
open SolidCore.Solidity.Source EvmCompiler.Simulation
namespace Inv48.BatchPointer
open Inv48.PreLoopJoin
set_option maxRecDepth 65536
set_option maxHeartbeats 20000000

/-- The operations wrapper's fourth parameter is a dynamic calldata tuple with a one-word head. -/
def pointerCheck : Bool := Inv48.OperationsWrapperArgs.wrapper.any fun fn =>
  match (Inv48.BatchLoopClosure.batchDecl fn).ty with
  | .tuple _ => (Inv48.BatchLoopClosure.batchDecl fn).ty.isDynamicAbi &&
      ((Inv48.BatchLoopClosure.batchDecl fn).ty.abiHeadWords? == some 1) &&
      (ABI.Ty.abiHeadWords? (Inv48.BatchLoopClosure.batchDecl fn).ty == some 1)
  | _ => false
theorem checkedPointer : pointerCheck = true := by native_decide

theorem batchShape (fn : FunctionDef) (found : Inv48.OperationsWrapperArgs.wrapper = some fn) :
    ∃ tys, (Inv48.BatchLoopClosure.batchDecl fn).ty = .tuple tys ∧
      (Ty.tuple tys).isDynamicAbi = true ∧ (Ty.tuple tys).abiHeadWords? = some 1 ∧
      ABI.Ty.abiHeadWords? (.tuple tys) = some 1 := by
  have h := checkedPointer
  simp only [pointerCheck,found,Option.any_some] at h
  revert h
  generalize (Inv48.BatchLoopClosure.batchDecl fn).ty = ty
  intro h
  cases ty <;> simp only [Bool.false_eq_true] at h
  rename_i tys
  simp only [Bool.and_eq_true,beq_iff_eq] at h
  exact ⟨tys,rfl,h.1.1,h.1.2,h.2⟩

theorem shape (fn : FunctionDef) (found : Inv48.OperationsWrapperArgs.wrapper = some fn) :
    fn.paramAbiCleanups = [.uint 256,.uint 256,.uint 256,batchCleanup fn] ∧
      ABI.AbiCleanup.decodeLazy (batchCleanup fn) = true := by
  have md :=  checkedDecodeMetadata
  simp only [decodeMetadataCheck,found,Option.any_some,Bool.and_eq_true,beq_iff_eq] at md
  have pref :=  Inv48.SimpleWrapperArgs.abiCleanupsP.sound _ md.1.1
  refine ⟨?_,md.2⟩
  have split := (List.take_append_drop 3 fn.paramAbiCleanups).symm
  rw [pref] at split
  cases tail : fn.paramAbiCleanups.drop 3 with
  | nil => simp [tail] at md
  | cons c cs =>
    cases cs with
    | cons d ds => simp [tail] at md
    | nil =>
      have full : fn.paramAbiCleanups = [.uint 256,.uint 256,.uint 256,c] := by
        simpa [Inv48.SimpleWrapperArgs.abiCleanupsP,Inv48.SimpleWrapperArgs.uintCleanupP,tail] using! split
      have eq : batchCleanup fn = c := by unfold batchCleanup; rw [full]; rfl
      simpa only [eq] using full

/-- A successful decode of the actual entry calldata covers the full four-word head. -/
theorem headPresent (fn : FunctionDef) (found : Inv48.OperationsWrapperArgs.wrapper = some fn)
    (data : List Byte) (values : List Value)
    (decoded : ABI.decodeFunctionArgs? fn data = .ok values) : 128 ≤ data.length := by
  obtain ⟨cleanups,lazy⟩ := shape fn found
  obtain ⟨params,_⟩ := Inv48.BatchLoopClosure.actualParameters fn found
  obtain ⟨tys,ty,_,_,abiHead⟩ := batchShape fn found
  simp only [ABI.decodeFunctionArgs?,params,cleanups,Inv48.WrapperArgs.params,ty,
    List.cons_append,List.nil_append,List.map_cons,List.map_nil,List.length_cons,List.length_nil,
    show ABI.AbiCleanup.decodeLazy (.uint 256) = true from rfl,lazy] at decoded
  unfold ABI.decodeArgsWith? at decoded
  have heads : ABI.Ty.listAbiHeadWords? [Ty.uint256,Ty.uint256,Ty.uint256,Ty.tuple tys] = some 4 := by
    simp [ABI.Ty.listAbiHeadWords?,abiHead,show ABI.Ty.abiHeadWords? Ty.uint256 = some 1 from rfl]
  by_contra short
  have lt : data.length < ABI.wordBytes * 4 := by
    simp only [ABI.wordBytes]; omega
  simp [heads,lt,ABI.abiArgOpt,Bind.bind,Except.bind] at decoded

/-- PR3's external decoder wraps the decoded batch in the calldata pointer read from
the actual entry calldata head; the three scalar words pass through unchanged. -/
theorem attached (fn : FunctionDef) (found : Inv48.OperationsWrapperArgs.wrapper = some fn)
    (data : List Byte) (p a b : Nat) (rawBatch : Value)
    (decoded : ABI.decodeFunctionArgs? fn data = .ok [.word p,.word a,.word b,rawBatch]) :
    ∃ off, ABI.readWord? data 96 = some off ∧
      abiDecodeWithPointers% fn data =
        .ok [.word p,.word a,.word b,.abiLazy (.calldataPointer (ABI.selectorBytes + off)) rawBatch] := by
  have long := headPresent fn found data _ decoded
  obtain ⟨cleanups,lazy⟩ := shape fn found
  obtain ⟨params,_⟩ := Inv48.BatchLoopClosure.actualParameters fn found
  obtain ⟨tys,ty,dyn,head,_⟩ := batchShape fn found
  have read : ∃ off, ABI.readWord? data 96 = some off := by
    simp only [ABI.readWord?,ABI.readBytes?,ABI.wordBytes,List.length_drop]
    simp only [show 32 ≤ data.length - 96 by omega,ite_true]
    exact ⟨_,rfl⟩
  obtain ⟨off,read⟩ := read
  refine ⟨off,read,?_⟩
  unfold_abi_private
  rw [decoded]
  simp only [params,cleanups,Inv48.WrapperArgs.params,ty,List.cons_append,List.nil_append,
    List.map_cons,List.map_nil,List.length_cons,List.length_nil,List.zip_cons_cons,List.zip_nil_right,
    Bind.bind,Except.bind,beq_self_eq_true,ite_true]
  unfold_abi_private
  unfold_abi_private
  unfold_abi_private
  unfold_abi_private
  unfold_abi_private
  simp [head,dyn,lazy,read,ABI.abiArgOpt,ABI.wordBytes,Bind.bind,Except.bind,Pure.pure,Except.pure,
    show Ty.abiHeadWords? .uint256 = some 1 from rfl]

#print axioms attached

/-- The decoded entry arguments are three scalar words and a plain batch value; the
batch argument actually bound to the frame is that value behind the calldata pointer
whose offset is read from the actual entry calldata head. -/
def Entry (data : List Byte) (args : List Value) (p a b : Nat) (rawBatch : Value) : Prop :=
  ∃ off plain, args = [.word p,.word a,.word b,plain] ∧
    ABI.readWord? (data.drop ABI.selectorBytes) 96 = some off ∧
    rawBatch = .abiLazy (.calldataPointer (ABI.selectorBytes + off)) plain

end Inv48.BatchPointer
