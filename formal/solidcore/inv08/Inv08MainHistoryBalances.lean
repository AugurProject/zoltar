import Inv08MainHistoryProved
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory

theorem runDuration (p : Current.State) (times : List Nat) : (Current.run p times).1.duration=p.duration := by
  induction times generalizing p with
  | nil => rfl
  | cons t ts ih =>
    rw [Current.run,ih]
    unfold Current.checkpoint
    split <;> rfl

theorem runBalances (trace : Current.Reachable p history paid)
    (first : Current.Schedule p.through a stop) (second : Current.Schedule p.through b stop) :
    (Current.run p a).1.outstanding=(Current.run p b).1.outstanding ∧
      (Current.run p a).1.cursor=(Current.run p b).1.cursor := by
  have math := Current.reachable_represents trace
  have ma := (Current.run_represents first math rfl).1
  have mb := (Current.run_represents second math rfl).1
  have same := Current.subdivisionsAgree trace first second
  have oa := ma.outstanding
  have ob := mb.outstanding
  rw [same] at oa
  refine ⟨by omega,?_⟩
  exact ma.cursor.trans (by rw [same,runDuration p a,←runDuration p b];exact mb.cursor.symm)

theorem SelectorHistory.balances (a : SelectorHistory n state first finalA amountA)
    (b : SelectorHistory m state second finalB amountB) (h : PairRep state p) (sep : Separated p)
    (trace : Current.PairReachable p hp pp hr pr)
    (sa : Current.Schedule p.through first stop) (sb : Current.Schedule p.through second stop) :
    MainRelease.outstandingAt finalA 1=MainRelease.outstandingAt finalB 1 ∧
    MainRelease.outstandingAt finalA 5=MainRelease.outstandingAt finalB 5 ∧
    MainPreview.cursorAt finalA 1=MainPreview.cursorAt finalB 1 ∧
    MainPreview.cursorAt finalA 5=MainPreview.cursorAt finalB 5 := by
  obtain ⟨purchase,resolution,clock⟩ := Current.pair_components trace
  have rSa : Current.Schedule p.resolution.through first stop := by rw [clock];exact sa
  have rSb : Current.Schedule p.resolution.through second stop := by rw [clock];exact sb
  have pb := runBalances purchase sa sb
  have rb := runBalances resolution rSa rSb
  have pa := (a.refines h sep trace).1
  have qa := (b.refines h sep trace).1
  rw [Current.pair_run clock] at pa qa
  exact ⟨pa.purchase.outstanding.trans (pb.1.trans qa.purchase.outstanding.symm),
    pa.resolution.outstanding.trans (rb.1.trans qa.resolution.outstanding.symm),
    pa.purchase.cursor.trans (pb.2.trans qa.purchase.cursor.symm),
    pa.resolution.cursor.trans (rb.2.trans qa.resolution.cursor.symm)⟩

end Inv08.MainHistory
