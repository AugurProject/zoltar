import Inv39CurrentProof
import FactoryCatalogue

namespace Inv39.FactoryHistory

open Current

/-- A slice at one actual uint248 registry key. The creation address is the
actual CREATE2 result for this execution slice (see the source boundary). -/
structure Factory where
  address : Nat
  key : Nat
  creationAddress : Nat
  addressFit : 0 < address ∧ address < 2^160
  keyFit : 0 < key ∧ key < 2^248
  creationFit : 0 < creationAddress ∧ creationAddress < 2^160

structure Installation where
  target : Nat
  owner : Nat
  initializer : Nat
  universeKey : Nat
  snapshot : Nat

def Factory.installation (f : Factory) (snapshot : Nat) : Installation :=
  ⟨f.creationAddress, f.address, f.address, f.key, snapshot⟩

structure Child where
  installation : Installation
  token : Token

/-- The subcall routes into a registered token. A direct token call can move
balances, but cannot supply an owner-only mint or burn. -/
inductive Route : Option Selector → Prop where
  | splitIteration : Route (some .mint)
  | burn (site : BurnSite) : Route (some .burn)
  | transfer (sel : Selector)
      (kind : sel = .transfer ∨ sel = .transferFrom ∨
        sel = .transferWithAuthorization ∨ sel = .receiveWithAuthorization) : Route (some sel)
  | frame (sel : Selector) (framing : sel ∈ framingSelectors) : Route (some sel)

inductive Entry where
  | install (site : DeploySite) (receipt : Installation)
  | invoke (target caller : Nat) (selector : Selector) (amount : Nat)
  | idle

def Entry.project : Entry → Option Selector × Nat
  | .install _ receipt => (some .initialize, receipt.snapshot)
  | .invoke _ _ selector amount => (some selector, amount)
  | .idle => (none, 0)

def Entry.initialization : Entry → Option Installation
  | .install _ receipt => some receipt
  | _ => none

def mintAmounts (entries : List Entry) : List Nat :=
  (entries.map Entry.project).filterMap (fun e => successfulMint e.1 e.2)

inductive Step (f : Factory) : Option Child → Entry → Option Child → Prop where
  | install (site : DeploySite) (snapshot : Nat) (fit : snapshot < wordLimit) :
      Step f none (.install site (f.installation snapshot))
        (some ⟨f.installation snapshot, initialized snapshot⟩)
  | invoke {child : Child} {post : Token} {sel : Selector} {amount caller : Nat}
      (route : Route (some sel))
      (privileged : sel = .mint ∨ sel = .burn → caller = f.address)
      (run : Call child.token (some sel) amount post) :
      Step f (some child) (.invoke child.installation.target caller sel amount)
        (some { child with token := post })
  | idle (child : Option Child) : Step f child .idle child

inductive History (f : Factory) : Option Child → List Entry → Option Child → Prop where
  | nil : History f child [] child
  | cons : Step f start entry next → History f next tail finish →
      History f start (entry :: tail) finish

theorem Step.project {f start entry finish} (step : Step f start entry finish) :
    Frame (start.map Child.token) (finish.map Child.token) entry.project.1 entry.project.2 := by
  cases step with
  | install _ _ fit => exact .deploy _ fit
  | invoke _ _ run => exact .call run
  | idle =>
    cases start with
    | none => exact .vacant
    | some child => exact .call (.reverted child.token)

theorem History.project {f start entries finish} (h : History f start entries finish) :
    Current.History (start.map Child.token) (finish.map Child.token) (entries.map Entry.project) := by
  induction h with
  | nil => exact .nil _
  | cons step _ ih => exact .cons step.project ih

theorem installedSuffix {f start entries finish} (h : History f (some start) entries finish) :
    ∃ post, finish = some post ∧ post.installation = start.installation ∧
      entries.filterMap Entry.initialization = [] := by
  generalize hs : (some start : Option Child) = source at h
  induction h generalizing start with
  | nil => exact ⟨start, hs.symm, rfl, rfl⟩
  | cons step tail ih =>
    subst hs
    cases step with
    | invoke => simpa [Entry.initialization] using ih rfl
    | idle => simpa [Entry.initialization] using ih rfl

