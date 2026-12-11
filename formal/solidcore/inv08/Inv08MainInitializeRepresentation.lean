import Inv08MainHistoryProved
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory
open MainExpiry MainPreview

/-- Fresh deployed storage; constructor/environment state remains unconstrained. -/
def ZeroStorage (state : Source.State) := ∀ slot,state.loadSlot slot=0

theorem Fields.zero (zero : ZeroStorage state) (base tm : Nat) :
    Fields state base (Current.genesis 0 tm) := by
  refine ⟨?_,?_,?_,?_,?_,?_,?_,?_⟩
  · unfold durationAt;rw [zero];rfl
  · unfold latestAt;rw [zero];rfl
  · unfold settledAt;rw [zero];rfl
  · unfold cursorAt;rw [zero];rfl
  · unfold MainRelease.outstandingAt;rw [zero];rfl
  · intro id bound;unfold endAt;rw [zero];rfl
  · intro id bound;unfold recordRate;rw [zero];rfl
  · intro id bound;unfold recordWeight;rw [zero];rfl

theorem Fields.durationWrite (h : Fields state base p) (duration : Nat) (fit : duration<2^48)
    (apart : RecordsApart base base p.last) :
    Fields (MainInitialize.durationState state base duration) base {p with duration:=duration} := by
  have header := MainInitialize.durationHeader state base duration fit
  have fixed (offset : Nat) (bound : offset=1 ∨ offset=2) :
      (MainInitialize.durationState state base duration).loadSlot (memberSlot base offset)=
        state.loadSlot (memberSlot base offset) := by
    apply MainInitialize.durationOutside
    rcases bound with rfl|rfl <;>
      exact MainRelease.slotsDistinct base 0 _ (by decide) (by decide) (by decide)
  have records (id : Nat) (bound : id≤p.last) (field : Nat) (small : field<3) :
      (MainInitialize.durationState state base duration).loadSlot (memberSlot (recordSlot base id) field)=
        state.loadSlot (memberSlot (recordSlot base id) field) :=
    MainInitialize.durationOutside state base duration _ (Ne.symm (apart id bound field small 0 (by decide)))
  refine ⟨header.1,header.2.1.trans h.latest,header.2.2.trans h.settled,?_,?_,?_,?_,?_⟩
  · unfold cursorAt;rw [fixed 2 (Or.inr rfl)];exact h.cursor
  · unfold MainRelease.outstandingAt;rw [fixed 1 (Or.inl rfl)];exact h.outstanding
  · intro id bound;unfold endAt;rw [records id bound 0 (by decide)];exact h.ends id bound
  · intro id bound;unfold recordRate;rw [records id bound 1 (by decide)];exact h.rates id bound
  · intro id bound;unfold recordWeight;rw [records id bound 2 (by decide)];exact h.weights id bound

theorem Fields.durationOther (h : Fields state base p) (changed duration : Nat)
    (different : base=1 ∧ changed=5 ∨ base=5 ∧ changed=1)
    (apart : RecordsApart base changed p.last) :
    Fields (MainInitialize.durationState state changed duration) base p := by
  have fixed (offset : Nat) (bound : offset<3) :
      (MainInitialize.durationState state changed duration).loadSlot (memberSlot base offset)=
        state.loadSlot (memberSlot base offset) := by
    apply MainInitialize.durationOutside
    rcases different with ⟨rfl,rfl⟩|⟨rfl,rfl⟩ <;>
      have cases : offset=0 ∨ offset=1 ∨ offset=2 := by omega
    all_goals rcases cases with rfl|rfl|rfl <;> decide
  have records (id : Nat) (bound : id≤p.last) (field : Nat) (small : field<3) :
      (MainInitialize.durationState state changed duration).loadSlot (memberSlot (recordSlot base id) field)=
        state.loadSlot (memberSlot (recordSlot base id) field) :=
    MainInitialize.durationOutside state changed duration _ (Ne.symm (apart id bound field small 0 (by decide)))
  refine ⟨?_,?_,?_,?_,?_,?_,?_,?_⟩
  · unfold durationAt;rw [fixed 0 (by decide)];exact h.duration
  · unfold latestAt;rw [fixed 0 (by decide)];exact h.latest
  · unfold settledAt;rw [fixed 0 (by decide)];exact h.settled
  · unfold cursorAt;rw [fixed 2 (by decide)];exact h.cursor
  · unfold MainRelease.outstandingAt;rw [fixed 1 (by decide)];exact h.outstanding
  · intro i bound;unfold endAt;rw [records i bound 0 (by decide)];exact h.ends i bound
  · intro i bound;unfold recordRate;rw [records i bound 1 (by decide)];exact h.rates i bound
  · intro i bound;unfold recordWeight;rw [records i bound 2 (by decide)];exact h.weights i bound

