"""Verify that refreshed Solidity source pins do not hide an alias writer."""

import hashlib
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from check_catalogue import ROOT, TOKEN, ZOLTAR, require

HERE = Path(__file__).resolve().parent
CURRENT = HERE.parent / 'Current'
MUTANT = '''
	function aliasWriter(uint248 universeId, ReputationToken replacement) external {
		Universe storage row = universes[universeId];
		Universe storage aliasRow = row;
		aliasRow.reputationToken = replacement;
	}
'''


def inserted(source, extra):
    closing = source.rindex('}')
    return source[:closing] + extra + source[closing:]


def check(solc, mutate, reason, target=ZOLTAR):
    with tempfile.TemporaryDirectory() as scratch:
        root = Path(scratch)
        current = root / CURRENT.relative_to(ROOT)
        current.mkdir(parents=True)
        for digest, path in (line.split() for line in (CURRENT / 'sources.sha256').read_text().splitlines()):
            dest = root / path
            dest.parent.mkdir(parents=True, exist_ok=True)
            data = (ROOT / path).read_bytes()
            if path == target:
                source = data.decode()
                data = mutate(source).encode()
                require(data != source.encode(), 'Mutation did not change source')
                digest = hashlib.sha256(data).hexdigest()
            dest.write_bytes(data)
            with (current / 'sources.sha256').open('a') as pins:
                pins.write(f'{digest}  {path}\n')

        shutil.copyfile(CURRENT / 'bind.py', current / 'bind.py')
        catalogue = root / HERE.relative_to(ROOT) / 'check_catalogue.py'
        catalogue.parent.mkdir()
        shutil.copyfile(HERE / 'check_catalogue.py', catalogue)
        result = subprocess.run(
            [sys.executable, str(catalogue), solc, str(root / 'Current.lean'), str(root / 'Catalogue.lean')],
            capture_output=True, text=True, check=False,
        )
        require(result.returncode == 1 and reason in result.stderr,
                f'Expected {reason}: {result.stdout}{result.stderr}')
    print(f'Rejected refreshed-pin mutation: {reason}')


if __name__ == '__main__':
    check(sys.argv[1], lambda source: inserted(source, MUTANT), "('Zoltar.aliasWriter', '='): 1")
    modifier = """
    modifier inspectToken(ReputationToken) { _; }
    function modifierWriter(uint248 key, ReputationToken replacement)
        external inspectToken(universes[key].reputationToken = replacement) {}
    """
    check(sys.argv[1], lambda source: inserted(source, modifier), "('Zoltar.modifierWriter', '='): 1")
    for suffix in ('.mint(', ') == address(0x0)'):
        read = 'universes[childUniverseId].reputationToken' + suffix
        check(sys.argv[1], lambda source: source.replace(read, read.replace('[childUniverseId]', '[childUniverseId ^ 1]')),
              'First/reused split does not mint through the tested registry key')
    check(sys.argv[1], lambda source: source.replace('universes[childUniverseId] = Universe',
                                                     'universes[childUniverseId ^ 1] = Universe'),
          'Installation key differs from the derived child key')
    check(sys.argv[1], lambda source: source.replace('== address(0x0)', '== address(1)'),
          'Split vacancy comparison is not against address zero')
    mint_modifier = """
    modifier extraMint(uint248 key) {
        universes[key].reputationToken.mint(msg.sender, 1);
        _;
    }
    """
    check(sys.argv[1], lambda source: inserted(source, mint_modifier), 'mint call catalogue drift')
    read = '= childUniverseTheoreticalSupplySnapshotsAttoRep[universeId];'
    check(sys.argv[1], lambda source: source.replace(read, read.replace('[universeId]', '[childUniverseId]')),
          'Parent snapshot mapping read drift')
    args = '.initialize(childUniverseId, childUniverseTheoreticalSupplyAttoRep, repNumber)'
    check(sys.argv[1], lambda source: source.replace(args, args.replace('AttoRep,', 'AttoRep + 1,')),
          'Initializer receiver or arguments drift')
    def extra_free_call(source):
        site = 'universes[childUniverseId].reputationToken.mint(msg.sender, amountAttoRep);'
        return source.replace(site, site + '\n            issueExtra(universes[childUniverseId].reputationToken);') + '''
function issueExtra(ReputationToken token) { token.mint(msg.sender, 1); }
'''
    check(sys.argv[1], extra_free_call, 'mint call catalogue drift')

    named = '.initialize({universeId_: childUniverseId, repNumber_: childUniverseTheoreticalSupplyAttoRep, totalTheoreticalSupplyAttoRep_: repNumber})'
    check(sys.argv[1], lambda source: source.replace(args, named), 'Initializer receiver or arguments drift')
    cap = 'totalTheoreticalSupplyAttoRep = totalTheoreticalSupplyAttoRep_'
    check(sys.argv[1], lambda source: source.replace(cap + ';', cap + ' + 1;'),
          'Initializer supply assignment drift', TOKEN)
    captured = '''
    function additionalIssuance(ReputationToken token) internal {
        function(address, uint256) external issue = token.mint;
        issue(msg.sender, 1);
    }
    '''
    check(sys.argv[1], lambda source: inserted(source, captured), 'Indirect reference to mint')
    field = 'reputationToken: childReputationToken'
    check(sys.argv[1], lambda source: source.replace(field, field.replace('childReputationToken',
          'false ? childReputationToken : universe.reputationToken')), 'Installed child token field drift')
