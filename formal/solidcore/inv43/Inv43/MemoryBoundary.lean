import Inv43.AllocationBoundary

open SolidCore.Solidity SolidCore.Solidity.Source
namespace Inv43Copy

def overwrite (r : Runtime) (id : Nat) (bs : List Source.Byte) : Runtime :=
  { r with memory := r.memory.insertLoop id (.bytes bs) }

theorem loadOverwritten (r : Runtime) (id : Nat) (bs : List Source.Byte) :
    (overwrite r id bs).loadMemory? id = some (.bytes bs) := by
  change (r.memory.insert id (.bytes bs))[id]? = _
  simp

theorem loadFramed (r : Runtime) (id other : Nat) (bs : List Source.Byte) (hne : other ≠ id) :
    (overwrite r id bs).loadMemory? other = r.loadMemory? other := by
  change (r.memory.insert id (.bytes bs))[other]? = r.memory[other]?
  rw [Std.HashMap.getElem?_insert]; simp [hne.symm]

theorem resolvedRead (c : Context) (r : Runtime) (id index : Nat) (bs : List Source.Byte)
    (byte : Nat) (loaded : r.loadMemory? id = some (.bytes bs))
    (read : (Value.bytes bs).index? index = .ok (.word byte)) :
    (ResolvedLValue.valueIndex (.memoryCell id) index).read c r = .ok (.word byte) := by
  have base : (ResolvedLValue.memoryCell id).read c r = .ok (.bytes bs) := by
    simp [ResolvedLValue.read, ResolvedLValue.readRaw, loaded, Runtime.derefMemoryValue,
      Bind.bind, Except.bind]
  unfold ResolvedLValue.read
  simp [ResolvedLValue.readRaw, base, read, Runtime.derefMemoryValue, Bind.bind, Except.bind]

/-- An indexed update never changes a list's length. -/
private theorem updateAtLength {α : Type} :
    ∀ {xs ys : List α} {i : Nat} {v : α}, listUpdateAt? xs i v = some ys → ys.length = xs.length
  | [], _, _, _, h => by simp [listUpdateAt?] at h
  | _ :: _, _, 0, _, h => by simp only [listUpdateAt?, Option.some.injEq] at h; subst h; rfl
  | _ :: _, _, _ + 1, _, h => by
      simp only [listUpdateAt?] at h
      split at h
      · rename_i updated hu
        cases h
        simp [updateAtLength hu]
      · cases h

theorem resolvedWrite (c : Context) (r : Runtime) (id index byte : Nat)
    (bs next : List Source.Byte) (loaded : r.loadMemory? id = some (.bytes bs))
    (write : (Value.bytes bs).setIndex? index (.word byte) = .ok (.bytes next)) :
    (ResolvedLValue.valueIndex (.memoryCell id) index).write c r (.word byte) =
      .ok (overwrite r id next) := by
  have base : (ResolvedLValue.memoryCell id).read c r = .ok (.bytes bs) := by
    simp [ResolvedLValue.read, ResolvedLValue.readRaw, loaded, Runtime.derefMemoryValue,
      Bind.bind, Except.bind]
  -- PR3's storeMemory? drops yulBytesTails only when the byte length changes; a byte write keeps it.
  have sameLength : bs.length = next.length := by
    simp only [Value.setIndex?, Value.asWord?] at write
    split at write
    · rename_i updated hu
      cases write
      rw [updateAtLength hu, List.length_map]
    · cases write
  simp [ResolvedLValue.write, base, Runtime.derefMemoryValue, Runtime.memoryStoreValue,
    Value.isMemoryObject, write, ResolvedLValue.writeContainer, Runtime.storeMemory?,
    loaded, Runtime.memoryStoredValue, overwrite, Bind.bind, Except.bind, sameLength]

/-- Copy after resolving the source and destination memory cells. -/
def copyMemory (c : Context) (source target offset : Nat) :
    Nat → Nat → Runtime → Except RevertData Runtime
  | 0, _, r => .ok r
  | n+1, i, r => do
      let srcIndex ← BinaryOp.applyWord true .add offset i
      let byte ← (ResolvedLValue.valueIndex (.memoryCell source) srcIndex).read c r
      let r' ← (ResolvedLValue.valueIndex (.memoryCell target) i).write c r byte
      let next ← BinaryOp.applyWord true .add i 1
      copyMemory c source target offset n next r'

