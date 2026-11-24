/// Paper Arena level files (`levels/*.level`, version 2), read by the dedicated server.
/// The format is described in docs/level_format.md: a grid of cells in layers plus objects.
/// The server only needs the objects (spawns, pickups); the grid is read too, for tools.
module paper.levelfile;

import std.conv : to, ConvException;
import std.format : format;
import std.string : splitLines;
import std.math : sqrt;

enum ThingKind { pad, spawn, waypoint, pickup, dummy, sign, model, unknown }

struct Vec3 {
    float x = 0, y = 0, z = 0;
    Vec3 opBinary(string op)(Vec3 o) const if (op == "+" || op == "-") {
        return mixin("Vec3(x " ~ op ~ " o.x, y " ~ op ~ " o.y, z " ~ op ~ " o.z)");
    }
    Vec3 opBinary(string op)(float s) const if (op == "*" || op == "/") {
        return mixin("Vec3(x " ~ op ~ " s, y " ~ op ~ " s, z " ~ op ~ " s)");
    }
    float length() const { return sqrt(x * x + y * y + z * z); }
}

/// One object line. Which fields mean what depends on `kind`.
struct Thing {
    ThingKind kind;
    Vec3 a;                  // position
    Vec3 b;                  // pad launch velocity
    float yaw = 0;           // degrees: spawn, dummy, sign, model
    int team;                // spawn: 0 any, 1 / 2 only that team in team modes
    float width = 2;         // pad footprint x
    float depth = 2;         // pad footprint z
    float scale = 1;         // model
    string text;             // pickup kind, dummy mode, sign text, model file
    string raw;              // the whole line for unknown keywords
}

struct Tile { string surface; string shape; }

struct Level {
    int version_;
    string name = "Untitled";
    float cellW = 1, cellH = 0.5f;
    Vec3 origin;
    int sx, sy, sz;
    char[] cells;            // sx * sy * sz, '.' = air; index (y * sz + z) * sx + x
    Tile[char] palette;
    Thing[] things;

    /// Index of every pickup in file order (the item numbers of the network protocol).
    size_t[] pickupIndices() const {
        size_t[] r;
        foreach (i, ref t; things) if (t.kind == ThingKind.pickup) r ~= i;
        return r;
    }

    char cell(int x, int y, int z) const {
        if (x < 0 || y < 0 || z < 0 || x >= sx || y >= sy || z >= sz) return '.';
        return cells[(y * sz + z) * sx + x];
    }
}

/// Splits a line into tokens: spaces separate, "quoted text" is one token (without the quotes), # starts a comment.
string[] tokenize(const(char)[] line) {
    string[] r;
    size_t i = 0;
    while (i < line.length) {
        auto c = line[i];
        if (c == ' ' || c == '\t' || c == '\r') { i++; continue; }
        if (c == '#') break;
        if (c == '"') {
            auto j = i + 1;
            while (j < line.length && line[j] != '"') j++;
            r ~= line[i + 1 .. j].idup;
            i = j + 1;
            continue;
        }
        auto j = i;
        while (j < line.length && line[j] != ' ' && line[j] != '\t' && line[j] != '\r') j++;
        r ~= line[i .. j].idup;
        i = j;
    }
    return r;
}

