"""Exact digests of the audited documentation-only revision of the INV-51 Lean sources.

Replay guards authenticate INV-51 Lean sources against historical Git
revisions. The revision listed here changes only comments and docstrings. A
listed file authenticates when its bytes equal the historical bytes, or when
the historical bytes have the audited old digest and the current bytes have
the audited new digest. Every listed file that is at either digest must be at
the same one, so a replay never mixes the two snapshots.

Each guard pins this file's own SHA-256 digest before loading it.
"""

from hashlib import sha256
from pathlib import Path

PACKAGE = 'formal/solidcore/inv51'
REVISIONS = {
    f'{PACKAGE}/{path}': digests for path, digests in {
        'Inv51Height.lean': (
            '1dfad9cca4e13605b96b4d92cf60cc8c635a5931cc89b6e79c4914a1f32e3c8f',
            'adbabe230e3d1a2e51aefa54f6accbf962821b03ffaa4d62c67a5b24a8180960'),
        'Inv51Rotations.lean': (
            'fa011b8197a9b4dd07ae540c575f09bdcfb573aa2fa8387bfb0349aaa7c953fd',
            '022ce0520a9640a631f1fcc677b7c0603d9087dabca33bf78b64be401a20e520'),
        'Inv51Order.lean': (
            '041cab07a072d9ab52bf06f0dd2ce9deb99c517a73f25b809b2ac6905b47998a',
            '27c323021afa59ddd8630df9c744742b2539feda6a9a3e1933f3f05d419ae5d4'),
        'Inv51Insert.lean': (
            '3d8a3f85efc366e7a227cf0da430c86ac8539557368d0da5989a3690c36f539d',
            'e8cb212849dcdbd3ba1faf7fa83b991b6ef87aa1d83d6beb411263f3272a9591'),
        'Inv51Stored.lean': (
            '992aa93ed06555ea311968d3be738e2cf0c9464d975f0d42b0ed657c44a4f253',
            'fd877aa3669b2a528f38fb8a8896c0c01c22a4b37242245d05db162fcfbc4a6c'),
        'Inv51History.lean': (
            '226f66419bebd0f0e60fca52a784cbc97dcf850d627fe7d8493381cbbd882d5c',
            '72e493c153cdc6c3199e0444d07f156b0c09fbdfa4ee2ae67fa854856e69bc39'),
        'Storage/Inv51Layout.lean': (
            '1da606e6b7fc36989b41bba92669950d9aa992f5949030c10e49743e85845d54',
            '634c7d7551ad5d9fb2fe5e9af246f0a32fd7827c7da6535acf4fff37aa4af339'),
        'Storage/Inv51Packed.lean': (
            '4cb56b1bac3d5c84dbcf93acc64b52d3f85f7d246dcffbcd9f5423feca668444',
            'ecf20a2d0d992dbd26bf77505acc4427e038c062d6bb987683b016205707b5d8'),
        'Storage/Inv51Refresh.lean': (
            '21eceb1cce40b8465c8abc6514fe093997058c6e93a2294ec4e78dbfd5eb2f7b',
            'f5bcd9d1e1de551889974cdee6afea501c09fa059f8bced8cceda973fc1e1555'),
        'Storage/Inv51RotationWrites.lean': (
            'a2e1c92a55b54a436a7efde81e6db7da09312c919373510867394f04d6fab835',
            '7d70e8db7b2501805ee3534d60902a6bb3bf8f97129e921969066a0874059be1'),
        'Frame/Inv51Frame.lean': (
            'af2280f343cb0208b0e00d24b716e6505b87205d057fbfce6e68b39722fe792b',
            'ba02dd8ab5a37d036588c6ade930ca0fdf045966fab607d11f6c621b859d9a1d'),
        'Insertion/Inv51InsertionTree.lean': (
            '46bbf07a557e23304e657c66f8fcb557508e755ed167fe41ff27bf311ec34d5d',
            '4e8c0413df8f3cca02ae36334eca063b54f953574811e4b548968ec16243e6df'),
        'Insertion/Inv51InsertionRun.lean': (
            'a3f0097d09b8c461beeb812bbbd7c7f2027521060259a7b60c7f47e84e9310d7',
            'cf18939869ac82ab80a55966fc017001bb7ea14309e11aaa37917fe620a360a3'),
        'Insertion/Inv51InsertionSubmit.lean': (
            'e55ac5bdf8ea8edd57603eebf17a1f4b025edb7f94560ac233e822e6988a9501',
            '53cb6282abd810550f42b5ca0fe9afbfc2cde6ed9ab0147962b7964d35a2d7fe'),
        'Insertion/Inv51InsertionHistory.lean': (
            'f58a24f6bc2e6362f7124697e8dba671ca851405d45669f70213ad83b60bd2a3',
            '058c70107aa948baae8e78f5131b60e7300fb8413f3971b9d53c6098d1559000'),
        'Refresh/Inv51RefreshTrace.lean': (
            '9537a64dcf50d968d2fe5e3b6a012cfade81e3a42851a47952ffe676ae6811a2',
            '72c13262b0e63f6fd42ef9012bed4c2539fd1f1d2653151c4d714468bad51125'),
        'Committed/Inv51Preimages.lean': (
            'aeb3ba98ae05489ba496f1af1f8a7773c0c112e75afbfe34bf4aee0fe0ab904f',
            'b3978d5fa3689e74cedec6e0b08780be0a124d03c565e65690acfffee67eaa62'),
        'Committed/Inv51Committed.lean': (
            '2c6497911d86c12430d04d5c3a952ea51086ae512fd40e856523449b5cc6f4e1',
            '8bb6a2847d936ad09e6f91672df648a4d584de5833441570afe6d3e12c35ec1f'),
    }.items()
}


def digest(data):
    return sha256(data).hexdigest()


def snapshot(repo):
    """Return the one audited snapshot that the listed files are at, if any."""
    sides = set()
    for path, (old, new) in REVISIONS.items():
        current = digest((Path(repo) / path).read_bytes())
        sides.update(side for side, expected in (('old', old), ('new', new)) if current == expected)
    if len(sides) > 1:
        raise SystemExit('INV-51 Lean sources mix the audited old and new documentation snapshots')
    return next(iter(sides), None)


def matches(repo, path, historical, current):
    """Return whether current bytes authenticate against the historical bytes of path."""
    side = snapshot(repo)
    if current == historical:
        return path not in REVISIONS or side != 'new'
    old, new = REVISIONS.get(path, (None, None))
    return side == 'new' and digest(historical) == old and digest(current) == new
