import Refinement

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv39.CommittedWrites
open Current FactoryHistory

private def keys (key : Nat) := key = 1 ∨ key = 2
private def accounts (address : Nat) := address = 7 ∨ address = 9

private theorem layout : Layout keys := by
  refine ⟨?_, ?_⟩
  · intro key member
    rcases member with rfl | rfl <;> unfold childKey <;> decide
  · intro key other member foreign different
    rcases member with rfl | rfl <;> rcases foreign with rfl | rfl <;>
      first | contradiction | native_decide

private theorem separation : SlotSeparation accounts where
  accounts x y hx hy different := by
    rcases hx with rfl | rfl <;> rcases hy with rfl | rfl <;>
      first | contradiction | native_decide
  circulating x hx := by rcases hx with rfl | rfl <;> native_decide
  theoretical x hx := by rcases hx with rfl | rfl <;> native_decide

private theorem twoSlotsFrame (edits : List Edit)
    (cap : Avoids edits theoretical.slot) (supply : Avoids edits circulating.slot)
    (left : Avoids edits (balanceSlot 7)) (right : Avoids edits (balanceSlot 9)) :
    TokenFrame accounts edits :=
  ⟨cap, supply, fun _ h => h.elim (fun eq => eq ▸ left) (fun eq => eq ▸ right)⟩

private theorem singletonAvoids {slot value query : Nat}
    (distinct : Shared.norm slot ≠ Shared.norm query) : Avoids [(slot, value)] query := by
  intro edit member
  rw [List.mem_singleton] at member
  simpa only [member] using distinct

private def initialWorld : World :=
  ⟨State.empty.storeSlot (snapshotSlot 0) 10, fun _ => State.empty⟩

private def childOne : Factory := ⟨8, 1, 21, by decide, by decide, by decide⟩
private def childTwo : Factory := ⟨8, 2, 22, by decide, by decide, by decide⟩
private def creation (key : Nat) : Nat := 20 + key

private def bytes (value : String) : List Source.Byte :=
  value.toUTF8.data.toList.map UInt8.toNat

private def returnedState : Option CallResult → State
  | some (.returned post _) => post
  | _ => State.empty

private def didReturn : Option CallResult → Bool
  | some (.returned _ _) => true
  | _ => false

private theorem capturedReturn (run : Option CallResult) (ok : didReturn run = true) :
    ∃ out, run = some (.returned (returnedState run) out) := by
  cases run with
  | none => contradiction
  | some result =>
    cases result with
    | reverted => contradiction
    | returned post out => exact ⟨out, rfl⟩

private def construct (key : Nat) :=
  TypeCheck.CheckedContract.constructWithContext? 50000 model
    (initContext 8 (creation key)) State.empty 8 0 [.word 8]

-- Unfold the executable runs when capturing their returns. Keep their states
-- folded during later proof elaboration so it works with the observed results.
@[irreducible] private def constructorExit (key : Nat) : State := returnedState (construct key)

private def initializeCall (key : Nat) :=
  TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "initialize")
    (initContext 8 (creation key)) (constructorExit key) [.word key, .word 10, .word key]

@[irreducible] private def init (key : Nat) : State := returnedState (initializeCall key)

private def immutableWord : Option Source.Value → Option Nat
  | some (.word value) => some value
  | _ => none

private theorem capturedWord {value : Option Source.Value} {owner : Nat}
    (read : immutableWord value = some owner) : value = some (.word owner) := by
  cases value with
  | none => contradiction
  | some value =>
    cases value <;> first | contradiction | simpa [immutableWord] using read

private def storageMatches (actual expected : State) : Bool :=
  actual.storage == expected.storage

private theorem matchingStorage (actual expected : State) (same : storageMatches actual expected = true) :
    actual.storage.Equiv expected.storage :=
  Std.HashMap.equiv_of_beq same

private def constructorChecks (key : Nat) : Bool :=
  didReturn (construct key) &&
    (storageMatches (constructorExit key) (applyWrites State.empty constructorWrites) &&
      (immutableWord ((constructorExit key).immutable? "zoltar") == some 8))

