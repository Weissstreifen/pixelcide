/// Paper Arena level files (`levels/*.level`), shared by the server and the level editor.
/// The format is described in docs/level_format.md. Unknown lines are kept verbatim.
module paper.levelfile;

import std.conv : to, ConvException;
import std.format : format;
import std.string : strip, splitLines, indexOf;
import std.math : sqrt, sin, cos, PI, isNaN;

enum ThingKind { box, ramp, pad, spawn, waypoint, pickup, dummy, sign, unknown }

struct Vec3 {
    float x = 0, y = 0, z = 0;
    Vec3 opBinary(string op)(Vec3 o) const if (op == "+" || op == "-") {
        return mixin("Vec3(x " ~ op ~ " o.x, y " ~ op ~ " o.y, z " ~ op ~ " o.z)");
    }
    Vec3 opBinary(string op)(float s) const if (op == "*" || op == "/") {
        return mixin("Vec3(x " ~ op ~ " s, y " ~ op ~ " s, z " ~ op ~ " s)");
    }
    float dot(Vec3 o) const { return x * o.x + y * o.y + z * o.z; }
    Vec3 cross(Vec3 o) const { return Vec3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x); }
    float length() const { return sqrt(dot(this)); }
    Vec3 normalized() const { auto l = length(); return l > 1e-6f ? this / l : Vec3(0, 0, 0); }
}

/// One line of a level. Which fields mean what depends on `kind` (see the comments).
struct Thing {
    ThingKind kind;
    Vec3 a;                  // box center, ramp start, pad/spawn/waypoint/pickup/dummy/sign position
    Vec3 b;                  // box size, ramp end, pad launch velocity
    float yaw = 0;           // degrees: box, spawn, dummy, sign
    float width = 2;         // ramp width, pad footprint x
    float depth = 2;         // pad footprint z
    float thickness = 0.4f;  // ramp thickness
    string surface = "floor"; // box, ramp
    string text;             // pickup kind, dummy mode, sign text
    string raw;              // the whole line for unknown keywords
}

struct Level {
    string name = "Untitled";
    Thing[] things;

    /// Index of every pickup in file order (the item numbers of the network protocol).
    size_t[] pickupIndices() const {
        size_t[] r;
        foreach (i, ref t; things) if (t.kind == ThingKind.pickup) r ~= i;
        return r;
    }
}

/// Oriented box of a box or ramp: center, half extents and the three local axes (unit vectors).
struct OrientedBox { Vec3 center, half, ax, ay, az; }

OrientedBox orientedBox(ref const Thing t) {
    OrientedBox o;
    if (t.kind == ThingKind.ramp) {
        auto d = t.b - t.a;
        auto len = d.length();
        auto fwd = len > 1e-6f ? d / len : Vec3(0, 0, -1);
        auto side = fwd.cross(Vec3(0, 1, 0)).normalized();
        if (side.length() < 0.5f) side = Vec3(1, 0, 0); // vertical ramp
        auto up = side.cross(fwd).normalized();
        o.ax = side; o.ay = up; o.az = fwd * -1;
        o.half = Vec3(t.width * 0.5f, t.thickness * 0.5f, len * 0.5f);
        o.center = (t.a + t.b) * 0.5f - up * (t.thickness * 0.5f);
    } else {
        auto r = t.yaw * PI / 180.0;
        // Godot Basis.from_euler((0, yaw, 0)): x = (cos, 0, -sin), z = (sin, 0, cos)
        o.ax = Vec3(cast(float) cos(r), 0, cast(float) -sin(r));
        o.ay = Vec3(0, 1, 0);
        o.az = Vec3(cast(float) sin(r), 0, cast(float) cos(r));
        o.center = t.a;
        o.half = t.kind == ThingKind.pad ? Vec3(t.width * 0.5f, 0.05f, t.depth * 0.5f) : t.b * 0.5f;
        if (t.kind == ThingKind.pad) o.center = t.a + Vec3(0, 0.05f, 0);
    }
    return o;
}

