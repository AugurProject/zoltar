import Inv08MainFundingBindings
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainFunding
open MainExpiry MainPreview

theorem runSteps (n : Nat) (c : Context) (r : Runtime) (kind amount : Nat) (previous : Record)
    (fields : c.storageFields=model.core.context.storageFields) (inside : kind<2)
    (current : clockWord c=throughAt r.state) (h : Ready r.state kind amount previous) :
    Stmt.eval (n+58) model.core.table c (root r kind amount) (block steps).value=
      pure (.normal (root (post r kind amount previous) kind amount)) := by
  let t := model.core.table
  let b := base kind
  let tm := endTime r.state kind
  have A := aliasEval (n+56) t c (unaliased r kind amount) kind fields inside rfl
  have T := timeOK (n+56) c (start r kind amount) fields current
  have E := endOK (n+56) c (start r kind amount) b fields rfl h.endFit
  have N := amountOK (n+56) c (start r kind amount) amount h.amountWord h.nonzero rfl
  have O := outstandingRuns (n+56) t c (start r kind amount) b amount rfl rfl h.sumWord
  change Stmt.eval (n+57) t c (start r kind amount) outstanding.value=pure (.normal (funded r kind amount)) at O
  have cap : MainRelease.outstandingAt (funded r kind amount).state b<2^128 := by
    change MainRelease.outstandingAt (outstandingState r.state b amount) b<2^128
    rw [outstandingAfterOutstanding r.state b amount h.sumWord]
    exact h.cap
  have B := budgetOK (n+56) c (funded r kind amount) b rfl cap
  have endEq : throughAt (funded r kind amount).state+durationAt (funded r kind amount).state b=tm := by
    change throughAt (outstandingState r.state (base kind) amount)+
      durationAt (outstandingState r.state (base kind) amount) (base kind)=tm
    rw [throughAfterOutstanding r.state kind amount inside,durationAfterOutstanding]
    rfl
  have endFit : throughAt (funded r kind amount).state+durationAt (funded r kind amount).state b<2^48 := by
    rw [endEq]
    exact h.endFit
  have D := endingRuns (n+56) t c (funded r kind amount) b fields rfl endFit
  rw [endEq] at D
  change Stmt.eval (n+57) t c (funded r kind amount) ending.value=pure (.normal (atEnd r kind amount)) at D
  have M := previousSetupRecord (n+56) c (atEnd r kind amount) b previous rfl h.seen
  change Stmt.eval (n+57) t c (atEnd r kind amount) MainFunding.previous.value=
    pure (.normal (withPrevious r kind amount previous)) at M
  have mem : Snapshot (withPrevious r kind amount previous) previous := snapRead (atEnd r kind amount) previous
  have previousFit : previous.ending<2^48 := by
    have bound := MainExpiry.endFits (outstandingState r.state b amount) b
      (latestAt (outstandingState r.state b amount) b)
    change (priorRecord (outstandingState r.state b amount) b
      (latestAt (outstandingState r.state b amount) b)).ending<2^48 at bound
    rw [h.seen] at bound
    exact bound
  have C := appendRuns (n+55) c (withPrevious r kind amount previous) b tm previous rfl mem previousFit h.endFit rfl h.nextFit
  change Stmt.eval (n+57) t c (withPrevious r kind amount previous) appendId.value=
    pure (.normal (counted r kind amount previous)) at C
  have memCounted : Snapshot (counted r kind amount previous) previous :=
    mem.withState (countedState r.state kind amount previous)
  have S := storeTuple (n+56) t c (counted r kind amount previous) b amount tm previous rfl memCounted rfl rfl
    h.endFit h.rateFit h.weightFit
  change Stmt.eval (n+57) t c (counted r kind amount previous) store.value=
    pure (.normal (written r kind amount previous)) at S
  have W := cursorRuns (n+56) t c (written r kind amount previous) b amount fields rfl rfl h.amountWord h.cursorFit
  change Stmt.eval (n+57) t c (written r kind amount previous) cursor.value=
    pure (.normal (finished r kind amount previous)) at W
  have nilStep : Stmt.evalList (n+57) t c (finished r kind amount previous) []=
      pure (.normal (finished r kind amount previous)) := by rw [Stmt.evalList]
  have sequence : Stmt.evalList (n+57) t c (unaliased r kind amount)
      (steps.map (fun (p : Inv32Shapes.Pattern Source.Stmt) => p.value))=pure (.normal (finished r kind amount previous)) :=
    (Inv32FloorStart.seqStep _ _ _ _ _ _ _ A).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ T).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ E).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ N).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ O).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ B).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ D).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ M).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ C).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ S).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] W).trans nilStep))))))))))
  have bodyRun := Inv32Hoist.block (n+57) t c (root r kind amount) (finished r kind amount previous) _ sequence
  exact bodyRun.trans (congrArg (fun rt => (pure (.normal rt) : SolI Result)) (finishedPop r kind amount previous))

end Inv08.MainFunding