private theorem checkedConstructor {key : Nat} (which : keys key) :
    constructorChecks key = true := by
  rcases which with rfl | rfl <;> native_decide

private theorem constructorFrame : TokenFrame accounts constructorWrites := by
  apply twoSlotsFrame <;> intro edit mem <;>
    simp only [constructorWrites, List.mem_cons, List.not_mem_nil, or_false] at mem <;>
    rcases mem with rfl | rfl <;> native_decide

private theorem constructed {key : Nat} (which : keys key) :
    ConstructorExit accounts State.empty (constructorExit key) 8 (creation key) := by
  have check := checkedConstructor which
  simp only [constructorChecks, Bool.and_eq_true, beq_iff_eq] at check
  have actual : ∃ out, construct key = some (.returned (constructorExit key) out) := by
    unfold constructorExit
    exact capturedReturn (construct key) check.1
  exact ⟨actual, rfl,
    matchingStorage (constructorExit key) (applyWrites State.empty constructorWrites) check.2.1,
    constructorFrame, capturedWord check.2.2⟩

private def initializerName (key : Nat) := bytes ("Augur Reputation " ++ toString key)
private def initializerSymbol (key : Nat) := bytes ("REP" ++ toString key)

private def avoidsEdit (query : Nat) (entry : Init.Edit × State) : Bool :=
  match entry with
  | (.scalar slot _ _, _) => decide (Shared.norm slot ≠ Shared.norm query)
  | (.metadata slot _ bytes, prior) =>
    decide (Shared.norm slot ≠ Shared.norm query) &&
      (List.range (max (bytes.length + 1) (oldChunks prior slot))).all
        (fun i => decide (Shared.norm (storageBytesLongDataSlot slot i) ≠ Shared.norm query))

private theorem avoidsEditSound (query : Nat) (edit : Init.Edit) (prior : State)
    (test : avoidsEdit query (edit, prior) = true) : Init.avoids prior query edit := by
  cases edit with
  | scalar slot allowed value =>
    change Shared.norm slot ≠ Shared.norm query
    exact of_decide_eq_true test
  | metadata slot allowed bytes =>
    change Shared.norm slot ≠ Shared.norm query ∧
      ∀ i, i < max (bytes.length + 1) (oldChunks prior slot) →
        Shared.norm (storageBytesLongDataSlot slot i) ≠ Shared.norm query
    simp only [avoidsEdit, Bool.and_eq_true] at test
    refine ⟨of_decide_eq_true test.1, ?_⟩
    intro i hi
    exact of_decide_eq_true (List.all_eq_true.mp test.2 i (List.mem_range.mpr hi))

private theorem separatedEdits {before after : State} {edits : List Init.Edit} (query : Nat)
    (replay : Init.Writes before edits after)
    (test : (Init.separated.footprint replay).all (avoidsEdit query) = true) :
    Init.separated query replay := by
  intro edit prior member
  exact avoidsEditSound query edit prior (List.all_eq_true.mp test _ member)

private def exampleMetadata (key : Nat) :=
  metadataReplay (constructorExit key) key key (initializerName key) (initializerSymbol key)

private def metadataChecks (key query : Nat) : Bool :=
  (Init.separated.footprint (exampleMetadata key)).all (avoidsEdit query)

private def trackedMetadataChecks (key : Nat) : Bool :=
  metadataChecks key circulating.slot &&
    (metadataChecks key (balanceSlot 7) && metadataChecks key (balanceSlot 9))

private theorem metadataChecksOne : trackedMetadataChecks 1 = true := by native_decide
private theorem metadataChecksTwo : trackedMetadataChecks 2 = true := by native_decide