theorem installationFromVacant {f entries child} (h : History f none entries (some child)) :
    ∃ snapshot, child.installation = f.installation snapshot ∧
      entries.filterMap Entry.initialization = [child.installation] ∧
      child.token.theoretical - child.token.circulating = snapshot - (mintAmounts entries).sum ∧
      (mintAmounts entries).sum ≤ snapshot := by
  generalize hs : (none : Option Child) = start at h
  generalize hf : (some child : Option Child) = finish at h
  induction h with
  | nil => rw [← hs] at hf; cases hf
  | cons step tail ih =>
    subst hs
    cases step with
    | idle => simpa [Entry.initialization, mintAmounts, Entry.project, successfulMint] using! ih rfl hf
    | install site snapshot fit =>
      obtain ⟨post, finishEq, installationEq, noInit⟩ := installedSuffix tail
      have eq := Option.some.inj (hf.trans finishEq)
      subst post
      have projected := hf.symm ▸ tail.project
      have books := headroom fit projected
      exact ⟨snapshot, installationEq, by simp [Entry.initialization, noInit, installationEq],
        by simpa [mintAmounts, Entry.project, successfulMint, Factory.installation] using books⟩

theorem committedChild {f entries child} (h : History f none entries (some child)) :
    child.installation.target = f.creationAddress ∧ child.installation.target ≠ 0 ∧
    child.installation.owner = f.address ∧ child.installation.owner ≠ 0 ∧
    child.installation.initializer = child.installation.owner ∧
    child.installation.universeKey = f.key ∧
    entries.filterMap Entry.initialization = [child.installation] ∧
    child.token.theoretical - child.token.circulating =
      child.installation.snapshot - (mintAmounts entries).sum ∧
    (mintAmounts entries).sum ≤ child.installation.snapshot := by
  obtain ⟨snapshot, inst, unique, books⟩ := installationFromVacant h
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_, unique, ?_⟩
  all_goals simp_all [Factory.installation, Nat.ne_of_gt f.addressFit.1, Nat.ne_of_gt f.creationFit.1]

/-- First split iteration on a vacant key. Publish the two edges only once the
enclosing transaction commits. The initializer and mint share the same target. -/
theorem firstSplit {f snapshot amount post} (fit : snapshot < wordLimit)
    (run : Call (initialized snapshot) (some .mint) amount post) :
    History f none
      [.install .splitIteration (f.installation snapshot),
       .invoke f.creationAddress f.address .mint amount]
      (some ⟨f.installation snapshot, post⟩) := by
  exact .cons (.install _ _ fit) (.cons (.invoke .splitIteration (fun _ => rfl) run) .nil)

/-- The nonzero registry branch keeps the original installation, including
when a later iteration repeats a key in the same split. -/
theorem reusedSplit {f child amount post} (run : Call child.token (some .mint) amount post) :
    Step f (some child) (.invoke child.installation.target f.address .mint amount)
      (some { child with token := post }) :=
  .invoke .splitIteration (fun _ => rfl) run

theorem History.append {f start middle finish es fs}
    (h : History f start es middle) (tail : History f middle fs finish) :
    History f start (es ++ fs) finish := by
  induction h with
  | nil => exact tail
  | cons step _ ih => exact .cons step (ih tail)

theorem validAtPrefix {f entries child} (h : History f none entries (some child)) :
    child.token.valid := by
  have preserve : ∀ {start finish entries}, History f start entries finish →
      (∀ c, start = some c → c.token.valid) → ∀ c, finish = some c → c.token.valid := by
    intro start finish entries h
    induction h with
    | nil => exact id
    | cons step _ ih =>
      intro valid
      apply ih
      intro c hc
      cases step with
      | install _ _ fit =>
        cases hc
        exact ⟨rfl, Nat.zero_le _, fit⟩
      | invoke _ _ run =>
        cases hc
        exact (callRefines run (valid _ rfl)).2
      | idle => exact valid c hc
  exact preserve h (by simp) child rfl