theorem initializeReadback (zero : ZeroStorage state) (dp dr tm : Nat)
    (pf : dp<2^48) (rf : dr<2^48) (tf : tm<2^48)
    (sep : Separated (Current.Pair.genesis dp dr tm)) :
    PairRep (MainInitialize.initializedState state dp dr tm) (Current.Pair.genesis dp dr tm) := by
  have purchase := (Fields.zero zero 1 tm).durationWrite dp pf
    (sep.apart 0 (by decide) 1 (Or.inl rfl))
  have purchaseBoth := purchase.durationOther 5 dr (Or.inl ⟨rfl,rfl⟩)
    (sep.apart 0 (by decide) 5 (Or.inr rfl))
  have resolutionBefore := (Fields.zero zero 5 tm).durationOther 1 dp (Or.inr ⟨rfl,rfl⟩)
    (sep.apart 1 (by decide) 1 (Or.inl rfl))
  have resolution := resolutionBefore.durationWrite dr rf
    (sep.apart 1 (by decide) 5 (Or.inr rfl))
  have purchaseClock := purchaseBoth.clock (Or.inl rfl)
    (fun id bound field small => sep.scalar 0 (by decide) id bound field small 0 (by decide)) tm
  have resolutionClock := resolution.clock (Or.inr rfl)
    (fun id bound field small => sep.scalar 1 (by decide) id bound field small 0 (by decide)) tm
  have clock := clockThrough (MainInitialize.durationState (MainInitialize.durationState state 1 dp) 5 dr) tm tf
  exact ⟨⟨purchaseClock,clock⟩,⟨resolutionClock,clock⟩⟩

theorem initializeRuntimeState (c : Context) (r : Runtime) (dp dr : Nat) :
    (MainInitialize.afterCall c r dp dr).state=
      MainInitialize.initializedState r.state dp dr (MainInitialize.clockWord c) := rfl

theorem initializeResultStorage (c : Context) (state : State) (dp dr : Nat) :
    (MainInitialize.returnedState c state dp dr).storage=
      (MainInitialize.initializedState (MainInitialize.entryState c state) dp dr
        (MainInitialize.clockWord c)).storage := by
  change (MainInitialize.afterCall c (MainInitialize.baseRuntime c state) dp dr).state.storage=_
  rw [initializeRuntimeState]
  rfl

theorem initializeSelector (n : Nat) (c : Context) (state : State) (dp dr : Nat)
    (zero : ZeroStorage state) (fields : c.storageFields=Inv08.model.core.context.storageFields)
    (zeroValue : c.value=0) (clone : MainClone.Clone c {state:=state,locals:=[]})
    (pf : dp<2^48) (rf : dr<2^48) (pp : 0<dp) (rp : 0<dr)
    (tf : MainInitialize.clockWord c<2^48)
    (sep : Separated (Current.Pair.genesis dp dr (MainInitialize.clockWord c))) :
    Inv08.model.callTargetWithContextTree (n+65) (.selector 3214721827) c state [.word dp,.word dr]=
      some (pure (.returned (MainInitialize.returnedState c state dp dr) [])) ∧
    PairRep (MainInitialize.returnedState c state dp dr)
      (Current.Pair.genesis dp dr (MainInitialize.clockWord c)) ∧
    Current.PairReachable (Current.Pair.genesis dp dr (MainInitialize.clockWord c)) [] 0 [] 0 := by
  have fresh : durationAt state 1=0 := by unfold durationAt;rw [zero];rfl
  have entryZero : ZeroStorage (MainInitialize.entryState c state) := by
    intro slot
    exact (MainPublicRelease.slotsStorage state _ rfl slot).trans (zero slot)
  exact ⟨MainInitialize.selectorCallWithContext n c state dp dr fields zeroValue clone fresh pf rf pp rp tf,
    (initializeReadback entryZero dp dr _ pf rf tf sep).storage (initializeResultStorage c state dp dr),
    Current.PairReachable.start pp rp tf pf rf⟩

end Inv08.MainHistory
