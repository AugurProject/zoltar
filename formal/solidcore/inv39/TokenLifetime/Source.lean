import Execution
import Lifetime
import LifetimeABI
import PublicEntry
import Inv39Getters
import InitializerAuthority

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
open Inv39.Current Inv39.CommittedWrites Inv39.FactoryExecution
namespace Inv39.TokenLifetime

set_option maxHeartbeats 2000000

structure Invocation where
  receiver : Nat
  selector : Nat
  words : List Nat
  blockEnv : Shared.Block.BlockEnv := .empty
  value : Nat := 0

def Invocation.decodes (call : Invocation) (sel : Selector) : Prop :=
  call.selector = (signature sel).1 ∧
  call.words.length = (signature sel).2.length ∧
  (call.words.zip (signature sel).2).all (fun (word, width) => decide (word < 2 ^ width)) = true

def encoded (receiver : Nat) (sel : Selector) (words : List Nat) : Invocation :=
  { receiver := receiver, selector := (signature sel).1, words := words }

/-- The factory's resolved initializer site consumes the result of its CREATE2.
Vacancy is tested on the allocator's current occupancy map. -/
def createAndDispatch (occupied : Nat → Bool) (w : World) (owner parent outcome : Nat) :
    Option Invocation :=
  let key := FactoryExecution.key parent outcome
  let receiver := FactoryExecution.target owner key
  if occupied receiver then none
  else some (encoded receiver .initialize [key, FactoryExecution.snapshot w.factory parent, repNumber w.factory])

/-- The selected factory branch resolves either the CREATE2 initializer
operands or the typed REP and fixed IERC20 forwarding payloads. -/
def factoryDispatch (occupied : Nat → Bool) (w : World) (owner : Nat) :
    Sum (Nat × Nat) (Nat × (Selector × List Nat)) → Option Invocation
  | .inl (parent, outcome) => createAndDispatch occupied w owner parent outcome
  | .inr (receiver, sel, words) =>
    if sel ∈ [.mint, .burn, .getTotalTheoreticalSupply, .approve, .transfer, .transferFrom]
    then some (encoded receiver sel words) else none

theorem initializerUsesFreshCreate2 {occupied w owner site call}
    (dispatch : factoryDispatch occupied w owner site = some call)
    (decoded : call.decodes .initialize) :
    ∃ parent outcome, site = .inl (parent, outcome) ∧
      call.receiver = target owner (key parent outcome) ∧
      occupied call.receiver = false ∧
      call.words = [key parent outcome, snapshot w.factory parent, repNumber w.factory] := by
  cases site with
  | inl pair =>
    obtain ⟨parent, outcome⟩ := pair
    simp only [factoryDispatch, createAndDispatch] at dispatch
    split at dispatch
    · contradiction
    · rename_i vacant
      cases dispatch
      exact ⟨parent, outcome, rfl, rfl, Bool.eq_false_iff.mpr vacant, rfl⟩
  | inr pair =>
    obtain ⟨receiver, sel, args⟩ := pair
    simp only [factoryDispatch] at dispatch
    split at dispatch
    · rename_i allowed
      cases dispatch
      cases sel <;> simp_all [Invocation.decodes, encoded, signature]
    · contradiction

theorem initializerCannotReset {occupied w owner site live call}
    (existing : occupied live = true)
    (dispatch : factoryDispatch occupied w owner site = some call)
    (receiver : call.receiver = live) (decoded : call.decodes .initialize) : False := by
  obtain ⟨_, _, _, _, vacant, _⟩ := initializerUsesFreshCreate2 dispatch decoded
  rw [receiver, existing] at vacant
  contradiction

theorem installedBooks {keys A owner creation w child live site cap installed}
    (step : WordStep keys A owner creation w (.created child live site cap) installed)
    (sep : SlotSeparation A) :
    Books A (installed.accounts live) [] ∧ token (installed.accounts live) [] = initialized cap := by
  cases step with
  | install f site parent ownerId created keyIn vacant journal agrees occupied factoryOccupied
      available liveCode exit post constructor side clear fit init =>
    have books := init.books constructor.books sep fit
    simpa [World.install, World.writeAccount] using books

/-- The legacy checked word entries use the core sender/receiver context.
The context-sensitive entries retain the observed environment and calldata. -/
def publicContext (caller : Nat) (call : Invocation) (sel : Selector) : Context :=
  match sel with
  | .initialize | .mint | .burn | .transfer | .transferFrom | .approve =>
    Child.callContext caller call.receiver
  | _ => { initContext caller call.receiver with
    blockEnv := call.blockEnv
    value := call.value
    calldata := wordToBytesBE 4 call.selector ++ call.words.flatMap storageWordBytes }

def publicResult (caller : Nat) (call : Invocation) (sel : Selector) (s : State) :
    Option CallResult :=
  TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name (selectorName sel))
    (publicContext caller call sel) s (call.words.map Source.Value.word)

