#!/usr/bin/env python3
"""Check the INV-59 source boundary and replay only the Payout modules."""

import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE.parent))
from replay import REPO, Source, compile_sources, nodes, project, require


def check_owner(source):
    state = 'SecurityPoolCapitalState'
    source.body(state, '_capitalOwner', [
        'return msg.sender == address(this) && reportOwner != address(0) ? reportOwner : msg.sender;',
    ])
    source.body(state, '_settleOwner', [
        "require(owner != address(repairAuctionCohort.adapter), 'Materialize an individual repair auction bidder');",
        'Owner storage account = owners[owner].account;',
        'uint96 id = account.positionId;',
        'if (id == 0) return;',
        '(uint256 rep, uint256 ethFees, uint256 commitment) = commitmentIndex.claim(id);',
        'account.freeAttoRep += rep;',
        'totalFreeAttoRep += rep;',
        'retirementCashAttoRep -= rep;',
        'account.feesAttoEth += ethFees;',
        'if (commitment == 0) account.positionId = 0;',
    ])


    index = 'SecurityPoolCommitmentIndex'
    tree = 'SecurityPoolCommitmentTree'
    source.body(index, 'claim', [
        '_touch(id);',
        'Position storage position = positions[id];',
        'Node storage leaf = nodes[position.node];',
        'if (leaf.retired && !position.retiredRepClaimed) { releasedRep = leaf.rep; position.retiredRepClaimed = true; }',
        'ethFees = leaf.ethFees;',
        'leaf.ethFees = 0;',
        'if (!leaf.retired) commitment = leaf.commitment;',
    ], ('onlyCapitalLedger', 'operational'))

    def check_references(body, expression, declaration, count=1):
        references = [node['referencedDeclaration'] for node in nodes(body)
                      if 'referencedDeclaration' in node and source.text(node) == expression]
        require(references == [declaration['id']] * count,
                f'Unexpected resolution of {expression}: {references}')

    settle = source.member(state, '_settleOwner')['body']
    claim = source.member(index, 'claim')
    receiver = source.member(state, 'commitmentIndex')
    check_references(settle, 'commitmentIndex', receiver)
    check_references(settle, 'commitmentIndex.claim', claim)
    body = claim['body']
    check_references(body, '_touch', source.member(tree, '_touch'))
    check_references(body, 'positions', source.member(tree, 'positions'))
    check_references(body, 'nodes', source.member(tree, 'nodes'))
    position_node, = (field for field in source.member(tree, 'Position')['members']
                      if field['name'] == 'node')
    leaf_fees, = (field for field in source.member(tree, 'Node')['members']
                  if field['name'] == 'ethFees')
    check_references(body, 'position.node', position_node)
    check_references(body, 'leaf.ethFees', leaf_fees, count=2)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc-0.8.35')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    require((REPO / 'node_modules').is_dir(), 'Install repository dependencies from the lockfile')
    solc, lean = shutil.which(args.solc), shutil.which(args.lean)
    require(solc and lean, 'Supply solc 0.8.35 and Lean 4.36.0')
    require(b'version 4.36.0' in subprocess.check_output([lean, '--version']), 'Expected Lean 4.36.0')

    source = Source(*compile_sources(solc))
    burn = project(source)
    check_owner(source)
    with TemporaryDirectory(prefix='inv59-payout-') as directory:
        work = Path(directory)
        for name in ['Model.lean', 'Proof.lean', 'Controls.lean']:
            shutil.copyfile(HERE / name, work / name)
        template = (HERE / 'Source.lean.in').read_text()
        (work / 'Source.lean').write_text(template.replace('@BURN_ADDRESS@', str(burn)))
        environment = dict(os.environ, LEAN_PATH=str(work))
        for module in ['Model', 'Source', 'Proof', 'Controls']:
            result = subprocess.run([lean, '-o', module + '.olean', module + '.lean'],
                                    cwd=work, env=environment, capture_output=True, text=True)
            print(result.stdout, end='')
            require(result.returncode == 0 and not result.stderr and 'warning:' not in result.stdout,
                    result.stderr or f'{module} failed Lean replay')
            for axioms in re.findall(r'depends on axioms: \[(.*?)\]', result.stdout):
                require(set(axioms.split(', ')) <= {'propext', 'Classical.choice', 'Quot.sound'},
                        f'Unexpected axioms: {axioms}')


if __name__ == '__main__':
    main()
