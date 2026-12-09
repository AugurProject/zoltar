import Inv43.Prefix
import Inv43.WhileFrame

open SolidCore.Solidity SolidCore.Solidity.Source Inv43Iteration
open Inv43Prefix (loopRuntime secondRuntime projectedStore)

namespace Inv43StoreLoad

def sufficientFuel (n : Nat) : Nat := n - n / 2 + 6

private theorem bindPure {α β : Type} (x : α) (k : α → SolI β) :
    (pure x >>= k) = k x := rfl

private theorem evalCons (fuel : Nat) (t : FunctionTable) (c : Context) (r : Runtime)
    (s : Source.Stmt) (rest : List Source.Stmt) :
    Source.Stmt.evalList fuel t c r (s :: rest) = (do
      match ← s.eval fuel t c r with
      | .normal q => Source.Stmt.evalList fuel t c q rest
      | result => pure result) := by
  rw [Source.Stmt.evalList]
  rfl

private theorem evalNil (fuel : Nat) (t : FunctionTable) (c : Context) (r : Runtime) :
    Source.Stmt.evalList fuel t c r [] = pure (.normal r) := by
  rw [Source.Stmt.evalList]

private theorem rawRef (r : Runtime) (name : String) (id : Nat)
    (h : r.lookupMemoryRef? name = some id) :
    r.lookupLocal? name = some (.memoryRef id) := by
  unfold Runtime.lookupMemoryRef? at h
  split at h <;> simp_all

private theorem popCounterLocals (final r : Runtime) (i : Nat)
    (h : final.locals = (atCounter r i).locals) :
    final.popScope.locals = r.locals := by
  change final.locals.drop 1 = _
  rw [h]
  rfl

private theorem lookupViaLocals (r q : Runtime) (h : r.locals = q.locals) (name : String) :
    r.lookupLocal? name = q.lookupLocal? name := by
  simp only [Runtime.lookupLocal?, h]

private theorem countLookup (r : Runtime) (name : String) (i : Nat) (h : counter ≠ name) :
    (atCounter r i).lookupLocal? name = r.lookupLocal? name := by
  simp [atCounter, Runtime.lookupLocal?, LocalEnv.lookup?, Frame.lookup?, h]

private theorem zeroDecl (f : Nat) (t : FunctionTable) (c : Context) (r : Runtime) :
    Inv43Prefix.indexDecl.eval (f+1) t c r.pushScope = pure (.normal (atCounter r 0)) := by
  rw [Inv43Prefix.indexDecl, Source.Stmt.eval]
  rfl

