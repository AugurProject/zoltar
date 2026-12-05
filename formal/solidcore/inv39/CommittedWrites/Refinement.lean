import WordJournal

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv39.CommittedWrites
open Current FactoryHistory
set_option maxHeartbeats 4000000

/-- Only keys selected in this slice need distinct registry addresses. -/
structure Layout (keys : Nat → Prop) : Prop where
  bounded : ∀ key, keys key → childKey key
  registryApart : ∀ key other, keys key → keys other → key ≠ other →
    Shared.norm (registrySlot key) ≠ Shared.norm (registrySlot other)

def emptyRegistry : Registry := ⟨fun _ => none, fun _ => initialized 0⟩

/-- Only installed accounts need token books. Unregistered accounts can
contain arbitrary physical storage. -/
structure RepresentsWorld (keys A : Nat → Prop) (w : World) (r : Registry) : Prop where
  words : ∀ key, keys key →
    registered w.factory key = ((r.receipts key).map Installation.target).getD 0
  scope : ∀ key receipt, r.receipts key = some receipt → keys key
  live : ∀ key receipt, r.receipts key = some receipt → receipt.target ≠ 0
  distinct : ∀ key receipt, r.receipts key = some receipt → r.separate key receipt.target
  token : ∀ key receipt, r.receipts key = some receipt →
    let t := r.tokens receipt.target
    Books A (w.accounts receipt.target) t.balances ∧
    token (w.accounts receipt.target) t.balances = t ∧ t.valid

theorem emptyWorld {keys A w} (empty : ∀ key, keys key → registered w.factory key = 0) :
    RepresentsWorld keys A w emptyRegistry := by
  refine ⟨empty, ?_, ?_, ?_, ?_⟩ <;> intros <;> contradiction

/-- Observations carry the physical key and address, and the decoded call
amount. Only the creation observation carries an initializer snapshot. -/
inductive Observation where
  | created (key target : Nat) (site : DeploySite) (snapshot : Nat)
  | returned (key target caller : Nat) (sel : Selector) (amount : Nat)
  | idle

def Observation.project (owner : Nat) : Observation → RegistryEntry
  | .created key target site snapshot => .child key (.install site ⟨target, owner, owner, key, snapshot⟩)
  | .returned key target caller sel amount => .child key (.invoke target caller sel amount)
  | .idle => .idle

/-- Independent decoded observations of the successful CREATE2 result,
the initializer receiver, and the registry address write. -/
structure InstallJournal where
  result : Nat
  receiver : Nat
  registry : Edit

def InstallJournal.matches (journal : InstallJournal) (f : Factory) : Prop :=
  journal.result = f.creationAddress ∧ journal.receiver = journal.result ∧
    journal.registry = (registrySlot f.key, journal.result)

/-- Occupancy is observed independently of the registry. The factory and
every previously registered child must be occupied at the creation check. -/
inductive WordStep (keys A : Nat → Prop) (owner : Nat) (creation : Nat → Nat) :
    World → Observation → World → Prop where
  | install {w : World} (f : Factory) (site : DeploySite) (parent : Nat)
      (ownerId : f.address = owner) (created : f.creationAddress = creation f.key)
      (keyIn : keys f.key) (vacant : registered w.factory f.key = 0)
      (journal : InstallJournal) (agrees : journal.matches f)
      (occupied : Nat → Prop) (factoryOccupied : occupied owner)
      (accountAvailability : ¬occupied journal.result)
      (liveCode : ∀ key, keys key → registered w.factory key ≠ 0 → occupied (registered w.factory key))
      (exit post : State) (constructor : ConstructorExit A (w.accounts journal.result) exit owner journal.result)
      (side : List Edit) (clear : RegistryFrame keys side)
      (snapshotFit : w.factory.loadSlot (snapshotSlot parent) < wordLimit)
      (init : Initializer A exit post owner journal.receiver f.key
        (w.factory.loadSlot (snapshotSlot parent))) :
      WordStep keys A owner creation w
        (.created f.key journal.result site (w.factory.loadSlot (snapshotSlot parent)))
        (w.install journal.result journal.registry post side)
  | invoke {w : World} (f : Factory) (ownerId : f.address = owner)
      (keyIn : keys f.key) (present : registered w.factory f.key ≠ 0)
      (receiver : Nat) (loaded : receiver = registered w.factory f.key)
      (caller : Nat) (sel : Selector) (amount : Nat) (post : State)
      (run : Returned A (w.accounts receiver) owner caller sel amount post) :
      WordStep keys A owner creation w (.returned f.key receiver caller sel amount)
        (w.writeAccount receiver post)
  | factoryWrites (w : World) (writes : List Edit) (clear : RegistryFrame keys writes) :
      WordStep keys A owner creation w .idle (w.editFactory writes)
  | exterior (w : World) (target : Nat) (post : State)
      (outside : ∀ key, keys key → registered w.factory key ≠ 0 → registered w.factory key ≠ target) :
      WordStep keys A owner creation w .idle (w.writeAccount target post)
  | rollback (w : World) (discarded : World) :
      WordStep keys A owner creation w .idle w

