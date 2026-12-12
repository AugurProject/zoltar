import Uni03GenesisRollback
open SolidCore.Solidity.Source Inv32Division
namespace Uni03.Genesis

def entry (s : State) (amount : Nat) : Runtime := {state:=s,locals:=[[ ("amountAttoRep",.word amount) ]]}
inductive NormalStep (s : State) (amount : Nat) : State → Prop where
  | run (c : Context) (fuel : Nat) (post : Runtime)
      (fields : c.storageFields=model.core.context.storageFields) (checked : c.checked=true) (A : amount<R)
      (execution : Stmt.eval (fuel+3) model.core.table c (entry s amount) after=pure (.normal post)) : NormalStep s amount post.state
inductive RejectedStep (s : State) (amount : Nat) : State → Prop where
  | run (c : Context) (fuel : Nat) (post : Runtime) (err : RevertData)
      (fields : c.storageFields=model.core.context.storageFields) (checked : c.checked=true) (A : amount<R)
      (execution : Stmt.eval (fuel+3) model.core.table c (entry s amount) after=pure (.reverted post err)) : RejectedStep s amount post.state
inductive History (initial : State) : State → List Nat → Prop where
  | nil : History initial initial []
  | next {s t : State} {amounts : List Nat} {amount : Nat}
      (before : History initial s amounts) (step : NormalStep s amount t) : History initial t (amounts++[amount])
  | reject {s t : State} {amounts : List Nat} {amount : Nat}
      (before : History initial s amounts) (step : RejectedStep s amount t) : History initial t amounts

structure Facts (initial s : State) (amounts : List Nat) (time : Nat) : Prop where
  frozenWord : s.loadSlot 2<R
  burnedWord : s.loadSlot 6<R
  clock : wordBitRange 0 256 (s.loadSlot (Uni02.universeSlot 0))=time
  frozenExact : s.loadSlot 2=(if time=0 then initial.loadSlot 2 else initial.loadSlot 2-amounts.sum)
  burnedExact : s.loadSlot 6=(if time=0 then initial.loadSlot 6+amounts.sum else initial.loadSlot 6)
  bound : if time=0 then initial.loadSlot 6+amounts.sum<R else amounts.sum≤initial.loadSlot 2

theorem historyPrefix {initial s : State} {amounts : List Nat} (H : History initial s amounts) (time : Nat)
    (F : initial.loadSlot 2<R) (B : initial.loadSlot 6<R)
    (clock : wordBitRange 0 256 (initial.loadSlot (Uni02.universeSlot 0))=time) : Facts initial s amounts time := by
  induction H with
  | nil =>
    refine ⟨F,B,clock,?_,?_,?_⟩
    · simp
    · simp
    · split
      · simpa using B
      · simp
  | @next s t amounts amount before step ih =>
    cases step with
    | run c fuel post fields checked A execution =>
      obtain ⟨budget,same⟩ := successful fuel c (entry s amount) post time amount fields checked ih.clock rfl
        ih.frozenWord ih.burnedWord A execution
      have state : post.state=postState s time amount := congrArg Runtime.state same
      rw [state]
      obtain ⟨frozenRead,burnedRead⟩ := countersAfter s time amount ih.frozenWord budget
      obtain ⟨ff,bf⟩ := wordsAfter s time amount ih.frozenWord ih.burnedWord budget
      have frozenExact : (postState s time amount).loadSlot 2=
          (if time=0 then initial.loadSlot 2 else initial.loadSlot 2-(amounts++[amount]).sum) := by
        by_cases zero : time=0
        · rw [frozenRead,ite_eq_left zero]
          simpa only [ite_eq_left zero] using ih.frozenExact
        · rw [frozenRead,ite_eq_right zero,ih.frozenExact,ite_eq_right zero]
          simp [List.sum_append,Nat.sub_sub,zero]
      have burnedExact : (postState s time amount).loadSlot 6=
          (if time=0 then initial.loadSlot 6+(amounts++[amount]).sum else initial.loadSlot 6) := by
        by_cases zero : time=0
        · rw [burnedRead,ite_eq_left zero,ih.burnedExact,ite_eq_left zero]
          simp [List.sum_append,Nat.add_assoc,zero]
        · rw [burnedRead,ite_eq_right zero]
          simpa only [ite_eq_right zero] using ih.burnedExact
      refine ⟨ff,bf,?_,frozenExact,burnedExact,?_⟩
      · rw [clockAfter]
        exact ih.clock
      · by_cases zero : time=0
        · rw [ite_eq_left zero]
          rwa [burnedExact,ite_eq_left zero] at bf
        · rw [ite_eq_right zero]
          have oldBound : amounts.sum≤initial.loadSlot 2 := by simpa only [ite_eq_right zero] using ih.bound
          have enough := ((acceptedGuards s time amount).mp budget).2 zero
          rw [ih.frozenExact,ite_eq_right zero] at enough
          simp only [List.sum_append,List.sum_singleton]
          omega
  | @reject s t amounts amount before step ih =>
    cases step with
    | run c fuel post err fields checked A execution =>
      obtain ⟨same,_⟩ := reverted fuel c (entry s amount) post time amount err fields checked ih.clock rfl
        ih.frozenWord ih.burnedWord A execution
      have state : post.state=s := congrArg Runtime.state same
      simpa only [state] using ih

#print axioms historyPrefix
end Uni03.Genesis
