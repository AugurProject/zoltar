"""Rebind escrow withdrawal rights and replay the per-token delivery criterion."""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
INV58 = HERE.parent
REPO = INV58.parents[2]
BASE = 'dd318d11d20ccd065e0eaa6cbf517293e10a4b02'
WETH = '0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2'
WETH_PINS = ('4a4205fff097f9364ebba3c8a32670a63fccffb39baddc0046a6da1ba398c767',
             '5566bf50796faf93c9b6f6adacd3b32c70bfe16b48ffc59db6cd144cbdc89739')
FACTORIES = {'yes': '0x6E551CdfD7911F2391402117e935F8a22AEB06B7',
             'no': '0xfA8F85Fe7015A3263feb6B5E3a3bFC18ce1d0217'}


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def profiles(records, binder):
    identity = load('identity', INV58.parent / 'inv64/check-genesis-rep.py')

    def check(address, kind):
        filename = 'augur.source' if kind == 'Augur' else address + '.source'
        record = (json.loads((records / filename).read_bytes()) if records else
                  identity.fetch('https://eth.blockscout.com/api/v2/smart-contracts/' + address.lower()))
        pins = WETH_PINS if kind == 'WETH9' else identity.PINS[kind]
        binder.require(record['name'] == kind and record['is_verified'] and not record['is_changed_bytecode']
                       and record['proxy_type'] is None and not record['implementations']
                       and hashlib.sha256(record['source_code'].encode()).hexdigest() == pins[0]
                       and identity.runtime_digest(record['deployed_bytecode']) == pins[1],
                       f'Unexpected external source/runtime at {address}')
        return ' '.join(record['source_code'].split())

    weth = check(WETH, 'WETH9')
    binder.require('return transferFrom(msg.sender, dst, wad);' in weth and
                   'balanceOf[src] -= wad; balanceOf[dst] += wad;' in weth and
                   'src != msg.sender && allowance[src][msg.sender] != uint(-1)' in weth,
                   'Unexpected external WETH direct transfer')
    check(identity.AUGUR, 'Augur')
    for profile, manifest, zoltar, _, token, universe in identity.PROFILES:
        path = f'docs/{manifest}-deployment-addresses.json'
        data = json.loads(binder.pinned(path))
        identity.check_configuration(data, path, profile, zoltar, FACTORIES[profile], token)
        binder.require(data['network']['wethAddress'] == WETH, f'Unexpected {profile} WETH')
        source = check(token, 'ReputationToken')
        check(universe, 'Universe')
        for clause in ('_transfer(msg.sender, _recipient, _amount); return true;',
                       'balances[_sender] = balances[_sender].sub(_amount); '
                       'balances[_recipient] = balances[_recipient].add(_amount);',
                       'augur.logReputationTokensTransferred(universe, _from, _to, _value, balances[_from], balances[_to]);'):
            binder.require(clause in source, 'Unexpected configured REP direct transfer')
        print(f'{profile}: bound factory, Zoltar, REP, logger, universe and WETH')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--records', type=Path, help='optional cache of six Blockscout verification records')
    parser.add_argument('--lean', required=True)
    parser.add_argument('--solc', required=True)
    args = parser.parse_args()
    binder = load('withdrawal', INV58 / 'Withdrawal/replay.py')
    canonical = load('canonical', INV58 / 'CanonicalWithdrawal/replay.py')
    binder.BASELINE = BASE
    binder.require(subprocess.check_output([args.lean, '--version'], text=True).startswith('Lean (version 4.36.0,'),
                   'Expected Lean 4.36.0')
    solc = subprocess.check_output([args.solc, '--version'], text=True)
    binder.require('0.8.35+commit.47b9dedd' in solc and 'Emscripten' not in solc, 'Expected native solc 0.8.35')
    binder.check_catalogue()
    binder.bind_source(*binder.compile_sources(args.solc))
    canonical.check_installation(binder)
    canonical.check_weth(binder, args.solc)
    profiles(args.records, binder)
    with TemporaryDirectory(prefix='inv58-independent-') as tmp:
        work = Path(tmp)
        local = (HERE / 'Retry.lean').read_text()
        paths = ('Inv58.lean', 'Withdrawal/Accounting.lean', 'CanonicalWithdrawal/Canonical.lean',
                 'ConfiguredWithdrawal/Direct.lean')
        modules = {Path(p).stem: binder.pinned('formal/solidcore/inv58/' + p).decode() for p in paths}
        for name, body in {**modules, 'Retry': local}.items():
            (work / f'{name}.lean').write_text(body)
            output = subprocess.check_output([args.lean, '-DwarningAsError=true', '-o', f'{name}.olean',
                                              f'{name}.lean'], cwd=work, env=dict(os.environ, LEAN_PATH=tmp), text=True)
        names = re.findall(r'^theorem (\w+)', local, re.M)
        expected = []
        for n in names:
            label = f"'Inv58.IndependentRetry.{n}'"
            if n == 'public_rights':
                expected.append(label + ' does not depend on any axioms')
            else:
                axioms = 'propext' if n == 'weth_frame' else 'propext, Quot.sound'
                expected.append(f"{label} depends on axioms: [{axioms}]")
        binder.require(sorted(output.splitlines()) == sorted(expected), 'Unexpected theorem/axiom inventory: ' + output)
        print(output, end='')
    print('PASS: independent withdrawal rights and delivery at', BASE)


if __name__ == '__main__':
    main()
