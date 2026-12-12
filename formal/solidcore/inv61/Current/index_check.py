"""Bind the index fee path used by INV-61 to pinned main compiler inputs."""

import importlib.util
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('inv61_index_source', HERE / '../../inv09/check.py')
binding = importlib.util.module_from_spec(spec)
spec.loader.exec_module(binding)

# Full AST bodies, rather than a search for a few arithmetic tokens. In the
# projection a represented, non-aliasing finite tree supplies the parent path;
# the two source loops consume that path root first in both operations.
BODIES = {
    ('CommitmentTree', '_push'): """{
        Node storage node = nodes[id];
        if (node.left == 0) return;
        Node storage left = nodes[node.left];
        Node storage right = nodes[node.right];
        if (node.healthEpoch != 0) {
            if (left.healthEpoch < node.healthEpoch) left.healthEpoch = node.healthEpoch;
            if (right.healthEpoch < node.healthEpoch) right.healthEpoch = node.healthEpoch;
            node.healthEpoch = 0;
        }
        if (node.ethFees != 0) {
            uint256 ethAmount = Math.mulDiv(node.ethFees, left.commitment, node.commitment);
            _addFees(left, ethAmount);
            _addFees(right, node.ethFees - ethAmount);
            node.ethFees = 0;
        }
    }""",
    ('CommitmentTree', '_addFees'): """{
        uint256 ethTotal = uint256(node.ethFees) + ethAmount;
        require(ethTotal <= type(uint128).max, 'Fee budget exceeds token domain');
        node.ethFees = uint128(ethTotal);
    }""",
    ('CommitmentTree', '_touch'): """{
        uint256 cursor = positions[id].node;
        require(cursor != 0, 'Unknown commitment position');
        uint256[MAX_DEPTH] memory path;
        uint256 depth;
        while (nodes[cursor].parent != 0) {
            cursor = nodes[cursor].parent;
            path[depth++] = cursor;
        }
        while (depth != 0) _push(path[--depth]);
    }""",
    ('CommitmentTree', '_preview'): """{
        retired = nodes[leafId].retired;
        uint256[MAX_DEPTH] memory path;
        uint256 depth;
        uint256 cursor = leafId;
        while (nodes[cursor].parent != 0) {
            path[depth++] = cursor;
            cursor = nodes[cursor].parent;
        }
        while (true) {
            Node storage node = nodes[cursor];
            ethFees += node.ethFees;
            if (depth == 0) break;
            uint256 child = path[--depth];
            uint256 leftEth = Math.mulDiv(ethFees, nodes[node.left].commitment, node.commitment);
            ethFees = child == node.left ? leftEth : ethFees - leftEth;
            cursor = child;
        }
    }""",
    ('CommitmentIndex', 'claim'): """{
        _touch(id);
        Position storage position = positions[id];
        Node storage leaf = nodes[position.node];
        if (leaf.retired && !position.retiredRepClaimed) {
            releasedRep = leaf.rep;
            position.retiredRepClaimed = true;
        }
        ethFees = leaf.ethFees;
        leaf.ethFees = 0;
        if (!leaf.retired) commitment = leaf.commitment;
    }""",
    ('CommitmentIndex', 'accountOf'): """{
        Position storage position = positions[id];
        if (position.node == 0) return account;
        Node storage leaf = nodes[position.node];
        account.owner = position.owner;
        account.batch = position.batch;
        account.maxHealthyPrice = leaf.price;
        account.remainingCommitment = leaf.retainedCommitment;
        (bool retired, uint256 ethFees) = _preview(position.node);
        account.ethFees = ethFees;
        if (retired) {
            if (!position.retiredRepClaimed) account.releasedRep = leaf.rep;
        } else {
            account.rep = leaf.rep;
            account.commitment = leaf.commitment;
        }
    }""",
}


def verify(projection):
    for (contract, name), expected in BODIES.items():
        projection.check(projection.body(contract, name), expected)


def main(solc):
    projection = binding.Projection(*binding.production(solc))
    verify(projection)
    projection.layout()
    print('INV-61 index: six complete AST bodies and node layout match main 4e35331bcc')


if __name__ == '__main__':
    main(sys.argv[1])