/// Parses a level file. A bad line sets `error` (the first one) and is kept as unknown.
Level parseLevel(const(char)[] text, out string error) {
    Level lv;
    auto lines = text.splitLines();
    size_t i = 0;
    while (i < lines.length) {
        auto line = lines[i];
        auto n = i;
        i++;
        auto tk = tokenize(line);
        if (tk.length == 0) continue;
        float f(size_t k) {
            if (k >= tk.length) throw new ConvException("missing value");
            return tk[k].to!float;
        }
        string s(size_t k, string def = "") { return k < tk.length ? tk[k] : def; }
        Vec3 v(size_t k) { return Vec3(f(k), f(k + 1), f(k + 2)); }
        Thing t;
        try {
            switch (tk[0]) {
            case "paper_level": lv.version_ = s(1, "1").to!int; continue;
            case "name": lv.name = s(1, "Untitled"); continue;
            case "cell": lv.cellW = f(1); lv.cellH = f(2); continue;
            case "origin": lv.origin = v(1); continue;
            case "size":
                lv.sx = s(1).to!int; lv.sy = s(2).to!int; lv.sz = s(3).to!int;
                lv.cells = new char[lv.sx * lv.sy * lv.sz];
                lv.cells[] = '.';
                continue;
            case "tile":
                if (tk.length >= 4 && tk[1].length == 1) lv.palette[tk[1][0]] = Tile(tk[2], tk[3]);
                continue;
            case "layer": {
                auto y = s(1).to!int;
                foreach (z; 0 .. lv.sz) {
                    if (i >= lines.length) break;
                    auto row = lines[i];
                    i++;
                    if (y < 0 || y >= lv.sy) continue;
                    foreach (x; 0 .. (row.length < lv.sx ? row.length : lv.sx))
                        lv.cells[(y * lv.sz + z) * lv.sx + x] = row[x];
                }
                continue;
            }
            case "pad":
                t.kind = ThingKind.pad; t.a = v(1); t.b = v(4); t.width = f(7); t.depth = f(8);
                break;
            case "spawn":
                t.kind = ThingKind.spawn; t.a = v(1); t.yaw = f(4);
                t.team = tk.length > 5 ? s(5).to!int : 0;
                break;
            case "waypoint": t.kind = ThingKind.waypoint; t.a = v(1); break;
            case "pickup": t.kind = ThingKind.pickup; t.a = v(1); t.text = s(4, "health"); break;
            case "dummy": t.kind = ThingKind.dummy; t.a = v(1); t.yaw = f(4); t.text = s(5, "normal"); break;
            case "sign": t.kind = ThingKind.sign; t.a = v(1); t.yaw = f(4); t.text = s(5, ""); break;
            case "model":
                t.kind = ThingKind.model; t.text = s(1); t.a = v(2); t.yaw = f(5);
                t.scale = tk.length > 6 ? f(6) : 1;
                break;
            default:
                t.kind = ThingKind.unknown; t.raw = line.idup;
            }
        } catch (ConvException e) {
            if (error.length == 0) error = format("line %s: %s", n + 1, e.msg);
            t = Thing.init;
            t.kind = ThingKind.unknown;
            t.raw = line.idup;
        }
        lv.things ~= t;
    }
    if (lv.version_ != 2 && error.length == 0) error = "not a version 2 level (paper_level 2)";
    return lv;
}

/// FNV-1a 32-bit hash of the level file bytes (the `level_hash` of the network protocol).
uint fnv1a(const(ubyte)[] data) {
    uint h = 2166136261u;
    foreach (b; data) { h ^= b; h *= 16777619u; }
    return h;
}

// ------------------------------------------------------------------------------------------- nav files

struct NavNode { int id; Vec3 pos; }
struct NavLink { int from, to; string kind; float time = 0; }
struct Nav { NavNode[] nodes; NavLink[] links; }

Nav parseNav(const(char)[] text) {
    Nav nav;
    foreach (line; text.splitLines()) {
        auto tk = tokenize(line);
        try {
            if (tk.length >= 5 && tk[0] == "node")
                nav.nodes ~= NavNode(tk[1].to!int, Vec3(tk[2].to!float, tk[3].to!float, tk[4].to!float));
            else if (tk.length >= 4 && tk[0] == "link")
                nav.links ~= NavLink(tk[1].to!int, tk[2].to!int, tk[3], tk.length > 4 ? tk[4].to!float : 0);
        } catch (ConvException) {}
    }
    return nav;
}

unittest {
    string err;
    auto lv = parseLevel("paper_level 2\nname \"Test\"\ncell 1 0.5\norigin 0 0 0\nsize 3 2 2\n" ~
        "tile B brick block\nlayer 0\nBB.\n.B.\n" ~
        "sign 0 2.6 40 180 \"5 m\"\nfoo bar 1\npickup 1 2 3 weapon:mg\nspawn 1 0 1 90\nspawn 2 0 2 0 2\n", err);
    assert(err.length == 0, err);
    assert(lv.name == "Test");
    assert(lv.cell(0, 0, 0) == 'B' && lv.cell(2, 0, 0) == '.' && lv.cell(1, 0, 1) == 'B' && lv.cell(0, 1, 0) == '.');
    assert(lv.palette['B'].surface == "brick");
    assert(lv.things.length == 5);
    assert(lv.things[0].text == "5 m");
    assert(lv.things[1].kind == ThingKind.unknown);
    assert(lv.pickupIndices() == [2]);
    assert(lv.things[3].yaw == 90 && lv.things[3].team == 0);
    assert(lv.things[4].kind == ThingKind.spawn && lv.things[4].team == 2);
}