theorem WordStep.creationNotFactory {keys A owner creation w key target site snapshot next}
    (step : WordStep keys A owner creation w (.created key target site snapshot) next) :
    target ≠ owner := by
  cases step with
  | install _ _ _ _ _ _ _ _ _ _ occupied available _ _ _ _ _ _ _ _ =>
    intro same
    exact available (by simpa only [same] using occupied)

theorem WordStep.invocationReadsRegistry {keys A owner creation w key receiver caller sel amount next}
    (step : WordStep keys A owner creation w (.returned key receiver caller sel amount) next) :
    receiver = registered w.factory key := by
  cases step with
  | invoke _ _ _ _ _ loaded _ _ _ _ _ => exact loaded

private theorem representsInstall {keys A w r key receipt post side}
    (layout : Layout keys) (before : RepresentsWorld keys A w r)
    (keyIn : keys key) (vacant : r.receipts key = none)
    (fresh : r.separate key receipt.target) (live : receipt.target ≠ 0)
    (targetFit : receipt.target < 2^160) (clear : RegistryFrame keys side)
    (books : Books A post []) (read : token post [] = initialized receipt.snapshot)
    (fit : receipt.snapshot < wordLimit) :
    RepresentsWorld keys A (w.install receipt.target (registrySlot key, receipt.target) post side) (r.install key receipt) := by
  have words (other : Nat) (inScope : keys other) :
      registered (w.install receipt.target (registrySlot key, receipt.target) post side).factory other =
        ((r.install key receipt).receipts other |>.map Installation.target).getD 0 := by
    by_cases same : other = key
    · subst other
      simpa [Registry.install] using installWord w post side keyIn targetFit clear
    · simpa [Registry.install, same, before.words other inScope] using
        installOtherWord w post side inScope clear (layout.registryApart key other keyIn inScope (Ne.symm same))
  have casesRow (other : Nat) (entry : Installation) (row : (r.install key receipt).receipts other = some entry) :
      (other = key ∧ entry = receipt) ∨ (other ≠ key ∧ r.receipts other = some entry) := by
    by_cases same : other = key
    · exact .inl ⟨same, by simpa [Registry.install, same, eq_comm] using row⟩
    · exact .inr ⟨same, by simpa [Registry.install, same] using row⟩
  refine ⟨words, ?_, ?_, ?_, ?_⟩
  · intro other entry row
    rcases casesRow other entry row with ⟨rfl, _⟩ | ⟨_, old⟩
    · exact keyIn
    · exact before.scope _ _ old
  · intro other entry row
    rcases casesRow other entry row with ⟨_, rfl⟩ | ⟨_, old⟩
    · exact live
    · exact before.live _ _ old
  · intro other entry row k e foreign installed
    rcases casesRow other entry row with ⟨rfl, rfl⟩ | ⟨apart, old⟩
    · exact fresh k e foreign ((casesRow k e installed).resolve_left (fun h => foreign h.1)).2
    · rcases casesRow k e installed with ⟨rfl, rfl⟩ | ⟨_, previous⟩
      · exact Ne.symm (fresh other entry apart old)
      · exact before.distinct other entry old k e foreign previous
  · intro other entry row
    rcases casesRow other entry row with ⟨_, sameEntry⟩ | ⟨apart, old⟩
    · subst entry
      simpa [Registry.install, World.install, World.editFactory, World.writeAccount] using
        (show Books A post [] ∧ token post [] = initialized receipt.snapshot ∧ (initialized receipt.snapshot).valid
          from ⟨books, read, rfl, Nat.zero_le _, fit⟩)
    · have diff := fresh other entry apart old
      simpa [Registry.install, World.install, World.editFactory, World.writeAccount, diff] using before.token other entry old

