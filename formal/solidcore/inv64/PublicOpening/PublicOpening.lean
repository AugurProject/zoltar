import DepositRead
import LiveRescue

namespace Inv64.PublicOpening
open DepositRead
open CanonicalRescue (TokenState)
open LiveRescue (RepImplementation)

def effective (c : Context) : Entry → Nat
  | .direct sender => capitalOwner c.ledger sender c.reportOwner
  | .report _ sponsor => sponsor

theorem sender {c : Context} {e : Entry} {owner : Nat}
    (h : resolve c e = some owner) : owner = effective c e := by
  unfold resolve at h
  split at h
  · contradiction
  · cases e with
    | direct s => exact (Option.some.inj h).symm
    | report f s =>
      simp only at h
      split at h
      · rename_i valid
        simpa [capitalOwner, valid.2.2, effective] using (Option.some.inj h).symm
      · contradiction

/-- A public live commitment excludes an absent node and retired leaf.
    ID zero is unallocated in the canonical index. -/
theorem liveFields {s : Storage} {o : Nat} (empty : (s.leaves 0).node = 0)
    (live : 0 < (positions s o).commitment) :
    let id := (s.owners o).id
    id ≠ 0 ∧ (s.leaves id).node ≠ 0 ∧ (s.leaves id).retired = false ∧ 0 < (s.leaves id).commitment := by
  dsimp only
  unfold positions accountOf at live
  by_cases node : (s.leaves (s.owners o).id).node = 0
  · simp [node] at live
  cases retired : (s.leaves (s.owners o).id).retired <;> simp [node, retired] at live
  exact ⟨fun h => node (h ▸ empty), node, rfl, live⟩

theorem settledLive {s : Storage} {o : Nat} {out : Settlement}
    (empty : (s.leaves 0).node = 0) (live : 0 < (positions s o).commitment)
    (done_ : settle s o = some out) :
    out.account.id = (s.owners o).id ∧ out.account.id ≠ 0 ∧
    accountOf out.account.id out.leaf = positions s o := by
  obtain ⟨id, node, active, pos⟩ := liveFields empty live
  simp [settle, claim, id, node, active, Nat.ne_of_gt pos] at done_
  obtain ⟨_, eq⟩ := done_
  subst out
  exact ⟨rfl, id, by simp [positions, accountOf, node, active]⟩

structure Payment where
  pull : TokenState → Nat → Nat → Nat → Option TokenState
  frame : ∀ {s t ledger owner amount}, pull s ledger owner amount = some t →
    ∀ a, a ≠ owner → a ≠ ledger → t.balanceOf a = s.balanceOf a

def configured (rep : RepImplementation) : Payment :=
  ⟨rep.pull, fun paid => LiveRescue.pull_frame paid⟩

structure State where
  store : Storage
  rep : TokenState

inductive Result where
  | reverted
  | differentBranch
  | rescued (next : State)

def cut (m : Market) (prices : Prices) (ctx : Context) : ObservedPrice.Cut :=
  ⟨m.now, m.validUntil, ctx.importing, prices.liquidationSlot, m.observedPrice⟩

-- Structural writes common to both selectors. The target delegatecall only
-- updates the target field outside this projection and can still revert.
def persist (s : Storage) (p : Prefix) (after : Position) : Storage :=
  {owners := fun a => if a = p.owner then p.settled.account else s.owners a
   cash := p.settled.cash
   leaves := fun id => if id = p.settled.account.id then
     {p.settled.leaf with rep := after.rep, commitment := after.commitment, price := after.maxPrice, mutationEpoch := after.mutationEpoch}
     else s.leaves id}

-- An early revert has no successful checkpoint receipt. Amount and entry
-- checks are enforced by depositPrefix. Optional fees frame all REP fields.
def execute (ctx : Context) (prices : Prices) (e : Entry) (amount : Nat) (s : State)
    (fees : Option (Nat → Nat)) (rep : Payment) (suffix : Bool) : Result :=
  match fees with
  | none => .reverted
  | some fee =>
    let warmed := withCheckpointFees s.store fee
    match depositPrefix ctx warmed e amount with
    | none => .reverted
    | some p =>
      let before := accountOf p.settled.account.id p.settled.leaf
      if p.settled.account.id = 0 ∨ before.maxPrice ≥ prices.liquidationSlot then .differentBranch
      else match rescueRead prices p amount with
      | none => .reverted
      | some (_, after) =>
        match rep.pull s.rep ctx.ledger p.owner amount with
        | none => .reverted
        | some moved => if suffix then .rescued ⟨persist warmed p after, moved⟩ else .reverted