private theorem checkedMetadataClear {key query : Nat} (which : keys key)
    (tracked : query = circulating.slot ∨ query = balanceSlot 7 ∨ query = balanceSlot 9) :
    metadataChecks key query = true := by
  have check : trackedMetadataChecks key = true :=
    which.elim
      (fun h => Eq.mpr (congrArg (fun k => trackedMetadataChecks k = true) h) metadataChecksOne)
      (fun h => Eq.mpr (congrArg (fun k => trackedMetadataChecks k = true) h) metadataChecksTwo)
  simp only [trackedMetadataChecks, Bool.and_eq_true] at check
  exact tracked.elim
    (fun h => Eq.mpr (congrArg (fun q => metadataChecks key q = true) h) check.1)
    (fun h => h.elim
      (fun same => Eq.mpr (congrArg (fun q => metadataChecks key q = true) same) check.2.1)
      (fun same => Eq.mpr (congrArg (fun q => metadataChecks key q = true) same) check.2.2))

private theorem metadataClear {key query : Nat} (which : keys key)
    (tracked : query = circulating.slot ∨ query = balanceSlot 7 ∨ query = balanceSlot 9) :
    Init.separated query (exampleMetadata key) := by
  have check := checkedMetadataClear which tracked
  unfold metadataChecks at check
  exact separatedEdits query (exampleMetadata key) check

private def initializerChecks (key : Nat) : Bool :=
  let mid := metadataExit (constructorExit key) key key (initializerName key) (initializerSymbol key)
  didReturn (initializeCall key) && storageMatches (init key) (mid.storeSlot theoretical.slot 10)

private theorem initializerChecksOne : initializerChecks 1 = true := by native_decide
private theorem initializerChecksTwo : initializerChecks 2 = true := by native_decide

private theorem checkedInitializer {key : Nat} (which : keys key) :
    initializerChecks key = true :=
  which.elim
    (fun h => Eq.mpr (congrArg (fun k => initializerChecks k = true) h) initializerChecksOne)
    (fun h => Eq.mpr (congrArg (fun k => initializerChecks k = true) h) initializerChecksTwo)

private theorem initialization {key : Nat} (which : keys key) :
    Initializer accounts (constructorExit key) (init key) 8 (creation key) key 10 := by
  have check := checkedInitializer which
  simp only [initializerChecks, Bool.and_eq_true] at check
  let mid := metadataExit (constructorExit key) key key (initializerName key) (initializerSymbol key)
  have actual : InitializedReturn (constructorExit key) (init key) 8 (creation key) key 10 key := by
    unfold init
    exact capturedReturn (initializeCall key) check.1
  refine .checked key (initializerName key) (initializerSymbol key)
    actual ⟨?_, ?_⟩
    (matchingStorage (init key) (mid.storeSlot theoretical.slot 10) check.2)
  · exact metadataClear which (Or.inl rfl)
  · intro a ha
    rcases ha with rfl | rfl
    · exact metadataClear which (Or.inr (Or.inl rfl))
    · exact metadataClear which (Or.inr (Or.inr rfl))

private structure ExampleInstall (key : Nat) where
  exit : State
  post : State
  constructorExit : ConstructorExit accounts State.empty exit 8 (creation key)
  initializer : Initializer accounts exit post 8 (creation key) key 10

-- Package the checked states and their certificates so later proofs reason
-- about the returned states without reducing the interpreter in the kernel.
private opaque checkedInstall (key : Nat) (which : keys key) : ExampleInstall key :=
  ⟨constructorExit key, init key, constructed which, initialization which⟩

private def installOne := checkedInstall 1 (Or.inl rfl)
private def installTwo := checkedInstall 2 (Or.inr rfl)

private def observedOne : InstallJournal := ⟨21, 21, (registrySlot 1, 21)⟩
private def observedTwo : InstallJournal := ⟨22, 22, (registrySlot 2, 22)⟩
private def one := initialWorld.install observedOne.result observedOne.registry installOne.post []
private def two := one.install observedTwo.result observedTwo.registry installTwo.post []

private theorem oneFactory : one.factory = initialWorld.factory.storeSlot (registrySlot 1) 21 := rfl

private theorem twoFactory : two.factory =
    (initialWorld.factory.storeSlot (registrySlot 1) 21).storeSlot (registrySlot 2) 22 := rfl

