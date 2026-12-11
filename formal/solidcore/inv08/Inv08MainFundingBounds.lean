import Inv08MainHistoryProved
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory

/-- Funding widths follow from the reachable current history, including reused budgets. -/
theorem fundingBounds (trace : Current.Reachable p history paid)
    (endFit : p.through+p.duration<2^48) (positive : 0<amount)
    (cap : p.outstanding+amount<2^128) :
    Current.nextId p<2^48 ∧ (p.records p.last).rate+amount<R ∧
      (p.records p.last).weight+amount*(p.through+p.duration)<R ∧
      p.cursor+amount*p.through<R := by
  have postTrace := Current.Reachable.fund trace (wallTime:=p.through) rfl endFit positive cap
  have post := Current.reachable_represents postTrace
  have rate := Current.lifetimeRateFits postTrace
  have time := (Current.reachable_widths trace).1
  have last : (Current.addStream p amount).last=Current.nextId p := rfl
  have record : (Current.addStream p amount).records (Current.nextId p)=
      ⟨p.through+p.duration,(p.records p.last).rate+amount,
        (p.records p.last).weight+amount*(p.through+p.duration)⟩ := by
    simp only [Current.addStream,ite_true]
  have allRate := post.rate _ le_rfl
  rw [Current.fullPrefix post,last,record] at allRate
  have rateFit : (p.records p.last).rate+amount<2^176 := allRate.trans_lt rate
  have weight := post.weight _ le_rfl
  rw [Current.fullPrefix post,last,record] at weight
  have endBound : ∀ f ∈ Current.streams (history++[⟨Current.nextId p,⟨p.through,amount⟩⟩]),
      f.fundedAt+p.duration≤p.through+p.duration := by
    intro f included
    obtain ⟨entry,member,rfl⟩ := List.mem_map.mp included
    exact Nat.add_le_add_right (post.entry entry member).2.2.1 _
  have weightedBound (xs : List Stream)
      (bound : ∀ f∈xs,f.fundedAt+p.duration≤p.through+p.duration) :
      weightedEnds p.duration xs≤totalRate xs*(p.through+p.duration) := by
    induction xs with
    | nil => simp only [weightedEnds,totalRate,List.map_nil,List.sum_nil,Nat.zero_mul];exact le_rfl
    | cons f fs ih =>
      change f.budget*(f.fundedAt+p.duration)+weightedEnds p.duration fs≤
        (f.budget+totalRate fs)*(p.through+p.duration)
      rw [Nat.add_mul]
      exact Nat.add_le_add (Nat.mul_le_mul_left _ (bound f (by simp)))
        (ih (fun g member => bound g (by simp [member])))
  have weightBound := (weightedBound _ endBound).trans_lt
    (lt_of_le_of_lt (Nat.mul_le_mul_left _ endFit.le)
      (Nat.mul_lt_mul_of_pos_right rate (by decide : 0<2^48)))
  have cursorBound := (Current.checkedReleaseBounds postTrace (t:=p.through) le_rfl time).2.1.trans_lt
    (Current.checkedReleaseBounds postTrace (t:=p.through) le_rfl time).2.2.2.2
  refine ⟨post.lastFit,lt_trans rateFit (by decide),?_,?_⟩
  · exact lt_trans (weight.trans_lt weightBound) (by decide : 2^176*2^48<R)
  · exact lt_trans cursorBound (by decide : 2^224<R)

end Inv08.MainHistory