-- Other live owners with an authentic accountOf.owner cannot alias the
-- selected ID, even without an injectivity assumption on the owner map.
theorem distinctId {s : Storage} {a b : Nat} (different : a ≠ b)
    (ha : (positions s a).owner = a) (hb : (positions s b).owner = b) :
    (s.owners a).id ≠ (s.owners b).id := by
  intro same
  apply different
  unfold positions at ha hb
  rw [same] at ha
  exact ha.symm.trans hb

structure Success (ctx : Context) (prices : Prices) (owner amount : Nat) (s next : State) : Prop where
  fresh : prices.market.fresh
  backed : prices.conservativeSlot ≤ (positions next.store owner).maxPrice
  healedOwner : positions next.store owner = healed prices.market (positions s.store owner) amount
  sameId : (next.store.owners owner).id = (s.store.owners owner).id
  started : liquidationStarted prices.market (positions next.store owner) = 0
  elapsed : liquidationElapsed prices.market (positions next.store owner) = 0
  otherId : ∀ id, id ≠ (s.store.owners owner).id →
    (next.store.leaves id).rep = (s.store.leaves id).rep
  otherPrincipal : ∀ a, a ≠ owner → (positions s.store a).owner = a →
    (positions next.store a).rep = (positions s.store a).rep
  otherWallet : ∀ a, a ≠ owner → a ≠ ctx.ledger → next.rep.balanceOf a = s.rep.balanceOf a

