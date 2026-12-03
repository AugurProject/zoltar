import Execution

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
open Inv39.Current Inv39.CommittedWrites
namespace Inv39.FactoryExecution

set_option maxHeartbeats 2000000
attribute [local irreducible] key target freshRun initializeRun constructedState model

private def owner : Nat := 8
private def parent : Nat := 3
private def outcome : Nat := 1
private def child := key parent outcome
private def receiver := target owner child
private def tracked (k : Nat) : Prop := k = child

private def initialFactory : State :=
  applyWrites State.empty [(rowBase parent, 12), (rowBase parent + 1, 567),
    (snapshotSlot parent, 23), (snapshotSlot child, 99), (countSlot, 4),
    (rowBase child, 17), (outcomeLengthSlot parent, 1),
    (keccakWord (storageWordBytes (outcomeLengthSlot parent)), 8)]

private def initial : World := ⟨initialFactory, fun _ => State.empty⟩
private def selected := freshRun initial owner parent outcome false

private def installsAtLength (length : Nat) : Bool :=
  let w := { initial with factory := initial.factory.storeSlot (outcomeLengthSlot parent) length }
  (freshRun w owner parent outcome false).isSome

example : installsAtLength (2^64 - 1) = true := by native_decide
example : installsAtLength (2^64) = false := by native_decide

private def returned : Option World → World
  | some post => post
  | none => initial

@[irreducible] private def installed := returned selected
private def didInstall : Option World → Bool
  | some _ => true
  | none => false

private theorem captured (run : Option World) (ok : didInstall run = true) :
    run = some (returned run) := by
  cases run with
  | none => contradiction
  | some => rfl

private theorem returnedInstall : freshRun initial owner parent outcome false = some installed := by
  unfold installed
  exact captured selected (by native_decide)

private def clears (query : Nat) : Init.Edit × State → Bool
  | (.scalar slot _ _, _) => decide (Shared.norm slot ≠ Shared.norm query)
  | (.metadata slot _ bytes, prior) =>
      decide (Shared.norm slot ≠ Shared.norm query) &&
        (List.range (max (bytes.length + 1) (oldChunks prior slot))).all
          (fun i => decide (Shared.norm (storageBytesLongDataSlot slot i) ≠ Shared.norm query))

private theorem clearMetadata :
    Inv39.InitializerCap.MetadataSeparated (fun _ => False) (constructedState owner child)
      child (repNumber initial.factory) := by
  refine ⟨?_, fun _ impossible => False.elim impossible⟩
  let number := repNumber initial.factory
  let replay := metadataReplay (constructedState owner child) child number
    (Inv39.InitializerCap.writtenName number) (Inv39.InitializerCap.writtenSymbol number)
  have check : (Init.separated.footprint replay).all (clears circulating.slot) = true := by native_decide
  intro edit prior member
  have item := List.all_eq_true.mp check _ member
  cases edit with
  | scalar slot allowed value =>
    change Shared.norm slot ≠ Shared.norm circulating.slot
    exact of_decide_eq_true item
  | metadata slot allowed bytes =>
    simp only [clears, Bool.and_eq_true] at item
    exact ⟨of_decide_eq_true item.1,
      fun i hi => of_decide_eq_true (List.all_eq_true.mp item.2 i (List.mem_range.mpr hi))⟩

private theorem clearSide : RegistryFrame tracked (sideWrites initial.factory owner parent outcome) := by
  have check : (sideWrites initial.factory owner parent outcome).all
      (fun e => decide (Shared.norm e.1 ≠ Shared.norm (registrySlot child))) = true := by native_decide
  intro k equal edit mem
  change k = child at equal
  subst k
  exact of_decide_eq_true (List.all_eq_true.mp check _ mem)

private theorem successfulInstall (site : Inv39.FactoryHistory.DeploySite) :
    WordStep tracked (fun _ => False) owner (target owner) initial
      (.created child receiver site 23) installed ∧
    registered installed.factory child = receiver ∧
    (installed.accounts receiver).loadSlot theoretical.slot = 23 := by
  have occupied : ∀ k, tracked k → registered initial.factory k ≠ 0 →
      registered initial.factory k = owner := by
    intro k hk present
    change k = child at hk
    subst k
    exact False.elim (present (by native_decide))
  have frame : TokenFrame (fun _ => False) constructorWrites := by
    refine ⟨?_, ?_, fun _ impossible => False.elim impossible⟩ <;>
      intro e mem <;>
      simp only [constructorWrites, List.mem_cons, List.not_mem_nil, or_false] at mem <;>
      rcases mem with rfl | rfl <;> native_decide
  have edge := freshInstall (keys := tracked) site returnedInstall
    (by decide : 0 < owner ∧ owner < 2^160) (by native_decide) (by native_decide) rfl
    (· = owner) rfl (by native_decide) occupied rfl frame clearMetadata clearSide (by native_decide) (by native_decide)
  have cap : snapshot initial.factory parent = 23 := by native_decide
  rw [cap] at edge
  exact ⟨edge.1, edge.2.1, edge.2.2.1⟩

theorem standaloneInstall :
    WordStep tracked (fun _ => False) owner (target owner) initial
      (.created child receiver .standalone 23) installed ∧
    registered installed.factory child = receiver ∧
    (installed.accounts receiver).loadSlot theoretical.slot = 23 :=
  successfulInstall .standalone

theorem splitInstallsThenReuses :
    splitRun initial owner parent outcome false = some (.fresh installed receiver) ∧
    splitRun installed owner parent outcome false = some (.reuse receiver) ∧
    WordStep tracked (fun _ => False) owner (target owner) initial
      (.created child receiver .splitIteration 23) installed := by
  have selectedReceiver := standaloneInstall.2.1
  have present : registered installed.factory child ≠ 0 := by
    rw [selectedReceiver]
    native_decide
  refine ⟨?_, ?_, (successfulInstall .splitIteration).1⟩
  · rw [← selectedReceiver]
    exact splitFresh returnedInstall
  · rw [← selectedReceiver]
    exact splitReuse (w := installed) (owner := owner) (malformed := false)
      (parent := parent) (outcome := outcome) present

private def installedWords : Bool :=
  let s := installed.factory
  let row := rowBase child
  let slot := outcomeLengthSlot parent
  child == 0x00fe757ecd65cbd7922a9c0161e935dd7fdbcc0e999689c7d31633896b1fc60b &&
    receiver == 0x8ad26259ed3bdef5ce1973ff075a9b92dfe42086 &&
    (installed.accounts receiver).loadSlot 7 == 5 &&
    s.loadSlot row == 0 && s.loadSlot (row + 1) == 567 && s.loadSlot (row + 2) == outcome &&
    s.loadSlot (row + 4) == parent && s.loadSlot countSlot == 5 &&
    s.loadSlot slot == 2 && s.loadSlot (keccakWord (storageWordBytes slot)) == 8 &&
    s.loadSlot (keccakWord (storageWordBytes slot) + 1) == outcome &&
    snapshot s child == 99

theorem storedRowAndIndex : installedWords = true := by native_decide

end Inv39.FactoryExecution