theorem mintAtPrefix {f entries child post amount}
    (h : History f none entries (some child))
    (run : Call child.token (some .mint) amount post) :
    amount ≤ child.token.theoretical - child.token.circulating ∧
    post.theoretical = child.token.theoretical ∧
    post.circulating = child.token.circulating + amount ∧
    post.theoretical - post.circulating =
      child.installation.snapshot - ((mintAmounts entries).sum + amount) := by
  obtain ⟨stepCapacity, theoretical, circulating⟩ :
      amount ≤ child.token.theoretical - child.token.circulating ∧
      post.theoretical = child.token.theoretical ∧
      post.circulating = child.token.circulating + amount := by
    cases run with
    | mint _ cap => exact ⟨by omega, rfl, rfl⟩
    | transfer kind _ _ _ => simp at kind
    | frame _ framed => simp [framingSelectors] at framed
  obtain ⟨_, _, _, _, _, _, _, headroom, _⟩ := committedChild h
  refine ⟨stepCapacity, theoretical, circulating, ?_⟩
  omega

theorem burnAtPrefix {f entries child post amount}
    (h : History f none entries (some child))
    (run : Call child.token (some .burn) amount post) :
    post.theoretical = child.token.theoretical - amount ∧
    post.circulating = child.token.circulating - amount ∧
    post.theoretical - post.circulating = child.token.theoretical - child.token.circulating :=
  burnLowersBoth run (validAtPrefix h)

theorem transferAtPrefix {f entries child post sel amount}
    (h : History f none entries (some child))
    (kind : sel = .transfer ∨ sel = .transferFrom ∨
      sel = .transferWithAuthorization ∨ sel = .receiveWithAuthorization)
    (run : Call child.token (some sel) amount post) : post.supply = child.token.supply :=
  transferPreservesBoth kind run (validAtPrefix h)

/-- Registry receipts live at universe keys, while token writes live at accounts. -/
structure Registry where
  receipts : Nat → Option Installation
  tokens : Nat → Token

def Registry.child (r : Registry) (key : Nat) : Option Child :=
  (r.receipts key).map fun receipt => ⟨receipt, r.tokens receipt.target⟩

def Registry.install (r : Registry) (key : Nat) (receipt : Installation) : Registry :=
  ⟨fun k => if k = key then some receipt else r.receipts k,
    fun a => if a = receipt.target then initialized receipt.snapshot else r.tokens a⟩

def Registry.writeToken (r : Registry) (target : Nat) (post : Token) : Registry :=
  { r with tokens := fun a => if a = target then post else r.tokens a }

/-- An actual installed or invoked account is separate from all foreign rows.
For installation this follows from successful CREATE2 into a fresh account.
For invocation it follows from the distinct live installations. -/
def Registry.separate (r : Registry) (key target : Nat) : Prop :=
  ∀ k receipt, k ≠ key → r.receipts k = some receipt → receipt.target ≠ target

theorem Registry.install_foreign {r : Registry} {key other : Nat} {receipt : Installation}
    (foreign : key ≠ other) (separate : r.separate other receipt.target) :
    (r.install other receipt).child key = r.child key := by
  cases row : r.receipts key with
  | none => simp [Registry.child, Registry.install, foreign, row]
  | some tracked =>
    have account := separate _ _ foreign row
    simp [Registry.child, Registry.install, foreign, row, account]

theorem Registry.writeToken_foreign {r : Registry} {key other target : Nat} {post : Token}
    (foreign : key ≠ other) (separate : r.separate other target) :
    (r.writeToken target post).child key = r.child key := by
  cases row : r.receipts key with
  | none => simp [Registry.child, Registry.writeToken, row]
  | some tracked =>
    have account := separate _ _ foreign row
    simp [Registry.child, Registry.writeToken, row, account]

inductive RegistryEntry where
  | child (key : Nat) (entry : Entry)
  | idle

def RegistryEntry.project (key : Nat) : RegistryEntry → Entry
  | .child k entry => if key = k then entry else .idle
  | .idle => .idle

