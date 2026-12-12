"""Check the current INV-31 claim and source bindings, then replay Lean."""
import argparse
import json
from hashlib import sha256
import html5lib
import os
from pathlib import Path
import re
import secrets
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
CONTRACTS = 'solidity/contracts/statoblast/'
CATALOGUE = 'docs/reference/invariants.html'
CLAIM = (
    'Ordinary failure of one budgeted sponsor operation leaves later eligible operations '
    'executable in declared order and under the sponsor’s identity. The caller who settles '
    'a report cannot gain the sponsor’s owner rights.'
)
AUDITED = {
    'bounded_budget', 'current_budget', 'external_owner', 'wrapper_requires_feed',
    'wrapper_uses_funder', 'wrapper_requires_listed', 'dispatch_exact', 'completion_independent_of_settler',
    'ordered_completion', 'eligible_call_uses_funder',
    'completed_failure_preserves_prefix_and_runs_suffix',
}


def check_rendered_claim(html):
    browser = shutil.which(os.environ.get('CHROMIUM', 'chromium'))
    if browser is None:
        raise ValueError('Chromium is required to verify the rendered catalogue claim')
    nonce = secrets.token_hex(16)
    base = (REPO / CATALOGUE).as_uri()
    with TemporaryDirectory(prefix='inv31-render-') as tmp:
        page = Path(tmp) / 'catalogue.html'
        header = (
            '<meta charset="utf-8"><meta http-equiv="Content-Security-Policy" '
            f'content="default-src \'none\'; style-src file: \'unsafe-inline\'; script-src \'nonce-{nonce}\'">'
            f'<base href="{base}"><script nonce="{nonce}">'
            'window.addEventListener("load", () => {'
            'const entry = document.querySelector("details#inv-31");'
            'if (!entry) return;'
            'for (let p = entry; p; p = p.parentElement) if (p instanceof HTMLDetailsElement) p.open = true;'
            r"""
            const visible = el => el.checkVisibility({opacityProperty:true,visibilityProperty:true});
            const properties = [...entry.querySelectorAll('div.invariant-property')].filter(
                el => el.closest('details') === entry && visible(el));
            if (properties.length !== 1) return;
            const property = properties[0];
            const walker = document.createTreeWalker(property, NodeFilter.SHOW_TEXT);
            for (let node = walker.nextNode(); node; node = walker.nextNode()) {
                const owner = node.parentElement;
                if (owner.closest('script,style,noscript,textarea,template')) continue;
                if (node.data.trim() && !visible(owner)) return;
            }
            """
            f'if (property.innerText.trim().replace(/\\s+/gu," ") === {json.dumps(CLAIM)}) '
            f'document.documentElement.dataset.verified = "{nonce}";'
            '});</script>'
        )
        # Preserve the document mode while installing the policy before any source markup.
        document = re.sub(r'^\s*<!doctype html>', '', html, count=1, flags=re.I)
        page.write_text('<!doctype html>' + header + document, encoding='utf-8')
        command = [browser, '--headless', '--disable-gpu', '--dump-dom',
                   '--allow-file-access-from-files', f'--user-data-dir={tmp}/profile']
        if os.geteuid() == 0:
            command.append('--no-sandbox')
        output = subprocess.run([*command, page.as_uri()], capture_output=True, text=True,
                                timeout=30, check=True).stdout
    if f'data-verified="{nonce}"' not in output:
        raise ValueError('INV-31 rendered required property differs from the audited claim')


def check_claim(html):
    doc = html5lib.parse(html, scripting=True, namespaceHTMLElements=False)
    parents = {child: parent for parent in doc.iter() for child in parent}

    def ancestors(element):
        while element is not None:
            yield element
            element = parents.get(element)

    entries = [e for e in doc.iter() if e.get('id') == 'inv-31'
               and all(a.tag != 'template' for a in ancestors(parents.get(e)))]
    if len(entries) != 1 or entries[0].tag != 'details':
        raise ValueError('Expected exactly one INV-31 catalogue entry')
    entry = entries[0]
    properties = []
    for element in entry.iter('div'):
        if 'invariant-property' not in re.split(r'[ \t\n\r\f]+', element.get('class', '')):
            continue
        chain = list(ancestors(element))
        if any('hidden' in a.attrib or 'style' in a.attrib or a.tag == 'template' for a in chain):
            continue
        if next(a for a in chain if a.tag == 'details') is entry:
            properties.append(element)

    def visible_text(element):
        if not isinstance(element.tag, str) or element.tag in (
                'template', 'script', 'style', 'noscript', 'textarea') or 'hidden' in element.attrib or 'style' in element.attrib:
            return ''
        return (element.text or '') + ''.join(visible_text(c) + (c.tail or '') for c in element)

    if len(properties) != 1 or ' '.join(visible_text(properties[0]).split()) != CLAIM:
        raise ValueError('INV-31 required property differs from the audited claim')
    check_rendered_claim(html)


EXPECTED_SOURCES = {CONTRACTS + name for name in (
    'SharedPoolPriceFeed.sol',
    'SharedPoolReportEscrow.sol',
    'SecurityPool.sol',
    'SecurityPoolCapitalLedger.sol',
    'SecurityPoolCapitalState.sol',
    'SecurityPoolCapitalLifecycleDelegate.sol',
    'SecurityPoolCapitalRepairAuctionDelegate.sol',
    'interfaces/IReportOperations.sol',
    'DelegateCall.sol',
    'OraclePriceTypes.sol',
    'openOracle/OpenOracle.sol',
    'openOracle/openzeppelin/contracts/utils/math/Math.sol',
    'factories/SecurityPoolFactory.sol',
)}