theorem rejectedInstalls :
    ¬ ({observedOne with registry := (registrySlot 1, 22)}).matches childOne ∧
    ¬ ({observedOne with receiver := 22}).matches childOne ∧
    ¬ ({observedOne with result := 22}).matches childOne ∧
    ∀ final, ¬ WordStep keys accounts 8 (fun _ => 8) initialWorld (.created 1 8 .standalone 10) final := by
  refine ⟨?_, ?_, ?_, ?_⟩
  · simp [InstallJournal.matches, observedOne, childOne]
  · simp [InstallJournal.matches, observedOne, childOne]
  · simp [InstallJournal.matches, observedOne, childOne]
  · intro final step
    exact step.creationNotFactory rfl

private theorem first : WordStep keys accounts 8 creation initialWorld
    (.created 1 21 .standalone (initialWorld.factory.loadSlot (snapshotSlot 0))) one := by
  change WordStep keys accounts 8 creation initialWorld
    (.created childOne.key observedOne.result .standalone (initialWorld.factory.loadSlot (snapshotSlot 0)))
    (initialWorld.install observedOne.result observedOne.registry installOne.post [])
  refine WordStep.install (keys := keys) (A := accounts) (owner := 8) (creation := creation) (w := initialWorld) childOne .standalone 0 rfl rfl (Or.inl rfl) (by native_decide)
    observedOne ⟨rfl, rfl, rfl⟩ (· = 8) rfl (by decide) ?_ installOne.exit installOne.post
    installOne.constructorExit [] (fun _ _ => by simp [Avoids]) (by native_decide) ?_
  · intro key keyIn
    rcases keyIn with rfl | rfl
    · exact fun h => False.elim (h (by native_decide))
    · exact fun h => False.elim (h (by native_decide))
  · have snapshot : initialWorld.factory.loadSlot (snapshotSlot 0) = 10 := by native_decide
    rw [snapshot]
    exact installOne.initializer

private theorem second : WordStep keys accounts 8 creation one
    (.created 2 22 .standalone (one.factory.loadSlot (snapshotSlot 0))) two := by
  have fresh : one.accounts observedTwo.result = State.empty := by
    change (if (22 : Nat) = 21 then installOne.post else State.empty) = State.empty
    rw [ite_eq_right (by decide)]
  have ctor : ConstructorExit accounts (one.accounts observedTwo.result) installTwo.exit 8
      observedTwo.result := by
    rw [fresh]
    exact installTwo.constructorExit
  change WordStep keys accounts 8 creation one
    (.created childTwo.key observedTwo.result .standalone (one.factory.loadSlot (snapshotSlot 0)))
    (one.install observedTwo.result observedTwo.registry installTwo.post [])
  refine WordStep.install (keys := keys) (A := accounts) (owner := 8) (creation := creation) (w := one) childTwo .standalone 0 rfl rfl (Or.inr rfl) (by rw [oneFactory]; native_decide)
    observedTwo ⟨rfl, rfl, rfl⟩ (fun addr => addr = 8 ∨ addr = 21) (Or.inl rfl)
    (by decide) ?_ installTwo.exit installTwo.post ctor [] (fun _ _ => by simp [Avoids])
    (by rw [oneFactory]; native_decide) ?_
  · intro key keyIn
    rcases keyIn with rfl | rfl
    · exact fun _ => Or.inr (by native_decide)
    · exact fun h => False.elim (h (by rw [oneFactory]; native_decide))
  · have snapshot : one.factory.loadSlot (snapshotSlot 0) = 10 := by rw [oneFactory]; native_decide
    rw [snapshot]
    exact installTwo.initializer

theorem rejectsWrongInvocationReceiver {final : World} :
    ¬ WordStep keys accounts 8 creation two (.returned 1 22 8 .mint 4) final := by
  intro step
  have observed : registered two.factory 1 = 21 := by rw [twoFactory]; native_decide
  exact (by decide : (22 : Nat) ≠ 21) (step.invocationReadsRegistry.trans observed)

