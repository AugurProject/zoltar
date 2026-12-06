import SolidCore.Solidity.Checked
import Lean.Meta.Tactic.Unfold
open SolidCore.Solidity.Source

namespace Inv48.AbiPointers

-- PR3 decodes external calldata through two private SolidCore helpers; these name them.
open Lean Elab Term in
elab "abiAttach%" : term => return mkConst (Name.mkNum `_private.SolidCore.Solidity.ABI 0 ++
  `SolidCore.Solidity.Source.ABI.attachCalldataPointers)
open Lean Elab Term in
elab "abiDecodeWithPointers%" : term => return mkConst (Name.mkNum `_private.SolidCore.Solidity.ABI 0 ++
  `SolidCore.Solidity.Source.ABI.decodeCallArgsWithPointers?)
open Lean Elab Tactic Meta in
elab "unfold_abi_private" : tactic => do
  let scope := Name.mkNum `_private.SolidCore.Solidity.ABI 0
  for helper in [`SolidCore.Solidity.Source.ABI.attachCalldataPointers,
      `SolidCore.Solidity.Source.ABI.decodeCallArgsWithPointers?] do
    try liftMetaTactic1 fun goal => return some (← unfoldTarget goal (scope ++ helper)) catch _ => pure ()


/-- A parameter type that never receives a calldata pointer. -/
def plain : Ty → Bool
  | .tuple _ | .fixedArray .. | .dynamicArray _ => false
  | _ => true

/-- Every parameter is plain and has a fixed ABI head size. -/
def plainParams (f : FunctionDef) : Bool :=
  f.params.all fun p => plain p.ty && p.ty.abiHeadWords?.isSome

theorem plainOf {f : FunctionDef} (h : plainParams f = true) :
    ∀ p ∈ f.params, plain p.ty = true ∧ p.ty.abiHeadWords?.isSome := by
  intro p mem
  simpa [Bool.and_eq_true] using List.all_eq_true.mp h p mem

theorem attach (d : ABI.Bytes) (i : Nat) (l : List (Ty × AbiCleanup × Value))
    (h : ∀ x ∈ l, plain x.1 = true ∧ x.1.abiHeadWords?.isSome) :
    abiAttach% d i l = .ok (l.map (·.2.2)) := by
  induction l generalizing i with
  | nil => unfold_abi_private; rfl
  | cons x rest ih =>
    obtain ⟨ty, cl, v⟩ := x
    obtain ⟨p, w⟩ := h _ List.mem_cons_self
    obtain ⟨k, hk⟩ := Option.isSome_iff_exists.mp w
    dsimp only at p hk
    have tail := ih (i + k) (fun x m => h x (List.mem_cons_of_mem _ m))
    unfold_abi_private
    cases ty <;> simp only [plain, Bool.false_eq_true] at p <;>
      simp [hk, ABI.abiArgOpt, tail, Bind.bind, Except.bind, pure, Except.pure]

theorem lazyLength : ∀ (cls : List AbiCleanup) (vs out : List Value),
    AbiCleanups.lazyParamValues cls vs = some out → out.length = cls.length
  | [], [], out, h => by simp [AbiCleanups.lazyParamValues] at h; subst h; rfl
  | [], _ :: _, _, h => by simp [AbiCleanups.lazyParamValues] at h
  | _ :: _, [], _, h => by simp [AbiCleanups.lazyParamValues] at h
  | c :: cs, v :: vs, out, h => by
    simp only [AbiCleanups.lazyParamValues, Option.bind_eq_bind, Option.bind_eq_some_iff,
      Option.some.injEq] at h
    obtain ⟨x, _, ys, hys, rfl⟩ := h
    simp [lazyLength cs vs ys hys]

theorem zipLast {α β γ : Type} : ∀ (as : List α) (bs : List β) (cs : List γ),
    as.length = cs.length → bs.length = cs.length → (as.zip (bs.zip cs)).map (·.2.2) = cs
  | [], [], [], _, _ => rfl
  | _ :: as, _ :: bs, _ :: cs, ha, hb => by
    simp only [List.zip_cons_cons, List.map_cons, List.cons.injEq, true_and]
    exact zipLast as bs cs (by simpa using ha) (by simpa using hb)
  | [], _, _ :: _, ha, _ | _ :: _, _, [], ha, _ => by simp at ha
  | _ :: _, [], _ :: _, _, hb | [], _ :: _, [], _, hb => by simp at hb

/-- With only plain parameters, PR3's pointer-attaching decoder returns the decoded arguments. -/
theorem decode (f : FunctionDef) (d : ABI.Bytes) (args : List Value)
    (decoded : ABI.decodeFunctionArgs? f d = .ok args)
    (scalar : ∀ p ∈ f.params, plain p.ty = true ∧ p.ty.abiHeadWords?.isSome) :
    abiDecodeWithPointers% f d = .ok args := by
  unfold_abi_private
  rw [decoded]
  simp only [Bind.bind, Except.bind]
  split
  · rename_i same
    have lengths : f.paramAbiCleanups.length = f.params.length := by simpa using same
    have count : args.length = f.paramAbiCleanups.length := by
      by_cases cleanups : f.paramAbiCleanups = []
      · have none : f.params = [] := List.length_eq_zero_iff.mp (by rw [← lengths, cleanups]; rfl)
        unfold ABI.decodeFunctionArgs? at decoded
        simp [none, cleanups, ABI.decodeArgsWith?, ABI.decodeArgsAux?, ABI.Ty.listAbiHeadWords?,
          ABI.abiArgOpt, Bind.bind, Except.bind, pure, Except.pure] at decoded
        subst decoded
        simp [cleanups]
      · unfold ABI.decodeFunctionArgs? at decoded
        simp only [Bind.bind, Except.bind] at decoded
        split at decoded
        · cases decoded
        · rename_i values _
          simp only [List.isEmpty_iff, cleanups, ite_false] at decoded
          unfold ABI.abiArgOpt at decoded
          split at decoded
          · cases decoded; exact lazyLength _ _ _ (by assumption)
          · cases decoded
    rw [attach d 0 _ (fun x m => by
      obtain ⟨ty, rest⟩ := x
      have := (List.of_mem_zip m).1
      obtain ⟨p, mp, rfl⟩ := List.mem_map.mp this
      exact scalar p mp)]
    congr 1
    exact zipLast _ _ _ (by simp [lengths, count]) (by simp [count])
  · rfl

#print axioms decode

end Inv48.AbiPointers