theorem opening (ctx : Context) (prices : Prices) (e : Entry) (amount : Nat) (s : State)
    (fees : Option (Nat → Nat)) (rep : Payment) (suffix : Bool)
    (empty : (s.store.leaves 0).node = 0)
    (live : 0 < (positions s.store (effective ctx e)).commitment)
    (owns : (positions s.store (effective ctx e)).owner = effective ctx e)
    (below : (positions s.store (effective ctx e)).maxPrice < prices.liquidationSlot)
    (cache : prices.coherent) (valid : prices.market.uncertainty < oraclePrecision)
    (history : ObservedPrice.History (cut prices.market prices ctx)) :
    match execute ctx prices e amount s fees rep suffix with
    | .reverted => True
    | .differentBranch => False
    | .rescued next => Success ctx prices (effective ctx e) amount s next := by
  cases fees with
  | none => trivial
  | some fee =>
    let w := withCheckpointFees s.store fee
    unfold execute
    dsimp only
    cases hp : depositPrefix ctx (withCheckpointFees s.store fee) e amount with
    | none => trivial
    | some p =>
      have facts := prefix_settles hp
      have owner := sender facts.1
      have l : 0 < (positions w p.owner).commitment := by simpa [owner, w] using! live
      obtain ⟨id, nonzero, read⟩ := settledLive (s := w) empty l facts.2.1
      have read' : accountOf p.settled.account.id p.settled.leaf =
          positions s.store (effective ctx e) := by simpa [w, owner] using! read
      have poor : ¬ (accountOf p.settled.account.id p.settled.leaf).maxPrice ≥ prices.liquidationSlot := by
        rw [read']; omega
      simp only [nonzero, poor, or_self, ↓reduceIte]
      cases hr : rescueRead prices p amount with
      | none => trivial
      | some pair =>
        obtain ⟨before, after⟩ := pair
        obtain ⟨same, _, _, fresh, _, backs, heal⟩ := live_replacement hp hr cache valid
        have hbefore : before = positions s.store (effective ctx e) := by simpa [owner] using! same
        have hHeal : after = healed prices.market (accountOf p.settled.account.id p.settled.leaf) amount := by
          rw [heal, read', hbefore]
        have committed : 0 < (accountOf p.settled.account.id p.settled.leaf).commitment := read' ▸ live
        by_cases noNode : p.settled.leaf.node = 0
        · simp [accountOf, noNode] at committed
        cases retired : p.settled.leaf.retired with
        | true => simp [accountOf, noNode, retired] at committed
        | false =>
          have selected : positions (persist w p after) (effective ctx e) = after := by
            rw [← owner, hHeal]
            simp [positions, persist, healed, accountOf, noNode, retired]
          cases paid : rep.pull s.rep ctx.ledger p.owner amount with
          | none => trivial
          | some moved =>
            cases suffix with
            | false => trivial
            | true =>
              have opened : ctx.importing = false := by
                cases h : ctx.importing <;> first | rfl | simp [depositPrefix, facts.1, h] at hp
              have clocks := ObservedPrice.rescue_clocks history opened fresh prices.market after rfl cache.1 valid backs
              refine ⟨fresh, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
              · change prices.conservativeSlot ≤ (positions (persist w p after) _).maxPrice
                rw [selected, cache.2]; exact backs
              · change positions (persist w p after) _ = _
                rw [selected, heal, hbefore]
              · change ((persist w p after).owners _).id = _
                simpa [persist, ← owner] using! id
              · change liquidationStarted _ (positions (persist w p after) _) = 0
                rw [selected]
                exact clocks.1
              · change liquidationElapsed _ (positions (persist w p after) _) = 0
                rw [selected]
                exact clocks.2
              · intro key other
                have diff : key ≠ p.settled.account.id := by rw [id, owner]; exact other
                change ((persist w p after).leaves key).rep = _
                simp [persist, diff, w, withCheckpointFees]
              · intro a different correct
                have diffId := distinctId different correct owns
                have other : a ≠ p.owner := by simpa [owner] using different
                have idx : (w.owners a).id ≠ p.settled.account.id := by rw [id, owner]; exact diffId
                change (positions (persist w p after) a).rep = _
                change (positions (persist w p after) a).rep = (positions w a).rep
                simp [positions, persist, other, idx]
              · intro a different outside
                exact rep.frame paid a (by simpa [owner] using different) outside

def committed (s : State) : Result → Option State
  | .reverted => some s
  | .differentBranch => none
  | .rescued next => some next

theorem refusal {ctx : Context} {prices : Prices} {owner amount : Nat} {s : State} {r : Result}
    (effects : match r with
      | .reverted => True
      | .differentBranch => False
      | .rescued next => Success ctx prices owner amount s next)
    (live : 0 < (positions s.store owner).commitment)
    (multiplier : 0 < prices.market.multiplier)
    (bad : prices.market.validUntil ≤ prices.market.now ∨
      amount < requiredPrincipal (positions s.store owner).commitment prices.conservativeSlot
        prices.market.multiplier - (positions s.store owner).rep) :
    r = .reverted ∧ committed s r = some s := by
  cases r with
  | reverted => exact ⟨rfl, rfl⟩
  | differentBranch => contradiction
  | rescued next =>
    change Success _ _ _ _ _ _ at effects
    rcases bad with stale | short
    · have fresh := effects.fresh
      unfold Market.fresh at fresh
      omega
    · have backed := effects.backed
      rw [effects.healedOwner] at backed
      change prices.conservativeSlot ≤ maxHealthy ((positions s.store owner).rep + amount)
        (positions s.store owner).commitment prices.market.multiplier at backed
      have enough := (backing_iff live multiplier).mp backed
      omega

-- The only write to Position.node constructs the full Position at ++lastPositionId.
-- Remaining source operations preserve this projection, and a reverted frame restores it.
inductive NodeHistory : Nat → Nat → (Nat → Nat) → Prop where
  | init : NodeHistory 0 0 (fun _ => 0)
  | create {last node f} (h : NodeHistory last node f) :
      NodeHistory (last + 1) (node + 1) (fun i => if i = last + 1 then node + 1 else f i)
  | branch {last node f} (h : NodeHistory last node f) : NodeHistory last (node + 1) f
  | frame {last node f} (h : NodeHistory last node f) : NodeHistory last node f
  | rollback {last node f} (h : NodeHistory last node f) : NodeHistory last node f

def UniqueNodes (f : Nat → Nat) : Prop := ∀ i j, f i ≠ 0 → f i = f j → i = j

theorem allocation {f last node} (h : NodeHistory last node f) :
    f 0 = 0 ∧ (∀ i, f i ≤ node) ∧ UniqueNodes f := by
  induction h with
  | init => simp [UniqueNodes]
  | frame _ ih | rollback _ ih => exact ih
  | branch _ ih => exact ⟨ih.1, fun i => Nat.le.step (ih.2.1 i), ih.2.2⟩
  | @create last node f _ ih =>
    refine ⟨by simp [ih.1], ?_, ?_⟩
    · intro i
      dsimp only
      split <;> first | exact Nat.le_refl _ | exact Nat.le.step (ih.2.1 _)
    · intro i j nz same
      have hi := ih.2.1 i
      have hj := ih.2.1 j
      by_cases a : i = last + 1 <;> by_cases b : j = last + 1 <;>
        simp [a, b] at nz same ⊢
      all_goals first | omega | exact ih.2.2 _ _ nz same

-- One physical nodes[position.node].rep write implements an update at one
-- logical position ID for every assigned and unassigned index entry.
theorem addressedWrite {f last node} (h : NodeHistory last node f) (id : Nat) (live : f id ≠ 0)
    (old : Nat → Nat) (value : Nat) (key : Nat) :
    (if f key = f id then value else old (f key)) = (if key = id then value else old (f key)) := by
  by_cases same : key = id
  · simp [same]
  · have distinct : f key ≠ f id := fun eq => same (((allocation h).2.2 id key live eq.symm).symm)
    simp [same, distinct]

-- Accepted price and both price caches have one writer, using the same read
-- of the canonical feed's uncertainty. An untouched initial cache is zero.
inductive CacheHistory : Nat → Nat → Nat → Nat → Prop where
  | init (u) : CacheHistory 0 u 0 0
  | accept {old u0 lo hi} (h : CacheHistory old u0 lo hi) (price u) :
      CacheHistory price u (liquidation price u) (repair price u)
  | frame {p u l c} (h : CacheHistory p u l c) : CacheHistory p u l c
  | rollback {p u l c} (h : CacheHistory p u l c) : CacheHistory p u l c

theorem cached {p u l c} (h : CacheHistory p u l c) (nonzero : 0 < l) :
    l = liquidation p u ∧ c = repair p u := by
  induction h with
  | init => contradiction
  | accept => exact ⟨rfl, rfl⟩
  | frame _ ih | rollback _ ih => exact ih nonzero

theorem catalogue (ctx : Context) (prices : Prices) (e : Entry) (amount : Nat) (s : State)
    (fees : Option (Nat → Nat)) (rep : Payment) (suffix : Bool)
    {last node : Nat} (nodes : NodeHistory last node (fun id => (s.store.leaves id).node))
    (live : 0 < (positions s.store (effective ctx e)).commitment)
    (owns : (positions s.store (effective ctx e)).owner = effective ctx e)
    (below : (positions s.store (effective ctx e)).maxPrice < prices.liquidationSlot)
    (cacheHistory : CacheHistory prices.market.price prices.market.uncertainty
      prices.liquidationSlot prices.conservativeSlot)
    (valid : prices.market.uncertainty < oraclePrecision)
    (history : ObservedPrice.History (cut prices.market prices ctx))
    (multiplier : 0 < prices.market.multiplier) :
    let owner := effective ctx e
    let result := execute ctx prices e amount s fees rep suffix
    (∀ next, result = .rescued next → Success ctx prices owner amount s next) ∧
    ((prices.market.validUntil ≤ prices.market.now ∨
      amount < requiredPrincipal (positions s.store owner).commitment prices.conservativeSlot
        prices.market.multiplier - (positions s.store owner).rep) →
      result = .reverted ∧ committed s result = some s) := by
  have cache : prices.coherent := cached cacheHistory (by omega)
  have effects := opening ctx prices e amount s fees rep suffix (allocation nodes).1
    live owns below cache valid history
  refine ⟨?_, refusal effects live multiplier⟩
  intro next done_
  rw [done_] at effects
  exact effects

#print axioms catalogue
#print axioms cached
#print axioms allocation
#print axioms addressedWrite
#print axioms sender
#print axioms liveFields
#print axioms settledLive
#print axioms distinctId
#print axioms opening
#print axioms refusal
end Inv64.PublicOpening