/-- The selected token remains occupied across observed factory calls. -/
def occupy (occupied : Nat → Bool) (receiver address : Nat) : Bool :=
  if address = receiver then true else occupied address

abbrev DispatchSite := Sum (Nat × Nat) (Nat × (Selector × List Nat))

/-- Every immediate factory-origin leaf, even inside a reverting wrapper, must
match a dispatch observation. Initializer operands are derived from creation.
The other branch checks the selector and encodes the supplied receiver and
words. Reaching that call with those operands is a source-trace premise. The block environment is
inherited from the surrounding execution. -/
def FactoryOrigin (owner live caller : Nat) (s : State) (call : Invocation) : Prop :=
  caller = owner →
    ∃ (world : World) (occupied : Nat → Bool) (site : DispatchSite),
      world.accounts live = s ∧
        factoryDispatch (occupy occupied live) world owner site =
          some {call with blockEnv := .empty}

inductive Trace where
  | invoke (call : Invocation) (returned : Bool)
  | idle
  | sequence (first second : Trace)
  | external (receiver : Nat) (body : Trace) (returned : Bool)

def movementAmount (sel : Selector) (args : List Nat) : Nat :=
  match sel with
  | .mint | .burn | .transfer => args[1]?.getD 0
  | .transferFrom | .transferWithAuthorization | .receiveWithAuthorization => args[2]?.getD 0
  | _ => 0

inductive SourceFrame (A : Nat → Prop) (owner live : Nat) :
    Nat → State → Trace → State → Prop where
  | returnedCall {caller s post call sel out}
      (receiver : call.receiver = live) (decoded : call.decodes sel)
      (origin : FactoryOrigin owner live caller s call)
      (zeroValue : call.value = 0)
      (callerFit : caller < R)
      (immutableOwner : s.immutable? "zoltar" = some (.word owner))
      (run : publicResult caller call sel s = some (.returned post out))
      (entry : PublicEntry.Entry s (selectorName sel) (publicContext caller call sel)
        (call.words.map Source.Value.word))
      (seen : ∀ a ∈ PublicEntry.endpoints entry, A a)
      (apart : PublicEntry.Separate A entry) :
      SourceFrame A owner live caller s (.invoke call true) post
  | revertedCall {caller s call sel result}
      (receiver : call.receiver = live) (decoded : call.decodes sel)
      (origin : FactoryOrigin owner live caller s call)
      (zeroValue : call.value = 0)
      (run : publicResult caller call sel s = some (.reverted s result)) :
      SourceFrame A owner live caller s (.invoke call false) s
  | idle (caller : Nat) (s : State) : SourceFrame A owner live caller s .idle s
  | sequence {caller s middle t first second}
      (left : SourceFrame A owner live caller s first middle)
      (right : SourceFrame A owner live caller middle second t) :
      SourceFrame A owner live caller s (.sequence first second) t
  | returns {caller wrapper s t body}
      (external : wrapper ≠ live)
      (children : SourceFrame A owner live wrapper s body t) :
      SourceFrame A owner live caller s (.external wrapper body true) t
  | reverts {caller wrapper s tentative body}
      (external : wrapper ≠ live)
      (children : SourceFrame A owner live wrapper s body tentative) :
      SourceFrame A owner live caller s (.external wrapper body false) s

-- The `| _ =>` arm is shared by several entry kinds; its `all_goals` block is needed only on
-- some of them, which the unused-tactic linter reports.
set_option linter.unusedTactic false in
private theorem entryChangeMatches {s name c args} (entry : PublicEntry.Entry s name c args)
    {sel words} (named : selectorName sel = name) (arguments : words.map Source.Value.word = args) :
    PublicEntry.change entry = change (some sel) (movementAmount sel words) := by
  cases entry with
  | payment receive_ =>
    cases receive_ <;> cases sel <;> simp_all [selectorName, Auth.publicName, PublicEntry.change, change, motion]
  | view view =>
    cases sel <;> simp_all [selectorName, PublicEntry.change, change, motion]
    all_goals
      subst name
      exact (by decide : ¬ _) view
  | _ =>
    cases sel <;> simp_all [selectorName, PublicEntry.change, change, motion]
    all_goals
      cases words with
      | nil => simp at arguments
      | cons word rest =>
        cases rest with
        | nil => simp at arguments
        | cons value tail => simp_all [movementAmount]

theorem ownerInitializerExcluded {owner live caller s call}
    (origin : FactoryOrigin owner live caller s call)
    (stored : s.immutable? "zoltar" = some (.word owner))
    (authorized : s.immutable? "zoltar" = some (.word caller))
    (receiver : call.receiver = live) : ¬call.decodes .initialize := by
  have same := Source.Value.word.inj (Option.some.inj (authorized.symm.trans stored))
  obtain ⟨_, occupied, _, _, dispatch⟩ := origin same
  exact initializerCannotReset (call := {call with blockEnv := .empty})
    (by simp [occupy] : occupy occupied live live = true) dispatch receiver