theorem WordStep.refines {keys A owner creation w obs next r}
    (step : WordStep keys A owner creation w obs next)
    (layout : Layout keys) (sep : SlotSeparation A) (before : RepresentsWorld keys A w r) :
    ∃ after, RegistryStep owner creation r (obs.project owner) after ∧ RepresentsWorld keys A next after := by
  cases step with
  | install f site parent ownerId created keyIn vacant journal agrees occupied factoryOccupied availability code exit post constructor side clear fit init =>
    obtain ⟨observed, receiver, stored⟩ := agrees
    rw [observed, stored, observed]
    rw [observed] at availability
    have empty : r.receipts f.key = none := by
      cases row : r.receipts f.key with
      | none => rfl
      | some entry =>
        have phys := before.words f.key keyIn
        rw [vacant, row] at phys
        exact False.elim (before.live _ _ row phys.symm)
    have fresh : r.separate f.key f.creationAddress := by
      intro key entry _ row eq
      have word : registered w.factory key = entry.target := before.words key (before.scope _ _ row) |>.trans
        (by simp [row])
      exact availability (eq ▸ word ▸ code key (before.scope _ _ row) (word ▸ before.live _ _ row))
    obtain ⟨books, read⟩ := init.books constructor.books sep fit
    have edge := RegistryStep.install f site _ ownerId created empty fresh fit
    refine ⟨r.install f.key (f.installation (w.factory.loadSlot (snapshotSlot parent))), ?_, ?_⟩
    · simpa only [Observation.project, Factory.installation, ownerId] using edge
    · exact representsInstall (receipt := f.installation (w.factory.loadSlot (snapshotSlot parent))) layout before keyIn empty fresh (Nat.ne_of_gt f.creationFit.1) f.creationFit.2 clear books read fit
  | invoke f ownerId keyIn present receiver loaded caller sel amount post run =>
    subst receiver
    cases row : r.receipts f.key with
    | none => exact False.elim (present ((before.words _ keyIn).trans (by simp [row])))
    | some receipt =>
      have word : registered w.factory f.key = receipt.target := (before.words _ keyIn).trans (by simp [row])
      rw [word] at run ⊢
      obtain ⟨book, eq, valid⟩ := before.token _ _ row
      have fit : (w.accounts receipt.target).loadSlot theoretical.slot < R := by rw [← eq] at valid; exact valid.2.2
      have solvent : total (r.tokens receipt.target).balances ≤ (w.accounts receipt.target).loadSlot theoretical.slot :=
        book.issued ▸ (show (w.accounts receipt.target).loadSlot circulating.slot ≤ _ by rw [← eq] at valid; exact valid.2.1)
      obtain ⟨b, call, books, route, auth⟩ := returnedCall run sep book solvent fit
      rw [eq] at call
      have live := (callRefines call valid).2
      refine ⟨_, .invoke f ownerId row (before.distinct _ _ row) route auth call,
        before.words, before.scope, before.live, before.distinct, ?_⟩
      intro key entry installed
      by_cases same : key = f.key
      · subst key
        have eqEntry := Option.some.inj (installed.symm.trans row)
        subst entry
        simpa [Registry.writeToken, World.writeAccount, token] using
          (show Books A post b ∧ token post b = token post b ∧ (token post b).valid from ⟨books, rfl, live⟩)
      · have diff := before.distinct _ _ row key entry same installed
        simpa [Registry.writeToken, World.writeAccount, diff] using before.token key entry installed
  | factoryWrites writes clear =>
    refine ⟨r, .idle _, { before with words := ?_ }⟩
    intro key keyIn
    simpa [World.editFactory, registered, loadApplyWrites _ _ _ (clear key keyIn)] using before.words key keyIn
  | exterior target post outside =>
    refine ⟨r, .idle _, { before with token := ?_ }⟩
    intro key entry row
    have incl := before.scope _ _ row
    have word : registered w.factory key = entry.target := (before.words _ incl).trans (by simp [row])
    have diff : entry.target ≠ target := word ▸ outside _ incl (word ▸ before.live _ _ row)
    simpa [World.writeAccount, diff] using before.token key entry row
  | rollback => exact ⟨r, .idle _, before⟩

