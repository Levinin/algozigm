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
fn build_json_return(allocator: std.mem.Allocator, local_graph: G) ![]const u8 {
    const v = .{ .path = &[_]i64{ 1, 2, 3, 4, 5 }, .hops = 3, .cost = 22.5, .success = local_graph.directed };
    const jsonString = try std.json.stringifyAlloc(allocator, v, .{});
    return jsonString;
}

// Split out the graph so connections and rewards are more easily accessed through hash maps.
fn split_out_connections_rewards(gpa: std.mem.Allocator, arena: std.mem.Allocator, local_graph: G) !struct { std.AutoHashMap(i64, std.ArrayList(i64)), std.AutoHashMap([2]i64, f64) } {
    var connections = std.AutoHashMap(i64, std.ArrayList(i64)).init(gpa);
    var rewards = std.AutoHashMap([2]i64, f64).init(gpa);
    // Use the list of nodes to add entries into the connections map for each node and init the arraylists.
    // There should be no duplicate node ids.
    for (local_graph.nodes) |n| {
        const response = try connections.getOrPut(n.id);
        if (response.found_existing) {
            std.debug.print("ERROR: Duplicate node {d} found during hash map creation.", .{n.id});
            std.process.exit(1);
        }
        // const al = try arena.create(std.ArrayList(i64));
        // response.value_ptr.* = al;
        response.value_ptr.* = std.ArrayList(i64).init(arena);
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

    return .{ connections, rewards };
}

pub fn _astar_search(args: struct { graph: py.PyString(root), start: i64, goal: i64, minimise: bool }) !py.PyString(root) {
    print("We want to start at {d} .", .{args.start});

    // Set the main allocator.
    var general_purpose_allocator: std.heap.GeneralPurposeAllocator(.{}) = .init;
    const gpa = general_purpose_allocator.allocator();

    // Convert the json into a struct
    const parsed = try parse_json(gpa, try args.graph.asSlice());
    defer parsed.deinit();
    const local_graph = parsed.value;

    // Send the new struct to build hashmaps for the connections and rewards.
    //Memory
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator); // For arraylists in the hashmaps. Allows deinit locally.
    const arena_allocator = arena.allocator();
    defer arena.deinit();
    // Hashmaps
    var connections, var rewards = try split_out_connections_rewards(gpa, arena_allocator, local_graph);
    defer connections.deinit();
    defer rewards.deinit();

    const returnString: []const u8 = try build_json_return(gpa, local_graph);
    defer gpa.free(returnString);

    return py.PyString(root).create(returnString);
}

comptime {
    py.rootmodule(@This());
}

// ////////////////////////////////////////////

// TESTS
test "parse json" {
    const g =
        \\{"directed": false,
        \\ "multigraph": false,
        \\ "graph": {},
        \\ "nodes": [
        \\     {"id": 1},
        \\     {"id": 2},
        \\     {"id": 3}
        \\ ],
        \\ "edges": [
        \\     {"reward": -1, "source": 1, "target": 2},
        \\     {"reward": -2, "source": 2, "target": 1},
        \\     {"reward": -3, "source": 2, "target": 3},
        \\     {"reward": -4, "source": 3, "target": 2}
        \\ ]}
    ;

    const p = try parse_json(std.testing.allocator, g);
    defer p.deinit();
    const l = p.value;

    try std.testing.expectEqual(2, l.nodes[1].id);
    try std.testing.expectEqual(-3, l.edges[2].reward);
    try std.testing.expectEqual(2, l.edges[3].target);
    try std.testing.expectEqual(false, l.multigraph);
}

test "build json" {
    const g =
        \\{"directed": false,
        \\ "multigraph": false,
        \\ "graph": {},
        \\ "nodes": [
        \\     {"id": 1},
        \\     {"id": 2},
        \\     {"id": 3}
        \\ ],
        \\ "edges": [
        \\     {"reward": -1, "source": 1, "target": 2},
        \\     {"reward": -2, "source": 2, "target": 1},
        \\     {"reward": -3, "source": 2, "target": 3},
        \\     {"reward": -4, "source": 3, "target": 2}
        \\ ]}
    ;

    const p = try parse_json(std.testing.allocator, g);
    defer p.deinit();
    const l = p.value;

    const json_string = try build_json_return(std.testing.allocator, l);
    defer std.testing.allocator.free(json_string);

    const expected =
        \\{"path":[1,2,3,4,5],"hops":3,"cost":2.25e1,"success":false}
    ;
    // std.debug.print("Type of expected: {} and json_string: {}", .{@TypeOf(expected), @TypeOf(json_string)});
    try std.testing.expectEqualSlices(u8, expected, json_string);
}

test "connections and rewards" {
    const g =
        \\{"directed": false,
        \\ "multigraph": false,
        \\ "graph": {},
        \\ "nodes": [
        \\     {"id": 1},
        \\     {"id": 2},
        \\     {"id": 3}
        \\ ],
        \\ "edges": [
        \\     {"reward": -1, "source": 1, "target": 2},
        \\     {"reward": -2, "source": 2, "target": 1},
        \\     {"reward": -3, "source": 2, "target": 3},
        \\     {"reward": -4, "source": 3, "target": 2}
        \\ ]}
    ;

    // Convert the json into a struct
    const parsed = try parse_json(std.testing.allocator, g);
    defer parsed.deinit();
    const local_graph = parsed.value;

    // Send the new struct to build hashmaps for the connections and rewards.
    // const page_allocator = std.heap.page_allocator;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    const arena_allocator = arena.allocator();
    defer arena.deinit();

    var connections, var rewards = try split_out_connections_rewards(std.testing.allocator, arena_allocator, local_graph);
    defer connections.deinit();
    defer rewards.deinit();

    try std.testing.expect(rewards.get(.{ 1, 2 }) == -1);
    try std.testing.expect(rewards.get(.{ 3, 2 }) == -4);

    try std.testing.expect(connections.get(1).?.items[0] == 2);
}