/-- Erase account and argument data only after resolving the compiler selector. -/
def resolve (call : Invocation) : Option Selector :=
  selectors.find? (fun sel => (signature sel).1 == call.selector)

theorem framingSelectorNames (sel : Selector) :
    sel ∈ framingSelectors ↔
      selectorName sel ∈ Coverage.views ∨ sel = .approve ∨ sel = .permit ∨ sel = .cancelAuthorization := by
  cases sel <;> decide

theorem Invocation.resolved {call : Invocation} {sel : Selector} (decoded : call.decodes sel) :
    resolve call = some sel := by
  unfold resolve
  rw [decoded.1]
  cases sel <;> decide

def Trace.project : Trace → FrameTree
  | .invoke call returned =>
    match resolve call with
    | some sel => .token sel (movementAmount sel call.words) returned
    | none => .idle
  | .idle => .idle
  | .sequence first second => .sequence first.project second.project
  | .external _ body returned => .external body.project returned

theorem successfulInitializerExcluded {owner live caller s post call out}
    (origin : FactoryOrigin owner live caller s call)
    (stored : s.immutable? "zoltar" = some (.word owner))
    (receiver : call.receiver = live) (decoded : call.decodes .initialize)
    (callerFit : caller < R) (ownerFit : owner < R) :
    publicResult caller call .initialize s ≠ some (.returned post out) := by
  intro actual
  have arity : call.words.length = 3 := decoded.2.1
  obtain ⟨key, cap, number, words⟩ : ∃ key cap number, call.words = [key, cap, number] := by
    cases h : call.words with
    | nil => simp [h] at arity
    | cons key rest =>
      cases rest with
      | nil => simp [h] at arity
      | cons cap tail =>
        cases tail with
        | nil => simp [h] at arity
        | cons number extra =>
          have empty : extra = [] := by simpa [h] using arity
          simp [empty]
  have keyFit : key < 2 ^ 248 := by
    have bounds := decoded.2.2
    rw [words] at bounds
    change (decide (key < 2 ^ 248) && _) = true at bounds
    simp only [Bool.and_eq_true] at bounds
    exact of_decide_eq_true bounds.1
  have checked := actual
  unfold publicResult at checked
  rw [words] at checked
  have same := successfulInitializerCaller s post caller call.receiver key cap number owner
    out keyFit callerFit ownerFit stored checked
  exact ownerInitializerExcluded origin stored (same.symm ▸ stored) receiver decoded