inductive WordHistory (keys A : Nat → Prop) (owner : Nat) (creation : Nat → Nat) :
    World → List Observation → World → Prop where
  | nil : WordHistory keys A owner creation w [] w
  | cons : WordStep keys A owner creation w obs next → WordHistory keys A owner creation next tail final →
      WordHistory keys A owner creation w (obs :: tail) final

/-- The enclosing revert discards the whole attempted journal, including
calls that had already returned and installs that had already written. -/
theorem WordHistory.discard {keys A owner creation before observations discarded}
    (_attempt : WordHistory keys A owner creation before observations discarded) :
    WordStep keys A owner creation before .idle before :=
  .rollback before discarded

theorem WordHistory.refines {keys A owner creation w observations final r}
    (trace : WordHistory keys A owner creation w observations final) (layout : Layout keys)
    (sep : SlotSeparation A)
    (before : RepresentsWorld keys A w r) :
    ∃ after, RegistryHistory owner creation r (observations.map (Observation.project owner)) after ∧ RepresentsWorld keys A final after := by
  induction trace generalizing r with
  | nil => exact ⟨r, .nil, before⟩
  | cons step _ ih =>
    obtain ⟨middle, edge, next⟩ := step.refines layout sep before
    obtain ⟨after, tail, final⟩ := ih next
    exact ⟨after, .cons edge tail, final⟩

theorem fromEmpty {keys A owner creation w observations final}
    (trace : WordHistory keys A owner creation w observations final) (layout : Layout keys)
    (sep : SlotSeparation A)
    (vacant : ∀ key, keys key → registered w.factory key = 0) :
    ∃ after, RegistryHistory owner creation emptyRegistry (observations.map (Observation.project owner)) after ∧ RepresentsWorld keys A final after :=
  trace.refines layout sep (emptyWorld vacant)

theorem committedHeadroom {keys A creation w observations final} (f : Factory)
    (trace : WordHistory keys A f.address creation w observations final) (layout : Layout keys)
    (sep : SlotSeparation A)
    (vacant : ∀ key, keys key → registered w.factory key = 0)
    (keyIn : keys f.key) (created : f.creationAddress = creation f.key)
    (installed : registered final.factory f.key ≠ 0) :
    let events := observations.map (Observation.project f.address)
    ∃ after receipt,
      RegistryHistory f.address creation emptyRegistry events after ∧
      after.receipts f.key = some receipt ∧
      registered final.factory f.key = f.creationAddress ∧
      let rep := final.accounts (registered final.factory f.key)
      let mints := (RegistryEntry.mints f.key events).sum
      rep.loadSlot theoretical.slot - rep.loadSlot circulating.slot = receipt.snapshot - mints ∧
      mints ≤ receipt.snapshot := by
  dsimp only
  let events := observations.map (Observation.project f.address)
  obtain ⟨after, history, represented⟩ := fromEmpty trace layout sep vacant
  cases row : after.receipts f.key with
  | none => exact False.elim (installed ((represented.words _ keyIn).trans (by simp [row])))
  | some receipt =>
    have word : registered final.factory f.key = receipt.target := (represented.words _ keyIn).trans (by simp [row])
    have projected : History f none (events.map (RegistryEntry.project f.key))
        (some ⟨receipt, after.tokens receipt.target⟩) := by
      simpa [Registry.child, emptyRegistry, row, events] using history.project created
    have result := committedChild projected
    obtain ⟨_, physical, _⟩ := represented.token _ _ row
    refine ⟨after, receipt, history, row, word.trans result.1, ?_⟩
    dsimp only
    rw [word]
    have ceiling := congrArg Token.theoretical physical
    have supply := congrArg Token.circulating physical
    simp only [token] at ceiling supply
    rw [ceiling, supply]
    exact result.2.2.2.2.2.2.2

end Inv39.CommittedWrites
