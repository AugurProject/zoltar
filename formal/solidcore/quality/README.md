# Maintaining Lean proofs

Use Lean **4.36.0**, the version pinned by the Solidity interpreter. From the repository root, select that version for Lake and Lean. The first Lake command downloads the revisions in the checked-in manifest.

```bash
export ELAN_TOOLCHAIN=leanprover/lean4:v4.36.0
elan toolchain install "$ELAN_TOOLCHAIN"
q=formal/solidcore/quality
proof=formal/solidcore/inv05/Inv05Issuance.lean
python3 -B "$q/check.py"
python3 -B "$q/lake_tools.py" lint "$proof"
python3 -B "$q/lake_tools.py" shake
python3 -B "$q/lake_tools.py" try "$proof" --tactic omega
python3 -B "$q/profile.py" "$proof" --threshold-ms 5
```

The first command scans all tracked Lean sources for trailing whitespace and missing final newlines. The semantic lint command compiles a scratch copy with Lean's built-in linters and warnings as errors, then runs the Batteries environment linters. On Lean 4.36 the compiler's `checkUnivs`, `defProp` and `extra.dupNamespace` linters replace the Batteries linters of the same purpose. Both lint entry points omit blanket documentation checks. Add a comment when it explains an assumption, a non-obvious proof step, or a detail such as storage layout that the declaration does not convey. Self-explanatory declarations need no comment. CI runs the corpus scan, builds the quality package, lints the issuance proof, checks its imports and runs the cleanup guard regressions. CI writes build products to Lake's ignored cache.

For an invariant with generated or local imports, use the compiled dependencies and `LEAN_PATH` from its own replay. Supply `--module Foo.Bar` to the linter or edit guard when the replay stages the file as `Foo.Bar`. Independent packages can use the same local names, such as `Examples`. Combining their directories into one search path can select the wrong proof.

## Imports, tactics and performance

Lake Shake reads import information from a built Lake project using Lean's explicit `module` syntax. The bundled project builds the repository's INV-05 issuance source directly. To apply a suggestion, run `python3 -B "$q/lake_tools.py" shake --fix`, inspect the diff and run the dependent proof replays. The wrapper preserves public imports and rebuilds the selected modules after a fix. Use `--project DIR` and optional module names for another pinned Lake package. Historical proof packages using legacy module syntax require a visibility and downstream compatibility review before conversion.

`try` runs tryAtEachStep on a compilable proof and reports suggested tactic replacements as JSON. Use `--output /tmp/suggestions.json` for a file. Review suggestions in context. For example, on INV-05, `omega` can close the issuance equality directly. `profile` invokes Lean's native elaboration profiler without writing an object file. Compare the same file with the same dependencies, toolchain and machine when investigating compile time. [tryAtEachStep](https://github.com/dwrensha/tryAtEachStep)

## Formatting and automatic cleanup

Clone the optional tools into a directory outside the repository. Use a clean checkout at each recorded revision. Both wrappers build their tool with the project's Lean version.

```bash
tools=$(mktemp -d)
git clone https://github.com/SrGaabriel/leaner "$tools/leaner"
git -C "$tools/leaner" checkout --detach 4bbe793f7bcf69f6c74717b7a6290243de44cca4
git clone https://github.com/jessealama/lint-llm-proofs "$tools/lint-llm-proofs"
git -C "$tools/lint-llm-proofs" checkout --detach d1d57fbca40375c670790ff472ea34caad60586e
export LLM_LINT_DIR="$tools/lint-llm-proofs"

python3 -B "$q/format.py" --tool-dir "$tools/leaner" --check "$proof"
python3 -B "$q/format.py" --tool-dir "$tools/leaner" --apply "$proof"
python3 -B "$q/external.py" llm-lint "$proof"
python3 -B "$q/external.py" llm-fix "$proof"
python3 -B "$q/external.py" llm-fix --apply "$proof"
```

Formatting and lint fixes preview a diff by default. The linter returns a failing status for findings. The fixer handles adjacent introductions and a simple temporary equality immediately consumed by a rewrite. Other findings are advisory. Before writing, both wrappers compile the original and the proposed module and compare every exported snapshot entry, including private helpers present in the compiled environment. The comparison covers declaration names, kinds, types, universe parameters, unsafe flags, definition bodies and recursive axiom dependencies. Changes to explicit heartbeat settings are rejected. An edit that changes a generated auxiliary declaration requires manual review. Run the invariant's own replay after applying edits, including its endpoint axiom checks and any source registry verification.

| Tool | Lean 4.36 compatibility |
| --- | --- |
| [lean-fmt](https://github.com/jcreinhold/lean-fmt) | Revision `8f37c1e4` targets 4.36 but is not integrated. The formatting command uses leaner. |
| [Leankeel](https://github.com/conao3/rust-leankeel) | Revision `8f589536` targets 4.35 and is not integrated. The supported cleanup commands use lint-llm-proofs and tryAtEachStep. |
| [lint-llm-proofs](https://github.com/jessealama/lint-llm-proofs) | The pinned revision declares 4.26. It was verified on 4.28; verify its build and six upstream diagnostic controls on 4.36 before relying on it. |
| [leaner](https://github.com/SrGaabriel/leaner) | The pinned revision declares 4.30.0-rc2. It was verified on 4.28; verify that it builds on 4.36 before relying on its formatting or advisory declaration-usage report. |

To inspect dead-code candidates, build the owning Lake package and run `"$tools/leaner/.lake/build/bin/leaner" weed /absolute/path/to/package -j --entry-points Qualified.entry` in its replay environment. Check that the report scanned the expected modules. An incomplete search path can produce a zero-module report. In a control project the analyzer found an unused public declaration and missed a private helper. Check replay scripts, generated modules and external theorem entry points before deleting a candidate.

## Verification

Run the root driver in a fresh directory with the dependencies printed by its help, and run any separate invariant-specific replay that consumes the edited proof. The root driver builds the pinned compiler, checks its probes, lowers the Solidity contracts and builds the families it registers. Other historical proof packages have separate drivers and source pins.

```bash
bash formal/solidcore/replay.sh --help
bash formal/solidcore/replay.sh "$(mktemp -d)"
python3 -B -m unittest discover -s formal/solidcore/quality
git diff --check
```
