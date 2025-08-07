from typing import Dict, Any, Union
import json


# These call the zig functions. User calls below so error checks can be completed.
def _astar_search(graph: str, start: int, goal: int, minimise: bool = True) -> str:
    ...

# Search algorithms which traverse networkx compatible graphs encoded as dicts - specifically a node link graph (see bottom of file).
# They return a dict containing: {'path': List[int], 'hops': int, 'cost': float, 'success': bool}
# Default behaviour is to minimise cost.


# def bfs_search(graph: Dict[str, Union[str, float, int]], start: int, goal: int, minimise: bool = True) -> Dict:
#     """Returns a dict containing: {'path': List[int], 'hops': int, 'cost': float, 'success': bool}.
#        Default behaviour is to minimise cost."""
#     ...
# def dfs_search(graph: Dict[str, Union[str, float, int]], start: int, goal: int, minimise: bool = True) -> Dict:
#     """Returns a dict containing: {'path': List[int], 'hops': int, 'cost': float, 'success': bool}.
#        Default behaviour is to minimise cost."""
#     ...
# def dijkstra_search(graph: Dict[str, Union[str, float, int]], start: int, goal: int, minimise: bool = True) -> Dict:
#     """Returns a dict containing: {'path': List[int], 'hops': int, 'cost': float, 'success': bool}.
#        Default behaviour is to minimise cost."""
#     ...
