import Lean

open Lean Elab Command

/-- Snapshot the declarations belonging to one compiled module, including private helpers. -/
elab "#quality_snapshot " mod:ident : command => do
  let env ← getEnv
  let some idx := env.getModuleIdx? mod.getId | throwError "module was not imported"
  let mut rows := #[]
  for decl in env.header.moduleData[idx.toNat]!.constants do
    let kind := match decl with
      | .thmInfo _ => "theorem" | .defnInfo _ => "definition" | .axiomInfo _ => "axiom"
      | .opaqueInfo _ => "opaque" | .inductInfo _ => "inductive" | .ctorInfo _ => "constructor"
      | .recInfo _ => "recursor" | .quotInfo _ => "quotient"
    let axioms := (← collectAxioms decl.name).map toString
    let body := if decl matches .thmInfo _ then none else (decl.value? true).map reprStr
    rows := rows.push (Json.mkObj [
      ("name", toJson decl.name.toString), ("kind", toJson kind), ("unsafe", toJson decl.isUnsafe),
      ("universes", toJson (decl.levelParams.map toString)), ("type", toJson (reprStr decl.type)),
      ("body", toJson body), ("axioms", toJson (axioms.qsort (· < ·)))])
  let some target ← IO.getEnv "LEAN_QUALITY_SNAPSHOT" | throwError "missing snapshot path"
  IO.FS.writeFile target (Json.arr rows).compress