private theorem updateExample {s src dst v} (srcFit : src < 2^160) (dstFit : dst < 2^160)
    (valueFit : v < R) (debit : ERC20.fromBounds s src v)
    (credit : ERC20.toBounds (ERC20.afterFrom s src v) dst v) :
    UpdateRun s src dst v (update s src dst v) := by
  obtain ⟨next, run, _, effect⟩ := ERC20.updateCall 49992 model.core.context
    (updateRuntime s src dst v) src dst v "src" "dst" "amount" rfl rfl rfl
    srcFit dstFit valueFit debit credit rfl rfl
  refine ⟨next, ?_, effect.symm⟩
  change Stmt.eval 50000 model.core.table model.core.context (updateRuntime s src dst v)
    updateStatement = _ at run
  rw [run]
  rfl

private def firstMint := update installOne.post 0 7 4
private def mintOne := two.writeAccount 21 firstMint
private def mintTwo := mintOne.writeAccount 22 (update installTwo.post 0 7 5)
private def speculative := mintTwo.writeAccount 21 (update firstMint 0 7 6)

private def reads (s : State) (cap issued held : Nat) : Bool :=
  (s.loadSlot theoretical.slot == cap) &&
    ((s.loadSlot circulating.slot == issued) && (s.loadSlot (balanceSlot 7) == held))

private theorem firstInstallReads : reads installOne.post 10 0 0 = true := by native_decide
private theorem secondInstallReads : reads installTwo.post 10 0 0 = true := by native_decide
private theorem afterFirstMint : reads firstMint 10 4 4 = true := by native_decide

private theorem minted {s : State} {issued held amount : Nat}
    (read : reads s 10 issued held = true)
    (guard : issued + amount ≤ 10) (credit : held + amount < R) :
    Returned accounts s 8 8 .mint amount (update s 0 7 amount) := by
  simp only [reads, Bool.and_eq_true, beq_iff_eq] at read
  obtain ⟨cap, supply, balance⟩ := read
  have fit : amount < R := lt_of_le_of_lt (by omega : amount ≤ 10) (by decide)
  have debit : ERC20.fromBounds s 0 amount := by
    simpa [ERC20.fromBounds, supply] using lt_of_le_of_lt guard (by decide : 10 < R)
  have creditBound : ERC20.toBounds (ERC20.afterFrom s 0 amount) 7 amount := by
    simp only [ERC20.toBounds, ERC20.afterFrom, ite_true, show (7 : Nat) ≠ 0 by decide, ite_false]
    rw [loadUnchanged _ _ _ _ (Ne.symm (separation.circulating 7 (Or.inl rfl))), balance]
    exact credit
  exact .mint 7 amount _ (by decide) (by decide) (Or.inl rfl)
    (by simpa only [supply, cap] using guard)
    (updateExample (s := s) (src := 0) (dst := 7) (v := amount) (by decide) (by decide) fit debit creditBound)

private theorem mintFirst : WordStep keys accounts 8 creation two (.returned 1 21 8 .mint 4) mintOne := by
  apply WordStep.invoke (w := two) childOne rfl (Or.inl rfl)
    (by rw [twoFactory]; native_decide) 21 (by rw [twoFactory]; native_decide) 8 .mint 4 firstMint
  change Returned accounts installOne.post 8 8 .mint 4 firstMint
  exact minted firstInstallReads (by decide) (by decide)

private theorem mintSecond : WordStep keys accounts 8 creation mintOne (.returned 2 22 8 .mint 5) mintTwo := by
  apply WordStep.invoke (w := mintOne) childTwo rfl (Or.inr rfl)
    (by change registered two.factory 2 ≠ 0; rw [twoFactory]; native_decide)
    22 (by change 22 = registered two.factory 2; rw [twoFactory]; native_decide) 8 .mint 5 (update installTwo.post 0 7 5)
  change Returned accounts installTwo.post 8 8 .mint 5 (update installTwo.post 0 7 5)
  exact minted secondInstallReads (by decide) (by decide)

private theorem speculativeMint : WordStep keys accounts 8 creation mintTwo (.returned 1 21 8 .mint 6) speculative := by
  apply WordStep.invoke (w := mintTwo) childOne rfl (Or.inl rfl)
    (by change registered two.factory 1 ≠ 0; rw [twoFactory]; native_decide)
    21 (by change 21 = registered two.factory 1; rw [twoFactory]; native_decide) 8 .mint 6 (update firstMint 0 7 6)
  change Returned accounts firstMint 8 8 .mint 6 (update firstMint 0 7 6)
  exact minted afterFirstMint (by decide) (by decide)

