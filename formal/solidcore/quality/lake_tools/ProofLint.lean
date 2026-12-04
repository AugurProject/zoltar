import Batteries.Tactic.Lint
import Batteries.Data.Array.Basic
import Lake.CLI.Main

open Lean Batteries.Tactic.Lint

open Lake in
private def defaultModules : IO (List String) := do
  let (elan, lean, lake) ← findInstall?
  let config ← MonadError.runEIO <| mkLoadConfig { elanInstall? := elan, leanInstall? := lean, lakeInstall? := lake }
  let some workspace ← loadWorkspace config |>.toBaseIO
    | throw <| IO.userError "could not load Lake workspace"
  return (workspace.root.defaultTargets.flatMap fun target =>
    if let some lib := workspace.root.findLeanLib? target then lib.roots
    else if let some exe := workspace.root.findLeanExe? target then #[exe.config.root]
    else #[]).toList.map toString

unsafe def main (args : List String) : IO Unit := do
  let modules ← if args.isEmpty then defaultModules else pure args
  initSearchPath (← findSysroot)
  enableInitializersExecution
  for module in modules.map String.toName do
    let available ← try (← findOLean module).pathExists catch _ => pure false
    unless available do
      let rc ← (← IO.Process.spawn { cmd := (← IO.getEnv "LAKE").getD "lake", args := #["build", s!"+{module}"] }).wait
      unless rc == 0 do IO.Process.exit 1
    let env ← importModules #[module, `Batteries.Tactic.Lint] {} (trustLevel := 1024) (loadExts := true)
    let check : CoreM Unit := do
      let decls ← getDeclsInPackage module.getRoot
      let linters := (← getChecks true none none).filter fun l =>
        l.name != `docBlame && l.name != `tacticDocs
      let results ← lintCore decls linters
      if results.any (!·.2.isEmpty) then
        let report ← formatLinterResults results decls (groupByFilename := true) (useErrorFormat := true)
          s!"in {module}" (runSlowLinters := true) .medium linters.size
        IO.eprintln (← report.toString)
        IO.Process.exit 1
    discard <| check.toIO { fileName := "", fileMap := default } { env }
  IO.Process.exit 0
