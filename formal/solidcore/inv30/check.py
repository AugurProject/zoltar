"""Check the current source, exact catalogue claim, and INV-30 Lean theorems."""

import argparse
from hashlib import sha256
from html.parser import HTMLParser
from pathlib import Path
import re
import subprocess

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
CATALOGUE = 'docs/reference/invariants.html'
TITLE = '<code>INV-30</code><span class="invariant-title">Growth-proof withdrawal floor</span>'
CLAIM = (
    'A secondary accepted growth proof can constrain the sponsoring owner’s withdrawals '
    'during that accepted epoch. The owner’s minimum price reflects the higher applicable '
    'price. A later accepted epoch invalidates the earlier overlay.'
)
THEOREMS = {
    'batch_owner',
    'direct_owner',
    'growth_binds_report_and_epoch',
    'installed_slot',
    'installed_price',
    'other_owner',
    'sponsor_withdrawal',
    'equal_time_preserves_epoch',
    'equal_time_batch_growth_preserves_floor',
    'later_epoch_ignores_saved_floor',
    'newer_acceptance_expires_overlay',
    'successful_growth_expires',
    'floor_can_constrain',
}
ALLOWED_AXIOMS = {'propext', 'Quot.sound'}


class CatalogueClaim(HTMLParser):
    CDATA_CONTENT_ELEMENTS = (*HTMLParser.CDATA_CONTENT_ELEMENTS, 'textarea', 'title')

    def __init__(self, html):
        super().__init__()
        self.html = html
        self.line_offsets = [0, *(match.end() for match in re.finditer('\n', html))]
        self.template_depth = 0
        self.details = []
        self.entries = 0
        self.closed_entries = 0
        self.open_fields = []
        self.titles = []
        self.properties = []

    def source_offset(self):
        line, column = self.getpos()
        return self.line_offsets[line - 1] + column

    def handle_starttag(self, tag, attrs):
        if tag == 'template':
            self.template_depth += 1
        if self.template_depth:
            return
        values = dict(attrs)
        if tag == 'details':
            is_entry = values.get('id') == 'inv-30'
            self.details.append(is_entry)
            self.entries += is_entry
        if not self.details or not self.details[-1] or tag not in ('summary', 'div'):
            return
        target = None
        if tag == 'summary':
            target = self.titles
        elif 'invariant-property' in (values.get('class') or '').split():
            target = self.properties
        self.open_fields.append((tag, self.source_offset() + len(self.get_starttag_text()), target))

    def handle_startendtag(self, tag, attrs):
        # A self-closing slash does not close these non-void HTML elements.
        self.handle_starttag(tag, attrs)

    def handle_endtag(self, tag):
        if self.template_depth:
            if tag == 'template':
                self.template_depth -= 1
            return
        if not self.details:
            return
        if self.details[-1]:
            if self.open_fields and self.open_fields[-1][0] == tag:
                _, start, target = self.open_fields.pop()
                if target is not None:
                    target.append(self.html[start:self.source_offset()])
            if tag == 'details' and not self.open_fields:
                self.closed_entries += 1
        if tag == 'details':
            self.details.pop()


def verify_claim(html):
    parser = CatalogueClaim(html)
    parser.feed(html)
    parser.close()
    if parser.entries != 1 or parser.closed_entries != 1:
        raise ValueError('Expected exactly one INV-30 catalogue entry.')
    if parser.titles != [TITLE] or [' '.join(prop.split()) for prop in parser.properties] != [CLAIM]:
        raise ValueError('The INV-30 title or required property differs from the audited claim.')


EXPECTED_SOURCES = {'solidity/contracts/statoblast/' + name for name in (
    'OraclePriceMath.sol',
    'OraclePriceTypes.sol',
    'SecurityPool.sol',
    'SecurityPoolCapitalLedger.sol',
    'SecurityPoolCapitalLifecycleDelegate.sol',
    'SecurityPoolCapitalState.sol',
    'SecurityPoolCommitmentIndex.sol',
    'SecurityPoolUtils.sol',
    'SharedPoolPriceFeed.sol',
    'openOracle/openzeppelin/contracts/utils/math/Math.sol',
)}


def verify_sources(root, manifest=HERE / 'sources.sha256'):
    seen = set()
    for line in manifest.read_text().splitlines():
        digest, name = line.split('  ', 1)
        if name in seen or name not in EXPECTED_SOURCES:
            raise ValueError(f'Unexpected or duplicate source: {name}')
        seen.add(name)
        if sha256((root / name).read_bytes()).hexdigest() != digest:
            raise ValueError(f'{name} differs from the audited source.')
    if seen != EXPECTED_SOURCES:
        raise ValueError(f'Missing source files: {sorted(EXPECTED_SOURCES - seen)}')


def verify_axioms(log):
    seen = set()
    for line in log.splitlines():
        match = re.fullmatch(r"'Inv30\.(\w+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line)
        if match is None:
            raise ValueError(f'Unexpected Lean output: {line}')
        name, axioms = match.groups()
        if name in seen or (axioms and set(axioms.split(', ')) - ALLOWED_AXIOMS):
            raise ValueError(f'Unexpected theorem audit: {line}')
        seen.add(name)
    if seen != THEOREMS:
        raise ValueError(f'Unexpected theorem audit set: {sorted(seen ^ THEOREMS)}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    try:
        verify_sources(REPO)
        verify_claim((REPO / CATALOGUE).read_text(encoding='utf-8'))
        version = subprocess.check_output([args.lean, '--version'], text=True)
        if not version.startswith('Lean (version 4.36.0,'):
            raise ValueError('Expected Lean 4.36.0.')
        result = subprocess.run(
            [args.lean, '-DwarningAsError=true', str(HERE / 'Inv30.lean')],
            text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        )
        if result.returncode:
            raise ValueError(result.stdout)
        verify_axioms(result.stdout)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        raise SystemExit(str(error)) from error
    print(f'Passed current Solidity, exact catalogue claim, and {len(THEOREMS)} theorem audits.')


if __name__ == '__main__':
    main()