private theorem transferExample {s caller sel aux}
    (route : TransferRoute s caller sel 7 9 2 aux) (clear : TokenFrame accounts aux)
    (debit : ERC20.fromBounds (applyWrites s aux) 7 2)
    (credit : ERC20.toBounds (ERC20.afterFrom (applyWrites s aux) 7 2) 9 2) :
    Returned accounts s 8 caller sel 2 (update (applyWrites s aux) 7 9 2) :=
  .transfer caller sel 7 9 2 _ aux route clear
    (by decide) (by decide) (by decide) (by decide) (Or.inl rfl) (Or.inr rfl)
    (show 2 ≤ (applyWrites s aux).loadSlot (balanceSlot 7) ∧
      (applyWrites s aux).loadSlot (balanceSlot 7) < R from debit).1
    (updateExample (by decide) (by decide) (by decide) debit credit)

-- The decoded transfer routes only need a funded account and supply words.
private def transferStart :=
  ((State.empty.storeSlot theoretical.slot 10).storeSlot circulating.slot 4).storeSlot (balanceSlot 7) 4

private def allowed := transferStart.storeSlot (allowanceSlot 7 11) 3
private def spent : List Edit := [(allowanceSlot 7 11, 1)]
private def seededAuthorization (nonce : Nat) := transferStart.storeSlot (authorizationSlot 7 nonce) 0x100
private def consumed (nonce : Nat) : List Edit := [consumeAuthorization (seededAuthorization nonce) 7 nonce]

private theorem directEdge :
    Returned accounts transferStart 8 7 .transfer 2 (update transferStart 7 9 2) := by
  apply transferExample (.direct 7 9 2)
  · exact twoSlotsFrame [] (by simp [Avoids]) (by simp [Avoids]) (by simp [Avoids]) (by simp [Avoids])
  · unfold ERC20.fromBounds
    native_decide
  · unfold ERC20.toBounds
    native_decide

private theorem finiteEdge :
    Returned accounts allowed 8 11 .transferFrom 2 (update (applyWrites allowed spent) 7 9 2) := by
  have operands : spent = [(allowanceSlot 7 11, allowed.loadSlot (allowanceSlot 7 11) - 2)] := by native_decide
  apply transferExample (operands.symm ▸ TransferRoute.finite 11 7 9 2 (s := allowed) (by native_decide) (by native_decide))
  · apply twoSlotsFrame <;> apply singletonAvoids <;> native_decide
  · unfold ERC20.fromBounds
    native_decide
  · unfold ERC20.toBounds
    native_decide

private theorem authorizedEdge :
    Returned accounts (seededAuthorization 30) 8 11 .transferWithAuthorization 2
      (update (applyWrites (seededAuthorization 30) (consumed 30)) 7 9 2) := by
  apply transferExample (.authorized 11 7 9 2 30 ⟨10, 5, 15, 7, by decide, by decide, rfl, by native_decide⟩)
  · apply twoSlotsFrame <;> apply singletonAvoids <;> native_decide
  · unfold ERC20.fromBounds
    native_decide
  · unfold ERC20.toBounds
    native_decide

private theorem receivedEdge :
    Returned accounts (seededAuthorization 31) 8 9 .receiveWithAuthorization 2
      (update (applyWrites (seededAuthorization 31) (consumed 31)) 7 9 2) := by
  apply transferExample (.received 7 9 2 31 ⟨10, 5, 15, 7, by decide, by decide, rfl, by native_decide⟩)
  · apply twoSlotsFrame <;> apply singletonAvoids <;> native_decide
  · unfold ERC20.fromBounds
    native_decide
  · unfold ERC20.toBounds
    native_decide

private def authorized := update (applyWrites (seededAuthorization 30) (consumed 30)) 7 9 2
private def received := update (applyWrites (seededAuthorization 31) (consumed 31)) 7 9 2