theorem SourceFrame.refines {A owner live caller s trace post}
    (run : SourceFrame A owner live caller s trace post) (sep : SlotSeparation A)
    (ownerFit : owner < R)
    {b} (books : Books A s b) (valid : (token s b).valid) :
    ∃ b', Books A post b' ∧ Execution (token s b) trace.project (token post b') ∧
      (token post b').valid := by
  induction run generalizing b with
  | @returnedCall caller before after invocation sel out receiver decoded origin zeroValue callerFit stored actual entry seen apart =>
    have nonInit : sel ≠ .initialize := by
      intro init
      subst sel
      exact successfulInitializerExcluded origin stored receiver decoded callerFit ownerFit actual
    have nameNotInit : selectorName sel ≠ "initialize" := by
      cases sel <;> simp_all [selectorName]
    have fee : (publicContext caller invocation sel).value = 0 := by
      cases sel <;> first | exact zeroValue | rfl
    have fields : (publicContext caller invocation sel).storageFields = model.core.context.storageFields := by
      cases sel <;> rfl
    have events : (publicContext caller invocation sel).eventDecls = model.core.context.eventDecls := by
      cases sel <;> rfl
    obtain ⟨books', effect, fit⟩ := PublicEntry.successful entry seen apart actual nameNotInit fee fields events sep books
      (books.issued ▸ valid.2.1) valid.2.2
    rw [entryChangeMatches entry rfl rfl] at effect
    change (change _ _).apply (token before b).supply = some (token after (PublicEntry.ledger b entry)).supply at effect
    have solvent := (accountingStep (token before b).theoretical (token before b).circulating
      _ _ _ rfl valid.2.1 effect).2
    have finalValid : (token after (PublicEntry.ledger b entry)).valid :=
      ⟨books'.issued, solvent, fit⟩
    refine ⟨_, books', ?_, finalValid⟩
    simpa only [Trace.project, Invocation.resolved decoded] using
      Execution.localCall nonInit effect finalValid
  | revertedCall _ decoded _ _ _ =>
    refine ⟨b, books, ?_, valid⟩
    simp only [Trace.project, Invocation.resolved decoded]
    exact .failed _ _ _
  | idle => exact ⟨b, books, .idle _, valid⟩
  | sequence _ _ left right =>
    obtain ⟨_, midBooks, first, midValid⟩ := left books valid
    obtain ⟨_, finalBooks, second, finalValid⟩ := right midBooks midValid
    exact ⟨_, finalBooks, .sequence first second, finalValid⟩
  | returns _ _ ih =>
    obtain ⟨_, finalBooks, body, finalValid⟩ := ih books valid
    exact ⟨_, finalBooks, .returned body, finalValid⟩
  | reverts _ _ ih =>
    obtain ⟨_, _, body, _⟩ := ih books valid
    exact ⟨b, books, .rolledBack body, valid⟩

theorem sourceLifetime {keys A w owner parent outcome malformed installed caller trace post}
    (site : FactoryHistory.DeploySite)
    (install : FactoryExecution.freshRun w owner parent outcome malformed = some installed)
    (ownerFit : 0 < owner ∧ owner < 2^160)
    (childNonzero : 0 < FactoryExecution.key parent outcome)
    (targetNonzero : 0 < FactoryExecution.target owner (FactoryExecution.key parent outcome))
    (keyIn : keys (FactoryExecution.key parent outcome))
    (occupied : Nat → Bool) (factoryOccupied : occupied owner = true)
    (available : occupied (FactoryExecution.target owner (FactoryExecution.key parent outcome)) = false)
    (liveCode : ∀ k, keys k → registered w.factory k ≠ 0 → occupied (registered w.factory k) = true)
    (empty : w.accounts (FactoryExecution.target owner (FactoryExecution.key parent outcome)) = State.empty)
    (ctor : TokenFrame A constructorWrites)
    (metadata : InitializerCap.MetadataSeparated A
      (FactoryExecution.constructedState owner (FactoryExecution.key parent outcome))
      (FactoryExecution.key parent outcome) (repNumber w.factory))
    (clear : RegistryFrame keys (FactoryExecution.sideWrites w.factory owner parent outcome))
    (fit : FactoryExecution.snapshot w.factory parent < wordLimit)
    (padding : w.factory.loadSlot (registrySlot (FactoryExecution.key parent outcome)) < 2^160)
    (sep : SlotSeparation A)
    (run : let live := FactoryExecution.target owner (FactoryExecution.key parent outcome)
      SourceFrame A owner live caller (installed.accounts live) trace post) :
    let live := FactoryExecution.target owner (FactoryExecution.key parent outcome)
    let cap := FactoryExecution.snapshot w.factory parent
    registered installed.factory (FactoryExecution.key parent outcome) = live ∧
    occupy occupied live live = true ∧
    (installed.accounts live).loadSlot circulating.slot = 0 ∧
    (installed.accounts live).loadSlot theoretical.slot = cap ∧
    Books A (installed.accounts live) [] ∧
    (∀ entry ∈ trace.project.committedCalls, entry.1 ≠ some .initialize) ∧
    ∃ b, Books A post b ∧
      Execution (initialized cap) trace.project (token post b) ∧
      post.loadSlot circulating.slot ≤ post.loadSlot theoretical.slot ∧
      post.loadSlot theoretical.slot - post.loadSlot circulating.slot =
        cap - committedMintAmount trace.project.committedCalls ∧
      committedMintAmount trace.project.committedCalls ≤ cap ∧
      CheckedWordCall.read model post "totalSupply" [] = some (post.loadSlot circulating.slot) ∧
      CheckedWordCall.read model post "getTotalTheoreticalSupply" [] = some (post.loadSlot theoretical.slot) := by
  dsimp only at run ⊢
  have installedSource := FactoryExecution.freshInstall site install ownerFit childNonzero
    targetNonzero keyIn (fun addr => occupied addr = true) factoryOccupied (by simp [available])
    liveCode empty ctor metadata clear fit padding
  obtain ⟨start, read⟩ := installedBooks installedSource.1 sep
  have valid : (token (installed.accounts (target owner (key parent outcome))) []).valid := by rw [read]; exact ⟨rfl, Nat.zero_le _, fit⟩
  obtain ⟨b, books, execution, finalValid⟩ := run.refines sep (lt_trans ownerFit.2 (by decide)) start valid
  rw [read] at execution
  obtain ⟨solvent, headroom, bounded⟩ := lifetime fit execution
  exact ⟨installedSource.2.1, by simp [occupy], start.issued, installedSource.2.2.1, start,
    noCommittedInitializer execution, b, books, execution, solvent, headroom, bounded,
    Getter.publicRead .actual post (lt_of_le_of_lt finalValid.2.1 finalValid.2.2),
    Getter.publicRead .ceiling post finalValid.2.2⟩

end Inv39.TokenLifetime
