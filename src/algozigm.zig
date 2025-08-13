const py = @import("pydust");
const std = @import("std");
const print = @import("std").debug.print;

const root = @This();

// Struct for parsing the graph JSON string.
const G = struct {
    directed: bool,
    multigraph: bool,
    nodes: []struct {
        id: i64,
        value: f64,
    },
    edges: []struct {
        reward: f64,
        source: i64,
        target: i64,
    },
};

fn parse_json(allocator: std.mem.Allocator, graph: []const u8) !std.json.Parsed(G) {
    const parsed = try std.json.parseFromSlice(
        G,
        allocator,
        graph,
        .{ .ignore_unknown_fields = true },
    );
    return parsed;
}

// Modify this once we have the actual values to build into a json string. For now we make sure values pass correctly.
// gpa, best_f.get(path.items[-1]).?, path.items.len, path, path.items[-1] == args.goal
fn build_json_return(allocator: std.mem.Allocator, path_cost: f64, hops: usize, path: std.ArrayList(i64), success: bool) ![]const u8 {
    const v = .{ .path = path.items, .hops = hops, .cost = path_cost, .success = success };
    const jsonString = try std.json.stringifyAlloc(allocator, v, .{});
    return jsonString;
}

// Split out the graph so connections and rewards are more easily accessed through hash maps.
fn split_out_connections_rewards(gpa: std.mem.Allocator, arena: std.mem.Allocator, local_graph: G) !struct { std.AutoHashMap(i64, std.ArrayList(i64)), std.AutoHashMap([2]i64, f64), std.AutoHashMap(i64, f64) } {
    var connections = std.AutoHashMap(i64, std.ArrayList(i64)).init(gpa);
    var rewards = std.AutoHashMap([2]i64, f64).init(gpa);
    var values = std.AutoHashMap(i64, f64).init(gpa);
    // Use the list of nodes to add entries into the connections map for each node and init the arraylists.
    // There should be no duplicate node ids.
    for (local_graph.nodes) |n| {
        const c_response = try connections.getOrPut(n.id);
        const v_response = try values.getOrPut(n.id);
        if (c_response.found_existing) {
            std.debug.print("ERROR: Duplicate node {d} found during hash map creation.", .{n.id});
            std.process.exit(1);
        }
        if (v_response.found_existing) {
            std.debug.print("ERROR: Duplicate node {d} found during hash map creation.", .{n.id});
            std.process.exit(1);
        }
        c_response.value_ptr.* = std.ArrayList(i64).init(arena);
        v_response.value_ptr.* = n.value;
    }

    // Cycle through the edges and populate the connections and rewards hashmaps
    for (local_graph.edges) |e| {
        const con_response = try connections.getOrPut(e.source);
        const r_response = try rewards.getOrPut([_]i64{ e.source, e.target });

        // Check for error conditions
        if (!con_response.found_existing) {
            std.debug.print("ERROR: Node {d} found in edges but is not in the nodes list.", .{e.source});
            std.process.exit(1);
        }
        if (r_response.found_existing) {
            std.debug.print("ERROR: Edge {d}->{d} duplicated in the edges list.", .{ e.source, e.target });
            std.process.exit(1);
        }

        // Add data to edges
        try con_response.value_ptr.append(e.target);
        r_response.value_ptr.* = e.reward;
    }

    return .{ connections, rewards, values };
}

// Cost and comparison function for ordered queue used in A*
const Context = struct {
    minimise: bool,
};

const cost = struct { node: i64, f: f64, g: f64, h: f64 };
fn costCompare(context: Context, a: cost, b: cost) std.math.Order {
    if (context.minimise) {
        return std.math.order(a.f, b.f);
    }
    return std.math.order(a.f, b.f).invert();
}

fn in_hashmap(node: i64, hashmap: std.AutoHashMap(i64, f64)) bool {
    var in: bool = false;
    var iter = hashmap.keyIterator();
    while (iter.next()) |cn| {
        if (node == cn.*) {
            in = true;
            break;
        }
    }
    return in;
}

fn in_list(node: i64, list: std.ArrayList(i64)) bool {
    var in: bool = false;
    for (list.items) |cn| {
        if (node == cn) {
            in = true;
            break;
        }
    }
    return in;
}

fn in_queue(node: i64, list: std.PriorityQueue(cost, Context, costCompare)) bool {
    var in: bool = false;
    for (list.items) |cn| {
        if (node == cn.node) {
            in = true;
            break;
        }
    }
    return in;
}

