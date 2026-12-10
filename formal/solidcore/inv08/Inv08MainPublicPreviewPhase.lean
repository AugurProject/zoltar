import Inv08MainPublicPreviewFrames
open SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainPublicPreview
open MainExpiry MainPreview

set_option maxHeartbeats 1200000 in
theorem phaseExec (n : Nat) (c : Context) (r : Runtime) (tm : Nat) (second : Bool)
    (fields : c.storageFields=model.core.context.storageFields) (h : Ready r.state tm) :
    let amount := phaseAmount r tm second
    let id := phaseId r tm second
    Stmt.evalList (n+65) model.core.table c (begin r tm second) ((phase (name second) (index second)).map (·.value))=
      pure (.normal (results (begin r tm second) second tm amount amount id)) := by
  let t := model.core.table
  let start := begin r tm second
  let amount := phaseAmount r tm second
  let id := phaseId r tm second
  let pre := results start second tm 0 0 0
  let after := results start second tm 0 amount id
  let final := results start second tm amount amount id
  have domain : index second<2 := by cases second <;> decide
  have Z := Inv32FloorStart.zero (n+64) t c start (name second)
  have B := aliasEval (n+64) t c (named start second 0) (index second) fields domain
  rw [slot] at B
  have hk := readyAt h second
  have clock : (referenced start second 0).lookupLocal? "until"=some (.word tm) := by cases second <;> rfl
  have A := Inv32Hoist.declEval (n+64) t c (referenced start second 0) a1 .uint256 _ tm
    (MainExpiry.local48 c _ "until" tm hk.time clock _ (Nat.le_succ _)) (by rfl)
  have Z0 := Inv32FloorStart.zero (n+64) t c (timed start second tm 0) p0
  have Z1 := Inv32FloorStart.zero (n+64) t c (ret0 start second tm 0 0) p1
  have state : pre.state=r.state := by cases second <;> rfl
  have C := MainPreview.call n c pre (base second) tm a0 a1 [p0,p1]
    (by cases second <;> rfl) (by cases second <;> rfl) fields (by rw [state];exact hk)
  rw [state] at C
  have store : internalCallAssign pre [p0,p1] [.word amount,.word id]=pure (.normal after) := by
    cases second <;> dsimp [pre,after,start] <;> public_preview_write
  have cap := Inv32Internal.capture _ _ _ _ _ [p0,p1] _ (C.trans store)
  have P := Inv32Temps.copy (n+64) t c after final (name second) p0 0 amount
    (by cases second <;> rfl) (by cases second <;> rfl)
    (by cases second <;> dsimp [after,final,start] <;> public_preview_write)
  exact (Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ B).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ A).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z0).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z1).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ cap).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] P).trans (by rw [Stmt.evalList])))))))

#print axioms phaseExec
end Inv08.MainPublicPreview
