"""Import the raw library for shape checking and the wrapper for execution."""

import subprocess
import sys
from pathlib import Path


def main():
    repo, solidcore, compiler = map(Path, sys.argv[1:])
    sys.path[:0] = [str(repo / 'formal/solidcore'), str(solidcore / 'scripts'),
                   str(solidcore / 'prototypes/source')]
    from assembly import lower_assembly
    from project import project
    from check_contracts import read_ast
    from solc_ast_to_lean_source import render_module

    # Current sources are analyzed by solc 0.8.39 and checked under its compiler profile.
    analyzed_039 = '0.8.39+commit.ce47f2c8' in subprocess.check_output([str(compiler), '--version'], text=True)
    # The replay mode's expected source profile, from the analyzing compiler.
    Path('Inv52Profile.lean').write_text(
        'namespace Inv52.Profile\n'
        f'def pragmaVersion : String := "{"0.8.39" if analyzed_039 else "0.8.35"}"\n'
        f'def analyzedSolc039 : Bool := {"true" if analyzed_039 else "false"}\n'
        'end Inv52.Profile\n')
    name = 'SecurityPoolFrozenHistory'
    path = f'contracts/statoblast/{name}.sol'
    source = sys.stdin.read()
    ast = read_ast(str(compiler), {path: source})[path]
    module = render_module(ast, path, name, 'SolidCore.Solidity.Inv52Input', True,
                           analyzed_solc_039=analyzed_039)
    Path('Inv52Input.lean').write_text('import SolidCore.Solidity.Checked\n' + module + '\n')

    # This fixture has a single import. Flatten it without changing either
    # library body before using the existing checked execution importer.
    wrapper = Path(__file__).with_name('HistoryProbe.sol').read_text()
    import_line = "import { SecurityPoolFrozenHistory } from './SecurityPoolFrozenHistory.sol';"
    prefix, declaration = wrapper.split(import_line)
    assert prefix.strip() == '// SPDX-License-Identifier: Unlicense\npragma solidity 0.8.35;'
    key = 'HistoryProbe.sol'
    ast = read_ast(str(compiler), {key: source + declaration})[key]
    model = render_module(lower_assembly(project(ast, 'HistoryProbe')), key, 'HistoryProbe',
                          'SolidCore.Solidity.Inv52ProbeInput', True, analyzed_solc_039=analyzed_039)
    Path('Inv52ProbeInput.lean').write_text('import SolidCore.Solidity.Checked\n' + model + '\n')


if __name__ == '__main__':
    main()