private theorem copyWithFrame (f : Nat) (t : FunctionTable) (c : Context) (r : Runtime)
    (src : Nat) (bs : List Source.Byte) (bounded : bs.length ≤ 49150)
    (bytes : ∀ b ∈ bs, b < 256)
    (old : src < r.nextMemory)
    (hs : r.lookupLocal? "creationCode" = some (.memoryRef src))
    (hm : r.loadMemory? src = some (.bytes bs))
    (enough : bs.length - bs.length / 2 + 3 ≤ f + 1) :
    ∃ exit : Runtime,
      Inv43Prefix.copyBlock.eval (f+3) t c (secondRuntime r bs.length) = pure (.normal exit) ∧
      exit.locals = (secondRuntime r bs.length).locals ∧
      exit.loadMemory? r.nextMemory = some (.bytes (bs.take (bs.length / 2))) ∧
      exit.loadMemory? (r.nextMemory+1) = some (.bytes (bs.drop (bs.length / 2))) ∧
      exit.loadMemory? src = some (.bytes bs) := by
  let n := bs.length
  let h := n / 2
  let k := n - h
  let a := r.nextMemory
  let b := a + 1
  let p := (secondRuntime r n).pushScope
  let q := atCounter p 0
  let z₁ : List Source.Byte := List.replicate h 0
  let z₂ : List Source.Byte := List.replicate k 0
  have zh : z₁.length = h := List.length_replicate
  have zk : z₂.length = k := List.length_replicate
  obtain ⟨sa, sb, ab, ss, aa, bb, hh, _, sm, am, bm⟩ :=
    Inv43Prefix.loopLocals r src bs old hs hm
  change q.lookupMemoryRef? "creationCode" = some src at ss
  change q.lookupMemoryRef? "first" = some a at aa
  change q.lookupMemoryRef? "second" = some b at bb
  change q.lookupLocal? "firstLength" = some (.word h) at hh
  change q.loadMemory? src = some (.bytes bs) at sm
  change q.loadMemory? a = some (.bytes z₁) at am
  change q.loadMemory? b = some (.bytes z₂) at bm
  have ambientLookup (name : String) (other : counter ≠ name) :
      p.lookupLocal? name = q.lookupLocal? name := (countLookup p name 0 other).symm
  have ps := (ambientLookup "creationCode" (by decide)).trans (rawRef q _ src ss)
  have pa := (ambientLookup "first" (by decide)).trans (rawRef q _ a aa)
  have pb := (ambientLookup "second" (by decide)).trans (rawRef q _ b bb)
  have ph := (ambientLookup "firstLength" (by decide)).trans hh
  have modulus : 49150 < R := by decide
  change n ≤ 49150 at bounded
  have nhk : h + k = n := by dsimp [h,k]; omega
  have hk : h ≤ k := by dsimp [h,k]; omega
  have fits : n < R := by omega
  have zbytes (size : Nat) : ∀ v ∈ List.replicate size (0 : Source.Byte), v < 256 := by
    intro v hv
    rw [List.eq_of_mem_replicate hv]
    decide
  have range₁ : ∀ j, j < z₁.length → Side.first.offset h + j < bs.length := by
    change ∀ j, j < z₁.length → 0 + j < n
    intro j hj
    omega
  have range₂ : ∀ j, j < z₂.length → Side.second.offset h + j < bs.length := by
    change ∀ j, j < z₂.length → h + j < n
    intro j hj
    omega
  change k + 3 ≤ f + 1 at enough
  let e₁ := f + 1 - (h+3)
  let e₂ := f + 1 - (k+3)
  have fuel₁ : z₁.length + e₁ + 3 = f+1 := by dsimp [e₁]; omega
  have fuel₂ : z₂.length + e₂ + 3 = f+1 := by dsimp [e₂]; omega
  obtain ⟨x, ev₁, _, _, loc₁, load₁, frame₁, _⟩ :=
    Inv43WhileFrame.generatedLoopCopy .first e₁ t c p src a h bs z₁ sa fits
      (by omega) range₁ bytes (zbytes h) ps pa ph sm am
  rw [exactGeneratedLoops, fuel₁] at ev₁
  change Inv43Prefix.firstWhile.eval (f+1) t c (loopRuntime r bs.length) = pure (.normal x) at ev₁
  let middle := x.popScope
  have ml := popCounterLocals x p _ loc₁
  have middleLookup := lookupViaLocals middle p ml
  have ms : middle.loadMemory? src = some (.bytes bs) := (frame₁ src sa).trans sm
  have mb : middle.loadMemory? b = some (.bytes z₂) := (frame₁ b ab.symm).trans bm
  obtain ⟨y, ev₂, _, _, loc₂, load₂, frame₂, _⟩ :=
    Inv43WhileFrame.generatedLoopCopy .second e₂ t c middle src b h bs z₂ sb fits
      (by omega) range₂ bytes (zbytes k) ((middleLookup _).trans ps)
      ((middleLookup _).trans pb) ((middleLookup _).trans ph) ms mb
  rw [exactGeneratedLoops, fuel₂] at ev₂
  change (Inv43Prefix.loopWhile "second"
    (Inv43Prefix.clean (Inv43Prefix.clean (.binary .add Inv43Prefix.half
      (Inv43Prefix.clean Inv43Prefix.ix))))).eval (f+1) t c (atCounter x.popScope 0) = pure (.normal y) at ev₂
  have second : Inv43Prefix.secondLoop.eval (f+2) t c x.popScope = pure (.normal y.popScope) := by
    rw [Inv43Prefix.secondLoop, Source.Stmt.eval]
    simp only [evalCons, zeroDecl, bindPure, ev₂, evalNil, Result.mapRuntime]
  let exit := y.popScope.popScope
  have exitLocals : exit.locals = (secondRuntime r n).locals := by
    change y.popScope.locals.drop 1 = _
    rw [popCounterLocals y middle _ loc₂]
    exact congrArg (fun locals => locals.drop 1) ml
  have firstBlock : (Source.Stmt.block [Inv43Prefix.indexDecl, Inv43Prefix.firstWhile]).eval
      (f+2) t c p = pure (.normal x.popScope) := by
    have firstWhile : Inv43Prefix.firstWhile.eval (f+1) t c (atCounter p 0) =
        pure (.normal x) := ev₁
    rw [Source.Stmt.eval]
    simp only [evalCons, zeroDecl, bindPure, firstWhile, evalNil, Result.mapRuntime]
  refine ⟨exit, ?_, exitLocals, ?_, ?_, ?_⟩
  · rw [Inv43Prefix.copyBlock, Source.Stmt.eval]
    change (do
      let result ← Source.Stmt.evalList (f+2) t c p
        [.block [Inv43Prefix.indexDecl, Inv43Prefix.firstWhile], Inv43Prefix.secondLoop]
      pure (result.mapRuntime Runtime.popScope)) = _
    simp only [evalCons, firstBlock, bindPure, second, evalNil, Result.mapRuntime, exit]
  · change y.loadMemory? a = _
    -- `popScope` only drops a local scope, so `middle` reads the same memory as `x`.
    have load₁' : middle.loadMemory? a = x.loadMemory? a := rfl
    exact (frame₂ a ab).trans (load₁'.trans (by simpa only [Side.offset, List.drop_zero, zh, h, n] using load₁))
  · change y.loadMemory? b = some (.bytes (bs.drop h))
    have cover : (bs.drop h).length ≤ k := by simp [k, n]
    simpa only [Side.offset, zk, List.take_of_length_le cover] using load₂
  · exact (frame₂ src sb).trans ms

theorem prefixWithFrame (fuel : Nat) (t : FunctionTable) (c : Context) (r : Runtime)
    (src : Nat) (bs : List Source.Byte) (positive : 0 < bs.length) (bounded : bs.length ≤ 49150)
    (bytes : ∀ b ∈ bs, b < 256)
    (old : src < r.nextMemory)
    (hs : r.lookupLocal? "creationCode" = some (.memoryRef src))
    (hm : r.loadMemory? src = some (.bytes bs))
    (allowed : ∀ limit, c.memoryAllocationLimit? = some limit → bs.length - bs.length / 2 ≤ limit)
    (enough : sufficientFuel bs.length ≤ fuel + 1) :
    ∃ exit : Runtime,
      (Source.Stmt.evalList fuel t c r (Inv43Prefix.storeBody.take 5)) = pure (.normal exit) ∧
      exit.locals = (secondRuntime r bs.length).locals ∧
      exit.loadMemory? r.nextMemory = some (.bytes (bs.take (bs.length / 2))) ∧
      exit.loadMemory? (r.nextMemory+1) = some (.bytes (bs.drop (bs.length / 2))) ∧
      exit.loadMemory? src = some (.bytes bs) := by
  unfold sufficientFuel at enough
  let f := fuel - 3
  have hf : f + 3 = fuel := by dsimp [f]; omega
  have loopFuel : bs.length - bs.length / 2 + 3 ≤ f + 1 := by dsimp [f]; omega
  have g := Inv43Prefix.guardRuns (f+2) t c r src bs positive bounded hs hm
  obtain ⟨h, a, b⟩ :=
    Inv43Prefix.allocationRuns (f+2) t c r src bs bounded old hs hm allowed
  obtain ⟨exit, copy, frame, first, second, source⟩ :=
    copyWithFrame f t c r src bs bounded bytes old hs hm loopFuel
  refine ⟨exit, ?_, frame, first, second, source⟩
  rw [← hf]
  change Source.Stmt.evalList (f+3) t c r
    [Inv43Prefix.guard, Inv43Prefix.halfDecl, Inv43Prefix.firstDecl,
      Inv43Prefix.secondDecl, Inv43Prefix.copyBlock] = _
  simp only [evalCons, g, bindPure, h, a, b, copy, evalNil]

end Inv43StoreLoad
