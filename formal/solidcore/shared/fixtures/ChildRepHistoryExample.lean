import FactoryHistory

namespace ChildRepHistoryExample

open Inv39 (balance setBalance move)
open Inv39.Current
open Inv39.FactoryHistory (Factory Child History Entry firstSplit)

def factory : Factory := ⟨10, 4, 5, by decide, by decide, by decide⟩
private def minted : Child := ⟨factory.installation 200, ⟨200, 162, setBalance 1 162 []⟩⟩
private def firstMove : Child :=
  { minted with token := ⟨200, 162, move 1 2 81 minted.token.balances⟩ }
private def secondMove : Child :=
  { firstMove with token := ⟨200, 162, move 1 3 50 firstMove.token.balances⟩ }
def burned : Child :=
  { secondMove with token := ⟨199, 161, setBalance 1 30 secondMove.token.balances⟩ }

def entries : List Entry :=
  [.install .splitIteration (factory.installation 200), .invoke 5 10 .mint 162,
    .invoke 5 1 .transfer 81, .invoke 5 1 .transfer 50, .invoke 5 10 .burn 1]

theorem committedPrefix : History factory none entries (some burned) := by
  have start : History factory none (entries.take 2) (some minted) :=
    firstSplit (by decide : 200 < wordLimit) (.mint (a := 1) (by decide) (by decide))
  refine start.append (.cons (next := some firstMove) ?_
    (.cons (next := some secondMove) ?_ (.cons ?_ .nil)))
  · exact .invoke (.transfer .transfer (.inl rfl)) (by simp)
      (.transfer (from_ := 1) (to := 2) (.inl rfl) (by decide) (by decide) (by decide))
  · exact .invoke (.transfer .transfer (.inl rfl)) (by simp)
      (.transfer (from_ := 1) (to := 3) (.inl rfl) (by decide) (by decide) (by decide))
  · exact .invoke (.burn .burnRep) (fun _ => rfl) (.burn (a := 1) (by decide) (by decide) (by decide))

end ChildRepHistoryExample