/// The 8 corners of an oriented box.
Vec3[8] corners(ref const OrientedBox o) {
    Vec3[8] c;
    foreach (i; 0 .. 8) {
        float sx = (i & 1) ? 1 : -1, sy = (i & 2) ? 1 : -1, sz = (i & 4) ? 1 : -1;
        c[i] = o.center + o.ax * (sx * o.half.x) + o.ay * (sy * o.half.y) + o.az * (sz * o.half.z);
    }
    return c;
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

/// Parses a level file. On a bad line, `error` says which one and the line is kept as unknown.
Level parseLevel(const(char)[] text, out string error) {
    Level lv;
    foreach (n, line; text.splitLines()) {
        auto tk = tokenize(line);
        if (tk.length == 0) continue;
        float f(size_t k) {
            if (k >= tk.length) throw new ConvException("missing value");
            return tk[k].to!float;
        }
        string s(size_t k, string def = "") { return k < tk.length ? tk[k] : def; }
        Thing t;
        try {
            switch (tk[0]) {
            case "paper_level": continue;
            case "name": lv.name = s(1, "Untitled"); continue;
            case "box":
                t.kind = ThingKind.box;
                t.a = Vec3(f(1), f(2), f(3)); t.b = Vec3(f(4), f(5), f(6));
                t.yaw = f(7); t.surface = s(8, "floor");
                break;
            case "ramp":
                t.kind = ThingKind.ramp;
                t.a = Vec3(f(1), f(2), f(3)); t.b = Vec3(f(4), f(5), f(6));
                t.width = f(7); t.thickness = f(8); t.surface = s(9, "metal");
                break;
            case "pad":
                t.kind = ThingKind.pad;
                t.a = Vec3(f(1), f(2), f(3)); t.b = Vec3(f(4), f(5), f(6));
                t.width = f(7); t.depth = f(8); t.surface = "pad";
                break;
            case "spawn":
                t.kind = ThingKind.spawn; t.a = Vec3(f(1), f(2), f(3)); t.yaw = f(4);
                break;
            case "waypoint":
                t.kind = ThingKind.waypoint; t.a = Vec3(f(1), f(2), f(3));
                break;
            case "pickup":
                t.kind = ThingKind.pickup; t.a = Vec3(f(1), f(2), f(3)); t.text = s(4, "health");
                break;
            case "dummy":
                t.kind = ThingKind.dummy; t.a = Vec3(f(1), f(2), f(3)); t.yaw = f(4); t.text = s(5, "normal");
                break;
            case "sign":
                t.kind = ThingKind.sign; t.a = Vec3(f(1), f(2), f(3)); t.yaw = f(4); t.text = s(5, "");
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
    return lv;
}

/// A number the way level files write it: up to 3 decimals, no trailing zeros.
string num(float v) {
    auto s = format("%.3f", v);
    while (s.length && s[$ - 1] == '0') s = s[0 .. $ - 1];
    if (s.length && s[$ - 1] == '.') s = s[0 .. $ - 1];
    if (s == "-0" || s.length == 0) s = "0";
    return s;
}

string thingLine(ref const Thing t) {
    alias n = num;
    string v(Vec3 p) { return n(p.x) ~ " " ~ n(p.y) ~ " " ~ n(p.z); }
    final switch (t.kind) {
    case ThingKind.box: return "box " ~ v(t.a) ~ " " ~ v(t.b) ~ " " ~ n(t.yaw) ~ " " ~ t.surface;
    case ThingKind.ramp: return "ramp " ~ v(t.a) ~ " " ~ v(t.b) ~ " " ~ n(t.width) ~ " " ~ n(t.thickness) ~ " " ~ t.surface;
    case ThingKind.pad: return "pad " ~ v(t.a) ~ " " ~ v(t.b) ~ " " ~ n(t.width) ~ " " ~ n(t.depth);
    case ThingKind.spawn: return "spawn " ~ v(t.a) ~ " " ~ n(t.yaw);
    case ThingKind.waypoint: return "waypoint " ~ v(t.a);
    case ThingKind.pickup: return "pickup " ~ v(t.a) ~ " " ~ t.text;
    case ThingKind.dummy: return "dummy " ~ v(t.a) ~ " " ~ n(t.yaw) ~ " " ~ t.text;
    case ThingKind.sign: return "sign " ~ v(t.a) ~ " " ~ n(t.yaw) ~ " \"" ~ t.text ~ "\"";
    case ThingKind.unknown: return t.raw;
    }
}

string writeLevel(ref const Level lv) {
    string r = "paper_level 1\nname \"" ~ lv.name ~ "\"\n";
    foreach (ref t; lv.things) r ~= thingLine(t) ~ "\n";
    return r;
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
    auto lv = parseLevel("paper_level 1\nname \"Test\"\nbox 0 -0.5 0 66 1 66 0 floor\n" ~
        "sign 0 2.6 40 180 \"5 m\"\nfoo bar 1\npickup 1 2 3 weapon:mg\n", err);
    assert(err.length == 0);
    assert(lv.name == "Test");
    assert(lv.things.length == 4);
    assert(lv.things[1].text == "5 m");
    assert(lv.things[2].kind == ThingKind.unknown);
    assert(lv.pickupIndices() == [3]);
    auto again = parseLevel(writeLevel(lv), err);
    assert(writeLevel(again) == writeLevel(lv));
    assert(num(1.5f) == "1.5" && num(-0.0001f) == "0" && num(10) == "10");
}