theorem fourTransferEdges :
    let direct := update transferStart 7 9 2
    let delegated := update (applyWrites allowed spent) 7 9 2
    Returned accounts transferStart 8 7 .transfer 2 direct ∧
    Returned accounts allowed 8 11 .transferFrom 2 delegated ∧
    Returned accounts (seededAuthorization 30) 8 11 .transferWithAuthorization 2 authorized ∧
    Returned accounts (seededAuthorization 31) 8 9 .receiveWithAuthorization 2 received ∧
    delegated.loadSlot (allowanceSlot 7 11) = 1 ∧
    authorized.loadSlot (authorizationSlot 7 30) = 0x101 ∧
    received.loadSlot (authorizationSlot 7 31) = 0x101 ∧
    (∀ state ∈ [direct, delegated, authorized, received],
      state.loadSlot (balanceSlot 7) = 2 ∧ state.loadSlot (balanceSlot 9) = 2) := by
  refine ⟨directEdge, finiteEdge, authorizedEdge, receivedEdge, by native_decide,
    by native_decide, by native_decide, ?_⟩
  intro state member
  simp only [List.mem_cons, List.not_mem_nil, or_false] at member
  rcases member with rfl | rfl | rfl | rfl <;> native_decide

theorem rejectsConsumedAuthorization :
    ¬ Nonempty (Authorization authorized 7 30) ∧
    ¬ Nonempty (Authorization received 7 31) := by
  constructor
  · intro ⟨auth⟩
    exact (by native_decide : authorized.loadSlot (authorizationSlot 7 30) % 256 ≠ 0) auth.unused
  · intro ⟨auth⟩
    exact (by native_decide : received.loadSlot (authorizationSlot 7 31) % 256 ≠ 0) auth.unused

theorem rejectsOverlappingAuxiliary :
    ¬ TokenFrame accounts [(balanceSlot 9 + Shared.wordModulus, 1)] := by
  intro frame
  have apart := frame.balances 9 (Or.inr rfl) _ List.mem_cons_self
  exact apart (by simp [Shared.norm])

private def burnMid := update firstMint 7 0 1
private def burnEnd := burnMid.storeSlot theoretical.slot (burnMid.loadSlot theoretical.slot - 1)

private theorem burns {s : State} (read : reads s 10 4 4 = true) :
    Returned accounts s 8 8 .burn 1
      ((update s 7 0 1).storeSlot theoretical.slot ((update s 7 0 1).loadSlot theoretical.slot - 1)) := by
  simp only [reads, Bool.and_eq_true, beq_iff_eq] at read
  obtain ⟨cap, supply, balance⟩ := read
  have debit : ERC20.fromBounds s 7 1 := by
    simp only [ERC20.fromBounds, show (7 : Nat) ≠ 0 by decide, ite_false, balance]
    decide
  have creditBound : ERC20.toBounds (ERC20.afterFrom s 7 1) 0 1 := by
    simp only [ERC20.toBounds, ERC20.afterFrom, show (7 : Nat) ≠ 0 by decide, ite_false, ite_true]
    rw [loadUnchanged _ _ _ _ (separation.circulating 7 (Or.inl rfl)), supply]
    decide
  have midCap : (update s 7 0 1).loadSlot theoretical.slot = 10 := by
    simp only [update, ERC20.afterTo, ERC20.afterFrom, ite_true, show (7 : Nat) ≠ 0 by decide, ite_false]
    rw [loadUnchanged _ _ _ _ (by decide), loadUnchanged _ _ _ _ (separation.theoretical 7 (Or.inl rfl)), cap]
  exact .burn .burnRep 7 1 _ (by decide) (by decide) (Or.inl rfl)
    (by rw [balance]; decide) _ (updateExample (s := s) (src := 7) (dst := 0) (v := 1)
      (by decide) (by decide) (by decide) debit creditBound) (by rw [midCap]; decide) rfl

theorem burnExample : Returned accounts firstMint 8 8 .burn 1 burnEnd ∧
    burnEnd.loadSlot theoretical.slot = 9 ∧ burnEnd.loadSlot circulating.slot = 3 :=
  ⟨burns afterFirstMint, by native_decide⟩