theorem copyMemory_refines (c : Context) (src dst off n i : Nat) (r : Runtime)
    (bs before after : List Source.Byte) (hne : src ≠ dst)
    (source : r.loadMemory? src = some (.bytes bs))
    (target : r.loadMemory? dst = some (.bytes before))
    (copied : copySteps (.bytes bs) off n i (.bytes before) = .ok (.bytes after)) :
    ∃ r', copyMemory c src dst off n i r = .ok r' ∧
      r'.loadMemory? dst = some (.bytes after) ∧
      ∀ j, j ≠ dst → r'.loadMemory? j = r.loadMemory? j := by
  induction n generalizing i r before with
  | zero =>
    have eq : before = after := by simpa [copySteps] using copied
    subst after
    exact ⟨r, rfl, target, fun _ _ => rfl⟩
  | succ n ih =>
    cases hidx : BinaryOp.applyWord true .add off i with
    | error err => simp [copySteps, hidx, Bind.bind, Except.bind] at copied
    | ok si =>
      cases hread : (Value.bytes bs).index? si with
      | error err => simp [copySteps, hidx, hread, Bind.bind, Except.bind] at copied
      | ok v =>
        have hv : ∃ byte, v = .word byte := by
          simp only [Value.index?] at hread
          split at hread
          · exact ⟨_, (Except.ok.inj hread).symm⟩
          · contradiction
        obtain ⟨byte, rfl⟩ := hv
        cases hwrite : (Value.bytes before).setIndex? i (.word byte) with
        | error err => simp [copySteps, hidx, hread, hwrite, Bind.bind, Except.bind] at copied
        | ok w =>
          have hw : ∃ bytes, w = .bytes bytes := by
            simp only [Value.setIndex?, Value.asWord?] at hwrite
            split at hwrite
            · exact ⟨_, (Except.ok.inj hwrite).symm⟩
            · contradiction
          obtain ⟨mid, rfl⟩ := hw
          cases hnext : BinaryOp.applyWord true .add i 1 with
          | error err => simp [copySteps, hidx, hread, hwrite, hnext, Bind.bind, Except.bind] at copied
          | ok j =>
            simp only [copySteps, hidx, hread, hwrite, hnext, Bind.bind, Except.bind] at copied
            let rMid := overwrite r dst mid
            obtain ⟨r', hrun, hdst, hframe⟩ :=
              ih j rMid mid ((loadFramed r dst src mid hne).trans source)
                (loadOverwritten r dst mid) copied
            refine ⟨r', ?_, hdst, fun x hx => (hframe x hx).trans (loadFramed r dst x mid hx)⟩
            simp only [copyMemory, hidx, resolvedRead c r src si bs byte source hread,
              resolvedWrite c r dst i byte before mid target hwrite, hnext, Bind.bind, Except.bind]
            exact hrun

theorem bothMemoryPayloads (c : Context) (r : Runtime) (src first second : Nat)
    (bs : List Source.Byte) (bounded : bs.length ≤ 49150) (sane : ∀ b ∈ bs, b < 256)
    (srcFirst : src ≠ first) (srcSecond : src ≠ second) (distinct : first ≠ second)
    (input : r.loadMemory? src = some (.bytes bs))
    (firstAllocated : r.loadMemory? first = some (.bytes (List.replicate (bs.length/2) 0)))
    (secondAllocated : r.loadMemory? second = some (.bytes (List.replicate (bs.length-bs.length/2) 0))) :
    ∃ r₁ r₂,
      copyMemory c src first 0 (bs.length/2) 0 r = .ok r₁ ∧
      copyMemory c src second (bs.length/2) (bs.length-bs.length/2) 0 r₁ = .ok r₂ ∧
      r₂.loadMemory? first = some (.bytes (bs.take (bs.length/2))) ∧
      r₂.loadMemory? second = some (.bytes (bs.drop (bs.length/2))) ∧
      (∀ j, j ≠ first → j ≠ second → r₂.loadMemory? j = r.loadMemory? j) := by
  have upper : 49150 < R := by decide
  have fits : bs.length < R := by omega
  have firstCopy := copyFromAllocated bs 0 (bs.length/2) (by omega) fits sane
  have secondCopy := copyFromAllocated bs (bs.length/2) (bs.length-bs.length/2) (by omega) fits sane
  rw [show window bs 0 (bs.length/2) = bs.take (bs.length/2) by simp [window]] at firstCopy
  rw [show window bs (bs.length/2) (bs.length-bs.length/2) = bs.drop (bs.length/2) by
    simp only [window, ← List.length_drop, List.take_length]] at secondCopy
  obtain ⟨r₁, run₁, left, frame₁⟩ :=
    copyMemory_refines c src first 0 _ 0 r bs _ _ srcFirst input firstAllocated firstCopy
  obtain ⟨r₂, run₂, right, frame₂⟩ :=
    copyMemory_refines c src second _ _ 0 r₁ bs _ _ srcSecond
      ((frame₁ src srcFirst).trans input)
      ((frame₁ second distinct.symm).trans secondAllocated) secondCopy
  exact ⟨r₁, r₂, run₁, run₂, (frame₂ first distinct).trans left, right,
    fun j h₁ h₂ => (frame₂ j h₂).trans (frame₁ j h₁)⟩

