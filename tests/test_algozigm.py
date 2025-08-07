from typing import Dict
import json

from algozigm import astar_search

g: Dict = {
    'directed': False,
    'multigraph': False,
    'graph': {},
    'nodes': [
        {'id': 1, "value": 0, "whatever": "a"},
        {'id': 2, "value": 0},
        {'id': 3, "value": 0},
    ],
    'edges': [
        {'reward': -1, 'source': 1, 'target': 2},
        {'reward': -2, 'source': 2, 'target': 1},

        {'reward': -3, 'source': 2, 'target': 3},
        {'reward': -4, 'source': 3, 'target': 2, "whatever": "b"},
    ]
}

def test_astar_search():
    json_graph = json.dumps(g)
    s = astar_search(json_graph, 1, 3, True)
    o = json.loads(s)

    assert o['path'] == [1,2,3,4,5]
    assert o['hops'] == 3
    assert o['cost'] == 22.5
    assert o['success'] == False