def checked_sources(root, manifest=HERE / 'sources.sha256'):
    sources = {}
    for line in manifest.read_text().splitlines():
        expected, name = line.split('  ', 1)
        if name not in EXPECTED_SOURCES or name in sources:
            raise ValueError(f'Unexpected or duplicate source: {name}')
        data = (root / name).read_bytes()
        if sha256(data).hexdigest() != expected:
            raise ValueError(f'Source changed: {name}')
        sources[name] = data.decode()
    if missing := EXPECTED_SOURCES - sources.keys():
        raise ValueError(f'Missing source: {sorted(missing)}')
    return sources


def numeric_constant(source, name):
    return int(re.search(rf'\b{name}\s*=\s*([0-9_]+);', source)[1].replace('_', ''))


def method_identifiers(solc):
    path = CONTRACTS + 'SecurityPoolCapitalLedger.sol'
    version = subprocess.check_output([solc, '--version'], text=True)
    if '0.8.39+commit.ce47f2c8' not in version:
        raise ValueError('Expected native solc 0.8.39')
    # Compile with the main profile's sources (solidity/ts/compile.ts createMainCompilerSources).
    sys.path.insert(0, str(HERE.parent / 'shared'))
    from main_sources import main_compiler_sources
    sources = {name: {'content': text} for name, text in main_compiler_sources(REPO / 'solidity').items()}
    target = path.removeprefix('solidity/')
    request = {'language': 'Solidity', 'sources': sources, 'settings': {
        'outputSelection': {target: {'SecurityPoolCapitalLedger': ['evm.methodIdentifiers']}},
    }}
    result = json.loads(subprocess.check_output([solc, '--standard-json'], input=json.dumps(request), text=True))
    if 'contracts' not in result:
        raise ValueError(json.dumps(result.get('errors'))[:2000])
    path = target
    return result['contracts'][path]['SecurityPoolCapitalLedger']['evm']['methodIdentifiers']


def generate_source(sources, identifiers):
    feed = sources[CONTRACTS + 'SharedPoolPriceFeed.sol']
    types = sources[CONTRACTS + 'OraclePriceTypes.sol']
    # The ledger wrapper, not the feed, admits only these selectors.
    ledger = sources[CONTRACTS + 'SecurityPoolCapitalLedger.sol']
    body = re.search(r'function _isReportOperation\(.*?\{(.*?)\}', ledger, re.S)[1]
    selectors = re.findall(r'selector == this\.(\w+)\.selector', body)
    if not selectors or len(selectors) != body.count('selector =='):
        raise ValueError('Unexpected report operation allowlist')
    words = []
    for name in selectors:
        matches = [word for sig, word in identifiers.items() if sig.split('(', 1)[0] == name]
        if len(matches) != 1:
            raise ValueError(f'Expected one compiled selector for {name}')
        words.append(str(list(bytes.fromhex(matches[0]))))
    allowlist = ', '.join(words)
    return (
        'namespace Source\n'
        f'def overhead : Nat := {numeric_constant(feed, "REPORT_OPERATION_GAS_OVERHEAD")}\n'
        f'def maxData : Nat := {numeric_constant(feed, "MAXIMUM_REPORT_OPERATION_DATA_BYTES")}\n'
        f'def maxCallback : Nat := {numeric_constant(feed, "MAXIMUM_REPORT_CALLBACK_GAS")}\n'
        f'def baseCallback : Nat := {numeric_constant(types, "FEED_SETTLEMENT_CALLBACK_GAS")}\n'
        f'def permitted : List (List UInt8) := [{allowlist}]\n'
        'end Source\n'
    )


def audit(log):
    reports = re.findall(r"^'Inv31\.(\w+)' (does not depend on any axioms|depends on axioms: \[(.*?)\])$", log, re.M)
    if sorted(name for name, _, _ in reports) != sorted(AUDITED):
        raise ValueError(f'Unexpected theorem audit:\n{log}')
    for name, _, axioms in reports:
        if set(axioms.split(', ')) - {'', 'propext', 'Quot.sound', 'Classical.choice'}:
            raise ValueError(f'Unexpected axioms for {name}: {axioms}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', default='lean')
    parser.add_argument('--solc', default='solc')
    args = parser.parse_args()
    lean = shutil.which(args.lean)
    if lean is None:
        parser.error('Lean 4.36.0 executable unavailable')
    lean = str(Path(lean).absolute())
    version = subprocess.check_output([lean, '--version'], text=True)
    if not version.startswith('Lean (version 4.36.0,'):
        raise SystemExit('Expected Lean 4.36.0')
    check_claim((REPO / CATALOGUE).read_text())
    source = generate_source(checked_sources(REPO), method_identifiers(args.solc))
    with TemporaryDirectory(prefix='inv31-') as name:
        work = Path(name)
        (work / 'Source.lean').write_text(source)
        env = dict(os.environ, LEAN_PATH=str(work))

        def run(*arguments):
            result = subprocess.run(
                [lean, '-DwarningAsError=true', *arguments],
                cwd=work, env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            )
            if result.returncode:
                raise SystemExit(result.stdout)
            return result.stdout

        run('-o', 'Source.olean', 'Source.lean')
        shutil.copyfile(HERE / 'Inv31.lean', work / 'Inv31.lean')
        log = run('-o', 'Inv31.olean', 'Inv31.lean')
        audit(log)
        print(log, end='')
        shutil.copyfile(HERE / 'Examples.lean', work / 'Examples.lean')
        run('Examples.lean')
    print('INV-31 claim, source bindings, theorem audits and checked examples passed.')


if __name__ == '__main__':
    main()
