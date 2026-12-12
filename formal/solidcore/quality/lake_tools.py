"""Lint a proof, check modern Lake imports, or search for shorter proof steps."""

import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


PACKAGE = Path(__file__).resolve().with_name('lake_tools')
PIN = (PACKAGE / 'lean-toolchain').read_text().strip().split(':v')[-1]
# linter.all also enables imported libraries' opt-in project policies (e.g.
# Mathlib forbids #print axioms). Select the pinned compiler's linters directly.
BUILTIN_LINTERS = (
    'constructorNameAsVariable', 'deprecated', 'deprecatedCoercions', 'loopingSimpArgs',
    'omit', 'suspiciousUnexpanderPatterns', 'tactic.docsOnAlt',
    'tactic.unusedName', 'unusedSectionVars', 'unusedSimpArgs', 'unusedVariables',
    # Lean 4.36 replaced the Batteries defLemma, checkUnivs and dupNamespace
    # environment linters with these compiler linters.
    'checkUnivs', 'defProp', 'extra.dupNamespace',
)


def run(args, cwd, **kwargs):
    return subprocess.run(args, cwd=cwd, check=True, text=True, **kwargs)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    lint = commands.add_parser('lint', help='run Lean and Batteries linters')
    lint.add_argument('file', type=Path)
    lint.add_argument('--module', help='staged module name (defaults to the file stem)')
    shake = commands.add_parser('shake', help='check imports of modern Lake modules')
    shake.add_argument('modules', nargs='*')
    shake.add_argument('--project', type=Path, default=PACKAGE)
    shake.add_argument('--fix', action='store_true', help='apply import removals')
    probe = commands.add_parser('try', help='collect tryAtEachStep suggestions')
    probe.add_argument('file', type=Path)
    probe.add_argument('--tactic', default='exact?')
    probe.add_argument('--output', type=Path, help='JSON report (default: standard output)')
    args = parser.parse_args()
    # Invoke Lean through Lake so elan selects the package pin from any working directory.
    project = args.project.resolve() if args.command == 'shake' else PACKAGE
    version = run(['lake', 'env', 'lean', '--version'], project, stdout=subprocess.PIPE).stdout
    if f'Lean (version {PIN},' not in version:
        parser.error(f'expected Lean {PIN}, found {version.strip()}')
    if args.command == 'shake':
        build = ['lake', 'build', *('+' + name for name in args.modules)]
        check = ['lake', 'shake', '--keep-public', *args.modules]
        run(build, project)
        if args.fix:
            run([*check, '--fix'], project)
            run(build, project)
        run(check, project)
        return
    file = args.file.resolve(strict=True)
    if args.command == 'try' and args.output and args.output.resolve() == file:
        parser.error('write the JSON report to a different file from its Lean source')
    if args.command == 'lint':
        targets = ['+Batteries.Tactic.Lint', '+Batteries.Data.Array.Basic']
    else:
        targets = ['tryAtEachStep/tryAtEachStep']
    # Build the tools in their own locked workspace. Elaborate the input with its
    # replay's modules first: Lean selects a directory by module prefix, so a
    # partially built Batteries directory can otherwise hide the replay's package.
    env = os.environ.copy()
    replay_paths = [str(Path(p).resolve()) for p in env.pop('LEAN_PATH', '').split(os.pathsep) if p]
    run(['lake', 'build', *targets], PACKAGE, env=env, stdout=sys.stderr)
    tool_paths = run(['lake', 'env', 'printenv', 'LEAN_PATH'], PACKAGE, env=env, stdout=subprocess.PIPE)
    env['LEAN_PATH'] = os.pathsep.join([*replay_paths, tool_paths.stdout.strip()])
    prefix = run(['lake', 'env', 'lean', '--print-prefix'], PACKAGE, env=env, stdout=subprocess.PIPE)
    # Match the replay stack for deeply nested generated Solidity terms.
    lean = [Path(prefix.stdout.strip()) / 'bin/lean', '-s', '131072']
    with tempfile.TemporaryDirectory(prefix='lean-quality-') as name:
        tmp = Path(name)
        if args.command == 'lint':
            module = args.module or file.stem
            parts = module.split('.')
            if not all(part.isidentifier() for part in parts):
                parser.error('expected a dotted Lean module name such as Foo.Bar')
            local = tmp.joinpath(*parts).with_suffix('.lean')
            local.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(file, local)
            env['LEAN_PATH'] = os.pathsep.join((str(tmp), env['LEAN_PATH']))
            run([*lean, *(f'-Dlinter.{key}=true' for key in BUILTIN_LINTERS), '-DwarningAsError=true',
                 '-o', local.with_suffix('.olean'), local], tmp, env=env)
            driver = PACKAGE / 'ProofLint.lean'
            run([*lean, '--run', driver, module], tmp, env=env)
        else:
            run([*lean, file.name], file.parent, env=env, stdout=sys.stderr)
            exe = PACKAGE / '.lake/packages/tryAtEachStep/.lake/build/bin/tryAtEachStep'
            report = tmp / 'suggestions.json'
            run([exe, args.tactic, file.name, '--outfile', report], file.parent, env=env, stdout=sys.stderr)
            if args.output:
                shutil.copyfile(report, args.output)
            else:
                print(report.read_text())


if __name__ == '__main__':
    try:
        main()
    except (OSError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