/-- The allocated destinations get fresh, distinct cells from the pinned runtime. -/
theorem freshMemoryPayloads (c : Context) (r : Runtime) (src : Nat)
    (bs : List Source.Byte) (bounded : bs.length ≤ 49150) (sane : ∀ b ∈ bs, b < 256)
    (old : src < r.nextMemory)
    (input : r.loadMemory? src = some (.bytes bs)) :
    let k := bs.length / 2
    let m := bs.length - k
    let a := (r.allocMemory (.bytes (List.replicate k 0))).1
    let b := (a.allocMemory (.bytes (List.replicate m 0))).1
    ∃ r₁ r₂,
      copyMemory c src r.nextMemory 0 k 0 b = .ok r₁ ∧
      copyMemory c src (r.nextMemory+1) k m 0 r₁ = .ok r₂ ∧
      r₂.loadMemory? r.nextMemory = some (.bytes (bs.take k)) ∧
      r₂.loadMemory? (r.nextMemory+1) = some (.bytes (bs.drop k)) ∧
      ∀ j, j < r.nextMemory → r₂.loadMemory? j = r.loadMemory? j := by
  dsimp only
  let k := bs.length / 2
  let m := bs.length - k
  let z₁ := List.replicate k (0 : Source.Byte)
  let z₂ := List.replicate m (0 : Source.Byte)
  let a := (r.allocMemory (.bytes z₁)).1
  let b := (a.allocMemory (.bytes z₂)).1
  have aFrame (j : Nat) (hne : j ≠ r.nextMemory) :
      a.loadMemory? j = r.loadMemory? j := loadFramed r r.nextMemory j z₁ hne
  have bFrame (j : Nat) (hne : j ≠ r.nextMemory+1) :
      b.loadMemory? j = a.loadMemory? j := loadFramed a (r.nextMemory+1) j z₂ hne
  have first : b.loadMemory? r.nextMemory = some (.bytes z₁) :=
    (bFrame _ (by omega)).trans (loadOverwritten r _ z₁)
  have second : b.loadMemory? (r.nextMemory+1) = some (.bytes z₂) :=
    loadOverwritten a _ z₂
  have srcRead : b.loadMemory? src = some (.bytes bs) :=
    (bFrame _ (by omega)).trans ((aFrame _ (by omega)).trans input)
  obtain ⟨r₁, r₂, run₁, run₂, left, right, frame⟩ :=
    bothMemoryPayloads c b src r.nextMemory (r.nextMemory+1) bs bounded sane
      (by omega) (by omega) (by omega) srcRead first second
  refine ⟨r₁, r₂, run₁, run₂, left, right, ?_⟩
  intro j hj
  exact (frame j (by omega) (by omega)).trans
    ((bFrame _ (by omega)).trans (aFrame _ (by omega)))

theorem freshSingleton (c : Context) (r : Runtime) (src : Nat) (byte : Source.Byte)
    (sane : byte < 256) (old : src < r.nextMemory)
    (input : r.loadMemory? src = some (.bytes [byte])) :
    let a := (r.allocMemory (.bytes [])).1
    let b := (a.allocMemory (.bytes [0])).1
    ∃ r', copyMemory c src r.nextMemory 0 0 0 b = .ok b ∧
      copyMemory c src (r.nextMemory+1) 0 1 0 b = .ok r' ∧
      r'.loadMemory? r.nextMemory = some (.bytes []) ∧
      r'.loadMemory? (r.nextMemory+1) = some (.bytes [byte]) := by
  obtain ⟨mid, r', first, second, left, right, _⟩ :=
    freshMemoryPayloads c r src [byte] (by simp) (by simpa using sane) old input
  have zero : [byte].length / 2 = 0 := by simp
  rw [zero, copyMemory] at first
  have midEq := Except.ok.inj first
  subst mid
  exact ⟨r', rfl, by simpa [zero] using second, by simpa [zero] using left,
    by simpa [zero] using right⟩

end Inv43Copy