pub fn _astar_search(args: struct { graph: py.PyString(root), start: i64, goal: i64, minimise: bool }) !py.PyString(root) {
    print("We want to start at {d} and get to {d}. Cost minimisation is {}.\n", .{ args.start, args.goal, args.minimise });

    // Set the main allocator.
    var general_purpose_allocator: std.heap.GeneralPurposeAllocator(.{}) = .init;
    const gpa = general_purpose_allocator.allocator();

    // Convert the json into a struct
    const parsed = try parse_json(gpa, try args.graph.asSlice());
    defer parsed.deinit();
    const local_graph = parsed.value;

    // Send the new struct to build hashmaps for the connections and rewards.
    //Memory
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator); // For arraylists in the hashmaps. Allows deinit locally here.
    defer arena.deinit();
    const arena_allocator = arena.allocator();
    // Hashmaps
    var connections, var g_costs, var h_costs = try split_out_connections_rewards(gpa, arena_allocator, local_graph);
    defer connections.deinit();
    defer g_costs.deinit();
    defer h_costs.deinit();

    // Set up A* variables such as queue and closed list.
    const context = Context{ .minimise = args.minimise };
    var pq = std.PriorityQueue(cost, Context, costCompare).init(gpa, context);
    defer pq.deinit();
    var closed_list = std.ArrayList(i64).init(gpa);
    defer closed_list.deinit();
    var best_f = std.AutoHashMap(i64, f64).init(gpa);
    defer best_f.deinit();
    var parents = std.AutoHashMap(i64, i64).init(gpa);
    defer parents.deinit();
    var path = std.ArrayList(i64).init(gpa);
    defer path.deinit();

    var current_node = args.start;
    try parents.put(args.start, -1); // Set the first parent.
    try pq.add(.{ .node = args.start, .f = 0, .g = 0, .h = 0 });
    try best_f.put(args.start, 0);

    while (pq.count() > 0) {
        // Pop from the open list until we find a node not in the closed list.
        const next_node = pq.remove();
        current_node = next_node.node;

        // Goal found, stop looking.
        if (current_node == args.goal) {
            break;
        }

        // Not goal so let's see if we can find it in the closed list.
        if (in_list(current_node, closed_list)) {
            continue;
        }
        try closed_list.append(current_node);

        // Expand the node
        var expanded_nodes = std.ArrayList(i64).init(gpa);
        defer expanded_nodes.deinit();
        expanded_nodes = connections.get(current_node).?;

        // Cycle through the expanded nodes and skip if in the closed list
        for (expanded_nodes.items) |on| {
            if (in_list(on, closed_list)) {
                continue;
            }

            const new_g: f64 = next_node.g + g_costs.get([2]i64{ current_node, on }).?;
            const new_h: f64 = h_costs.get(on).?;
            if (!in_hashmap(on, best_f) or
                (new_g + new_h < best_f.get(on).? and args.minimise) or
                (new_g + new_h > best_f.get(on).? and !args.minimise))
            {
                try pq.add(.{ .node = on, .f = new_g + new_h, .g = new_g, .h = new_h });
                try best_f.put(on, new_g + new_h);
                try parents.put(on, current_node);
            }
        }
    }

    // Find the path
    while (current_node != -1) {
        try path.append(current_node);
        current_node = parents.get(current_node).?;
    }

    const iters: usize = @divFloor(path.items.len, 2);
    for (0..iters) |i| {
        const j = path.items.len - i - 1;
        const tmp = path.items[i];
        path.items[i] = path.items[j];
        path.items[j] = tmp;
    }

    const returnString: []const u8 = try build_json_return(gpa, best_f.get(path.items[path.items.len - 1]).?, path.items.len, path, path.items[path.items.len - 1] == args.goal);
    defer gpa.free(returnString);

    return py.PyString(root).create(returnString);
}

comptime {
    py.rootmodule(@This());
}

// ////////////////////////////////////////////
// TESTS

const g =
    \\{"directed": false,
    \\ "multigraph": false,
    \\ "graph": {},
    \\ "nodes": [
    \\     {"id": 1, "value": 0},
    \\     {"id": 2, "value": 1},
    \\     {"id": 3, "value": 2, "whatever": "b"}
    \\ ],
    \\ "edges": [
    \\     {"reward": -1, "source": 1, "target": 2},
    \\     {"reward": -2, "source": 2, "target": 1},
    \\     {"reward": -3, "source": 2, "target": 3},
    \\     {"reward": -4, "source": 3, "target": 2, "whatever": "b"}
    \\ ]}
;

test "parse json" {
    const p = try parse_json(std.testing.allocator, g);
    defer p.deinit();
    const l = p.value;

    try std.testing.expectEqual(2, l.nodes[1].id);
    try std.testing.expectEqual(-3, l.edges[2].reward);
    try std.testing.expectEqual(2, l.edges[3].target);
    try std.testing.expectEqual(false, l.multigraph);
}

test "build json" {
    var path = std.ArrayList(i64).init(std.testing.allocator);
    defer path.deinit();
    try path.appendSlice(&[5]i64{ 1, 2, 3, 4, 5 });
    const json_string = try build_json_return(std.testing.allocator, 2.25e1, 3, path, false);
    defer std.testing.allocator.free(json_string);

    const expected =
        \\{"path":[1,2,3,4,5],"hops":3,"cost":2.25e1,"success":false}
    ;
    // std.debug.print("Type of expected: {} and json_string: {}", .{@TypeOf(expected), @TypeOf(json_string)});
    try std.testing.expectEqualSlices(u8, expected, json_string);
}

test "connections and rewards" {

    // Convert the json into a struct
    const parsed = try parse_json(std.testing.allocator, g);
    defer parsed.deinit();
    const local_graph = parsed.value;

    // Send the new struct to build hashmaps for the connections and rewards.
    // const page_allocator = std.heap.page_allocator;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    const arena_allocator = arena.allocator();
    defer arena.deinit();

    var connections, var rewards, var values = try split_out_connections_rewards(std.testing.allocator, arena_allocator, local_graph);
    defer connections.deinit();
    defer rewards.deinit();
    defer values.deinit();

    try std.testing.expect(rewards.get(.{ 1, 2 }) == -1);
    try std.testing.expect(rewards.get(.{ 3, 2 }) == -4);

    try std.testing.expect(connections.get(1).?.items[0] == 2);
}
