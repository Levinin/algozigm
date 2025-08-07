from typing import Dict, Any
import json

from ._lib import _astar_search


def astar_search(graph: str, start: int, goal: int, minimise: bool = True) -> str:
    """Requires graph in node link JSON format from `nx.node_link_data(G)`, start node id and goal node id.
       Returns an json string containing: path: List[int], hops: int, cost: float, success: bool}.
       Default behaviour is to minimise cost.
       The graph must contain the following fields, other fields will be ignored.
       Node ids must be integers. Rewards are treated as float values.
       graph: Dict = {
           'directed': False,
           'multigraph': False,
           'graph': {},
           'nodes': [
               {'id': 1},
               {'id': 2},
               {'id': 3},
           ],
           'edges': [
               {'reward': -1, 'source': 1, 'target': 2},
               {'reward': -1, 'source': 2, 'target': 1},

               {'reward': 10, 'source': 2, 'target': 3},
               {'reward': -1, 'source': 3, 'target': 2},
           ]
       }"""

    # Perform some error checks here to make sure the JSON is appropriate.
    print("Starting A-Star Search.")
    try:
        j: Dict = json.loads(graph)
    except:
        print("The json is malformed, please check the string format and try again.")
        exit(1)

    assert j.get('directed', None) is not None, "ERROR: The JSON graph is missing the directed bool."
    assert j.get('multigraph', None) is not None, "ERROR: The JSON graph is missing the multigraph bool."
    assert j.get('nodes', None) is not None, "ERROR: The JSON graph has no nodes."
    assert j.get('edges', None) is not None, "ERROR: The JSON graph has no edges."

    assert len(j.get('nodes')) > 2, "ERROR: Not enough nodes in graph."
    assert len(j.get('edges')) >= len(j.get('nodes')), "ERROR: Fewer edges than nodes in graph."

    for n in j.get('nodes', []):
        assert any([k == 'id' for k, v in n.items()]), f"ERROR: Malformed id label {n}."
        assert any([k == 'value' for k, v in n.items()]), f"ERROR: Malformed id label {n}."
        assert all([isinstance(v, int) or k not in ['id', 'value'] for k, v in n.items()]), f"ERROR: Non int node id in graph {n}. Change to int and try again."

    for e in j.get('edges', []):
        assert any([k == 'reward' for k, v in e.items()]), f"ERROR: Malformed edge {e}."
        assert any([k == 'source' for k, v in e.items()]), f"ERROR: Malformed edge {e}."
        assert any([k == 'target' for k, v in e.items()]), f"ERROR: Malformed edge {e}."
        assert all([isinstance(v, int) or k not in ['reward', 'source', 'target'] for k, v in e.items()]), f"ERROR: Non integer value in graph {e}. Change to int and try again."

    return _astar_search(graph, start, goal, minimise)