private def publicWords (s : State) (sender : Nat) (entry : String) (args : List Value) :
    Option (Nat × Nat × Nat) :=
  let c := {model.core.context with sender, self := 21}
  match TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name entry) c s args with
  | some (.returned post _) => some (post.loadSlot theoretical.slot, post.loadSlot circulating.slot,
      post.loadSlot (balanceSlot 7))
  | _ => none

/-- The state installed by the first checked step supplies the cap and the
starting state for subsequent public calls. -/
theorem currentPublicExamples :
    (one.accounts 21).loadSlot theoretical.slot = 10 ∧
    (two.accounts 22).loadSlot theoretical.slot = 10 ∧
    publicWords (one.accounts 21) 8 "mint" [.word 7, .word 4] = some (10, 4, 4) ∧
    publicWords firstMint 7 "transfer" [.word 7, .word 2] = some (10, 4, 4) ∧
    publicWords firstMint 8 "burn" [.word 7, .word 1] = some (9, 3, 3) := by
  native_decide

private def committed : List Observation :=
  [.created 1 21 .standalone (initialWorld.factory.loadSlot (snapshotSlot 0)),
   .created 2 22 .standalone (one.factory.loadSlot (snapshotSlot 0)),
   .returned 1 21 8 .mint 4, .returned 2 22 8 .mint 5, .idle]

private theorem rollbackTrace : WordHistory keys accounts 8 creation initialWorld committed mintTwo := by
  unfold committed
  have discarded : WordStep keys accounts 8 creation mintTwo .idle mintTwo :=
    (WordHistory.cons speculativeMint .nil).discard
  exact .cons first (.cons second (.cons mintFirst (.cons mintSecond (.cons discarded .nil))))

private theorem initiallyVacant : ∀ key, keys key → registered initialWorld.factory key = 0 := by
  intro key member
  rcases member with rfl | rfl <;> native_decide

private theorem finalRegistry :
    registered mintTwo.factory 1 = 21 ∧ registered mintTwo.factory 2 = 22 := by
  change registered two.factory 1 = 21 ∧ registered two.factory 2 = 22
  rw [twoFactory]
  native_decide

private def finalHeadroom (final : World) : Prop :=
  let left := final.accounts 21
  let right := final.accounts 22
  left.loadSlot theoretical.slot - left.loadSlot circulating.slot = 6 ∧
  right.loadSlot theoretical.slot - right.loadSlot circulating.slot = 5

private theorem rollbackHeadroom : finalHeadroom mintTwo := by
  unfold finalHeadroom
  native_decide

/-- The same committed prefix contains two installed accounts and separate
headroom identities, even when a speculative reuse is discarded. -/
theorem twoChildrenRollback :
    ∃ (final : World),
      WordHistory keys accounts 8 creation initialWorld committed final ∧
      (∀ key, keys key → registered initialWorld.factory key = 0) ∧
      registered final.factory 1 = 21 ∧ registered final.factory 2 = 22 ∧
      finalHeadroom final :=
  ⟨mintTwo, rollbackTrace, initiallyVacant, finalRegistry.1, finalRegistry.2, rollbackHeadroom⟩

/-- The physical trace above really produces an abstract registry history. -/
theorem twoChildrenRefine :
    ∃ (final : World) (after : Registry),
      WordHistory keys accounts 8 creation initialWorld committed final ∧
      RegistryHistory 8 creation emptyRegistry (committed.map (Observation.project 8)) after ∧ RepresentsWorld keys accounts final after := by
  obtain ⟨final, trace, empty, _⟩ := twoChildrenRollback
  obtain ⟨after, history, physical⟩ := fromEmpty trace layout separation empty
  exact ⟨final, after, trace, history, physical⟩

theorem separateMintTallies :
    RegistryEntry.mints 1 (committed.map (Observation.project 8)) = [4] ∧
    RegistryEntry.mints 2 (committed.map (Observation.project 8)) = [5] := by
  decide

end Inv39.CommittedWrites