inductive RegistryStep (owner : Nat) (creation : Nat → Nat) : Registry → RegistryEntry → Registry → Prop where
  | install {r : Registry} (f : Factory) (site : DeploySite) (snapshot : Nat)
      (factory : f.address = owner) (created : f.creationAddress = creation f.key)
      (vacant : r.receipts f.key = none)
      (fresh : r.separate f.key f.creationAddress) (fit : snapshot < wordLimit) :
      RegistryStep owner creation r (.child f.key (.install site (f.installation snapshot)))
        (r.install f.key (f.installation snapshot))
  | invoke {r : Registry} (f : Factory) {receipt : Installation}
      {caller amount : Nat} {sel : Selector} {post : Token}
      (factory : f.address = owner) (installed : r.receipts f.key = some receipt)
      (distinct : r.separate f.key receipt.target) (route : Route (some sel))
      (privileged : sel = .mint ∨ sel = .burn → caller = owner)
      (run : Call (r.tokens receipt.target) (some sel) amount post) :
      RegistryStep owner creation r (.child f.key (.invoke receipt.target caller sel amount))
        (r.writeToken receipt.target post)
  | idle (r : Registry) : RegistryStep owner creation r .idle r

theorem RegistryStep.project {f creation start entry finish}
    (step : RegistryStep f.address creation start entry finish)
    (tracked : f.creationAddress = creation f.key) :
    Step f (start.child f.key) (entry.project f.key) (finish.child f.key) := by
  cases step with
  | install g site snapshot owner created vacant fresh fit =>
    by_cases key : f.key = g.key
    · have target : f.creationAddress = g.creationAddress := tracked.trans ((congrArg creation key).trans created.symm)
      have receipt : g.installation snapshot = f.installation snapshot := by
        simp [Factory.installation, owner, key, target]
      simpa [Registry.child, RegistryEntry.project, key, vacant, Registry.install, receipt]
        using! (Step.install (f := f) site snapshot fit)
    · have frame := Registry.install_foreign (receipt := g.installation snapshot) key fresh
      simpa [RegistryEntry.project, key, frame]
        using (Step.idle (f := f) (start.child f.key))
  | invoke g owner installed distinct route privileged run =>
    by_cases key : f.key = g.key
    · simpa [RegistryEntry.project, Registry.child, Registry.writeToken, key, installed]
        using (Step.invoke (f := f) route privileged run)
    · simpa [RegistryEntry.project, key, Registry.writeToken_foreign key distinct]
        using (Step.idle (f := f) (start.child f.key))
  | idle => exact .idle _

inductive RegistryHistory (owner : Nat) (creation : Nat → Nat) : Registry → List RegistryEntry → Registry → Prop where
  | nil : RegistryHistory owner creation state [] state
  | cons : RegistryStep owner creation start entry next → RegistryHistory owner creation next tail finish →
      RegistryHistory owner creation start (entry :: tail) finish

theorem RegistryHistory.project {f creation start entries finish}
    (history : RegistryHistory f.address creation start entries finish)
    (tracked : f.creationAddress = creation f.key) :
    History f (start.child f.key) (entries.map (RegistryEntry.project f.key))
      (finish.child f.key) := by
  induction history with
  | nil => exact .nil
  | cons step _ ih => exact .cons (step.project tracked) ih

def RegistryEntry.mints (key : Nat) (entries : List RegistryEntry) : List Nat :=
  mintAmounts (entries.map (RegistryEntry.project key))

theorem foreignMintTally {key other : Nat} (foreign : key ≠ other) (entry : Entry)
    (tail : List RegistryEntry) :
    RegistryEntry.mints key (.child other entry :: tail) = RegistryEntry.mints key tail := by
  simp [RegistryEntry.mints, RegistryEntry.project, foreign, mintAmounts, Entry.project, successfulMint]

theorem RegistryStep.foreignFrame {owner key creation start finish other entry}
    (step : RegistryStep owner creation start (.child other entry) finish)
    (foreign : key ≠ other) (tail : List RegistryEntry) :
    finish.child key = start.child key ∧
      RegistryEntry.mints key (.child other entry :: tail) = RegistryEntry.mints key tail := by
  refine ⟨?_, foreignMintTally foreign entry tail⟩
  cases step with
  | install _ _ _ _ _ _ fresh _ => exact Registry.install_foreign foreign fresh
  | invoke _ _ _ distinct _ _ _ => exact Registry.writeToken_foreign foreign distinct

end Inv39.FactoryHistory
