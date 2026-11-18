/// The views of the level: Top (X/Z), Front (X/Y), Side (Z/Y) and a 3D preview, with their grids, the things, the
/// selection with its handles, and the mouse: selecting, moving, resizing, creating, panning and zooming.
module views;

import parin;
import parin_kit.core.tool;
import rl = parin.bindings.rl;
import paper.levelfile : Level, Thing, ThingKind, P3 = Vec3, orientedBox, OrientedBox, corners, num;
import leveldoc;
static import std.math;
import std.algorithm.sorting : sort;

enum ViewKind : ubyte { top, front, side, iso }

immutable IStr[4] viewNames = ["Top  X/Z", "Front  X/Y", "Side  Z/Y", "3D"];

struct View {
    Vec2 center;     /// The plane point in the middle of the area.
    float zoom = 8;  /// Screen pixels per meter.
    Rect area;
}

View[4] views;

/// The tools of the toolbar.
enum Tool : ubyte { select, box, ramp, pad, spawn, waypoint, pickup, dummy, sign }

immutable IStr[Tool.max + 1] toolNames = ["Select", "Box", "Ramp", "Pad", "Spawn", "Waypoint", "Pickup", "Dummy", "Sign"];

Tool tool;
bool isGridVisible = true;
bool isSnapping = true;
float gridSnap = 0.5f;
bool isNavVisible = true;
bool isIsoVisible = true;
bool needsFit = true;

/// Where new things go: the bottom and height of new boxes and ramps (Top view), and the third coordinate of things
/// drawn in the Front and Side views.
float workBase = 0;
float workHeight = 2;
P3 workPoint;
string lastSurface = "brick";
string lastPickup = "health";

int hoveredView = -1;   /// The view under the mouse, -1 for none.
Vec2 hoveredPlane;      /// The mouse in the plane of that view.
int hoveredThing = -1;  /// The thing a click would select.

// ---------------------------------------------------------------------------------------------------------------------
// Projection.

/// A world point in the 2D plane of a view (x right, y down on screen).
Vec2 toPlane(ViewKind kind, P3 p) {
    final switch (kind) {
        case ViewKind.top: return Vec2(p.x, p.z);
        case ViewKind.front: return Vec2(p.x, -p.y);
        case ViewKind.side: return Vec2(-p.z, -p.y);
        case ViewKind.iso: return Vec2((p.x - p.z) * 0.8660254f, (p.x + p.z) * 0.5f - p.y);
    }
}

/// A plane point of a view as a world point, with the coordinate the view doesn't show taken from `keep`.
P3 toWorld(ViewKind kind, Vec2 q, P3 keep) {
    final switch (kind) {
        case ViewKind.top: return P3(q.x, keep.y, q.y);
        case ViewKind.front: return P3(q.x, -q.y, keep.z);
        case ViewKind.side: return P3(keep.x, -q.y, -q.x);
        case ViewKind.iso: return keep;
    }
}

/// How near a point is to the viewer of a view.
float depthOf(ViewKind kind, P3 p) {
    final switch (kind) {
        case ViewKind.top: return p.y;
        case ViewKind.front: return p.z;
        case ViewKind.side: return p.x;
        case ViewKind.iso: return p.x + p.y + p.z;
    }
}

Vec2 toScreen(int v, P3 p) {
    return views[v].area.centerPoint + (toPlane(cast(ViewKind) v, p) - views[v].center) * views[v].zoom;
}

Vec2 planeToScreen(int v, Vec2 q) {
    return views[v].area.centerPoint + (q - views[v].center) * views[v].zoom;
}

Vec2 screenToPlane(int v, Vec2 s) {
    return views[v].center + (s - views[v].area.centerPoint) / views[v].zoom;
}

float snapped(float value) {
    if (!isSnapping) return roundTo3(value);
    return roundTo3(cast(float) std.math.round(value / gridSnap) * gridSnap);
}

Vec2 snapped(Vec2 q) {
    return Vec2(snapped(q.x), snapped(q.y));
}

/// The text of the hovered point, like "x 3.5  z -2".
IStr cursorText() {
    if (hoveredView < 0 || hoveredView == ViewKind.iso) return "";
    auto q = hoveredPlane;
    final switch (cast(ViewKind) hoveredView) {
        case ViewKind.top: return "x {}  z {}".fmt(num(q.x), num(q.y));
        case ViewKind.front: return "x {}  y {}".fmt(num(q.x), num(-q.y));
        case ViewKind.side: return "z {}  y {}".fmt(num(-q.x), num(-q.y));
        case ViewKind.iso: return "";
    }
}

// ---------------------------------------------------------------------------------------------------------------------
// Layout and fitting.

/// Splits the canvas into the views: Top over Front, the 3D preview over Side (or Top across the top without it).
void layoutViews(Rect canvas) {
    auto gap = 1.0f;
    auto halfW = ((canvas.w - gap) / 2).floor();
    auto halfH = ((canvas.h - gap) / 2).floor();
    auto right = canvas.x + halfW + gap;
    auto bottom = canvas.y + halfH + gap;
    auto restW = canvas.w - halfW - gap;
    auto restH = canvas.h - halfH - gap;
    if (isIsoVisible) {
        views[ViewKind.top].area = Rect(canvas.x, canvas.y, halfW, halfH);
        views[ViewKind.iso].area = Rect(right, canvas.y, restW, halfH);
    } else {
        views[ViewKind.top].area = Rect(canvas.x, canvas.y, canvas.w, halfH);
        views[ViewKind.iso].area = Rect();
    }
    views[ViewKind.front].area = Rect(canvas.x, bottom, halfW, restH);
    views[ViewKind.side].area = Rect(right, bottom, restW, restH);
}

/// Fits every view to the whole level.
void fitViews() {
    foreach (v; 0 .. 4) fitView(v, false);
}

/// Fits a view to the level, or to the selection.
void fitView(int v, bool isSelectionOnly) {
    auto kind = cast(ViewKind) v;
    auto low = Vec2(float.max), high = Vec2(-float.max);
    auto isAny = false;
    foreach (i, ref t; things) {
        if (isSelectionOnly && !isSelected(cast(int) i)) continue;
        if (t.kind == ThingKind.unknown) continue;
        foreach (c; thingCorners(t)) {
            auto q = toPlane(kind, c);
            low = Vec2(min(low.x, q.x), min(low.y, q.y));
            high = Vec2(max(high.x, q.x), max(high.y, q.y));
            isAny = true;
        }
    }
    if (!isAny) {
        low = Vec2(-16, -16);
        high = Vec2(16, 16);
    }
    auto size = Vec2(max(high.x - low.x, 4.0f), max(high.y - low.y, 4.0f));
    auto area = views[v].area;
    views[v].center = (low + high) * 0.5f;
    if (area.w > 0 && area.h > 0) views[v].zoom = clamp(min(area.w / (size.x * 1.1f), area.h / (size.y * 1.1f)), 0.5f, 400.0f);
}

void zoomViews(float pixelsPerMeter) {
    foreach (ref view; views) view.zoom = pixelsPerMeter;
}

// ---------------------------------------------------------------------------------------------------------------------
// Drawing helpers.

private void triangle(Vec2 a, Vec2 b, Vec2 c, Rgba color) {
    auto cross = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);
    if (cross > 0) rl.DrawTriangle(a, c, b, color);
    else rl.DrawTriangle(a, b, c, color);
}

private void fillConvex(const(Vec2)[] points, Rgba color) {
    foreach (i; 1 .. cast(int) points.length - 1) triangle(points[0], points[i], points[i + 1], color);
}

/// The convex hull of points (monotone chain), counter-clockwise.
Vec2[] convexHull(const(Vec2)[] input) {
    auto points = input.dup;
    points.sort!((a, b) => a.x < b.x || (a.x == b.x && a.y < b.y));
    if (points.length < 3) return points;
    static float cross(Vec2 o, Vec2 a, Vec2 b) {
        return (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x);
    }
    Vec2[] hull;
    foreach (p; points) {
        while (hull.length >= 2 && cross(hull[$ - 2], hull[$ - 1], p) <= 0) hull = hull[0 .. $ - 1];
        hull ~= p;
    }
    auto lower = hull.length + 1;
    foreach_reverse (p; points[0 .. $ - 1]) {
        while (hull.length >= lower && cross(hull[$ - 2], hull[$ - 1], p) <= 0) hull = hull[0 .. $ - 1];
        hull ~= p;
    }
    return hull[0 .. $ - 1];
}

private bool insideConvex(const(Vec2)[] hull, Vec2 p) {
    if (hull.length < 3) return false;
    auto sign = 0;
    foreach (i; 0 .. hull.length) {
        auto a = hull[i], b = hull[(i + 1) % hull.length];
        auto cross = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x);
        auto s = cross > 0 ? 1 : (cross < 0 ? -1 : 0);
        if (s == 0) continue;
        if (sign == 0) sign = s;
        else if (s != sign) return false;
    }
    return true;
}

private float hullArea(const(Vec2)[] hull) {
    auto area = 0.0f;
    foreach (i; 0 .. hull.length) {
        auto a = hull[i], b = hull[(i + 1) % hull.length];
        area += a.x * b.y - b.x * a.y;
    }
    return abs(area) * 0.5f;
}

/// Draws a surface texture tiled over a rotated rectangle: `uv` is the top left in meters, 8 pixels to the meter.
private void drawTiled(Tex* sprite, Vec2 center, Vec2 size, Vec2 sizeMeters, float rotation, Vec2 uv, Rgba tint) {
    if (size.x < 0.5f || size.y < 0.5f) return;
    auto source = Rect(uv.x * 8, uv.y * 8, sizeMeters.x * 8, sizeMeters.y * 8);
    rl.DrawTexturePro(sprite.texture, source, Rect(center, size), size * 0.5f, rotation, tint);
}

private Rgba withAlpha(Rgba c, ubyte a) {
    return Rgba(c.r, c.g, c.b, a);
}

private Rgba shade(Rgba c, float f) {
    return Rgba(cast(ubyte) clamp(c.r * f, 0.0f, 255.0f), cast(ubyte) clamp(c.g * f, 0.0f, 255.0f), cast(ubyte) clamp(c.b * f, 0.0f, 255.0f), c.a);
}

private void line(Vec2 a, Vec2 b, Rgba color, float thickness = 1) {
    drawLine(a, b, color, thickness);
}

private void arrow(Vec2 a, Vec2 b, Rgba color, float thickness = 1, float head = 0) {
    line(a, b, color, thickness);
    auto d = b - a;
    auto length = d.magnitude;
    if (length < 4) return;
    auto dir = d / length;
    auto side = Vec2(-dir.y, dir.x);
    auto h = head > 0 ? head : min(length * 0.4f, u(4));
    line(b, b - dir * h + side * (h * 0.5f), color, thickness);
    line(b, b - dir * h - side * (h * 0.5f), color, thickness);
}

// The edges of a box by corner index: the corners differ in one bit.
private immutable int[2][12] edges = [
    [0, 1], [2, 3], [4, 5], [6, 7], [0, 2], [1, 3], [4, 6], [5, 7], [0, 4], [1, 5], [2, 6], [3, 7],
];

// The faces of a box by corner index, with the axis (0 x, 1 y, 2 z) and side of their normal.
private struct Face { int[4] c; int axis; float side; }
private immutable Face[6] faces = [
    Face([0, 2, 6, 4], 0, -1), Face([1, 3, 7, 5], 0, 1),
    Face([0, 1, 5, 4], 1, -1), Face([2, 3, 7, 6], 1, 1),
    Face([0, 1, 3, 2], 2, -1), Face([4, 5, 7, 6], 2, 1),
];

// ---------------------------------------------------------------------------------------------------------------------
// The shapes of things on the screen.

/// The size of the icon of a point thing in a view.
float iconSize(int v) {
    return clamp(views[v].zoom * 1.0f, u(7), u(14)).floor();
}

/// Where the icon of a point thing is.
Rect iconArea(int v, ref const Thing t) {
    auto p = toScreen(v, t.a);
    auto s = iconSize(v);
    // Spawns and dummies stand on their point: in the side views their icon sits above it.
    auto isStanding = (t.kind == ThingKind.spawn || t.kind == ThingKind.dummy) && v != ViewKind.top;
    auto w = t.kind == ThingKind.dummy ? s * 0.5f : s;
    if (t.kind == ThingKind.pickup && t.text.length > 7 && t.text[0 .. 7] == "weapon:") w = s * 1.5f;
    if (isStanding) return Rect(p.x - w * 0.5f, p.y - s, w, s);
    return Rect(p.x - w * 0.5f, p.y - s * 0.5f, w, s);
}

/// The projected corners of a solid thing.
Vec2[8] screenCorners(int v, ref const Thing t) {
    Vec2[8] result;
    auto c = thingCorners(t);
    foreach (i; 0 .. 8) result[i] = toScreen(v, c[i]);
    return result;
}

/// The screen outline of a thing: its hull, or the icon's rectangle.
Vec2[] outlineOf(int v, ref const Thing t) {
    if (isSolid(t.kind)) {
        auto s = screenCorners(v, t);
        return convexHull(s[]);
    }
    auto r = iconArea(v, t);
    return [Vec2(r.x, r.y), Vec2(r.x + r.w, r.y), Vec2(r.x + r.w, r.y + r.h), Vec2(r.x, r.y + r.h)];
}

Rect boundsOf(const(Vec2)[] points) {
    auto low = Vec2(float.max), high = Vec2(-float.max);
    foreach (p; points) {
        low = Vec2(min(low.x, p.x), min(low.y, p.y));
        high = Vec2(max(high.x, p.x), max(high.y, p.y));
    }
    return Rect(low, high - low);
}

/// The things under a screen point of a view, the best pick first: point things, then the smallest outlines.
int[] hitsAt(int v, Vec2 point) {
    struct Hit { int index; float area; float depth; }
    Hit[] hits;
    foreach (i, ref t; things) {
        if (t.kind == ThingKind.unknown) continue;
        auto outline = outlineOf(v, t);
        auto isHit = insideConvex(outline, point);
        if (!isHit && isSolid(t.kind)) {
            // Thin things (a wall seen edge-on) get a few pixels of slack.
            auto b = boundsOf(outline);
            auto slack = u(2);
            isHit = Rect(b.x - slack, b.y - slack, b.w + slack * 2, b.h + slack * 2).hasPoint(point) && (b.w < slack * 2 || b.h < slack * 2);
        }
        if (!isHit) continue;
        auto area = isSolid(t.kind) ? hullArea(outline) : -1.0f;
        hits ~= Hit(cast(int) i, area, depthOf(cast(ViewKind) v, t.a));
    }
    hits.sort!((a, b) => a.area < b.area || (a.area == b.area && a.depth > b.depth));
    int[] result;
    foreach (h; hits) result ~= h.index;
    return result;
}

// ---------------------------------------------------------------------------------------------------------------------
// Handles: the corners and edges of boxes and pads, the ends of ramps.

struct Handle { int id; Vec2 screen; }

/// The axes the handles of a box or pad move in a view: U across the screen, V down it.
private void handleAxes(ViewKind kind, ref const Thing t, out P3 axisU, out int sizeU, out P3 axisV, out int sizeV) {
    auto o = orientedBox(t);
    final switch (kind) {
        case ViewKind.top:
            axisU = o.ax; sizeU = 0; axisV = o.az; sizeV = 2;
            break;
        case ViewKind.front:
            if (abs(o.ax.x) >= abs(o.az.x)) { axisU = o.ax; sizeU = 0; } else { axisU = o.az; sizeU = 2; }
            axisV = o.ay; sizeV = 1;
            break;
        case ViewKind.side:
            if (abs(o.ax.z) >= abs(o.az.z)) { axisU = o.ax; sizeU = 0; } else { axisU = o.az; sizeU = 2; }
            axisV = o.ay; sizeV = 1;
            break;
        case ViewKind.iso:
            break;
    }
}

private float halfOf(ref const OrientedBox o, int axis) {
    return axis == 0 ? o.half.x : (axis == 1 ? o.half.y : o.half.z);
}

Handle[] handlesOf(int v, ref const Thing t) {
    Handle[] result;
    auto kind = cast(ViewKind) v;
    if (kind == ViewKind.iso) return result;
    if (t.kind == ThingKind.ramp) {
        result ~= Handle(100, toScreen(v, t.a));
        result ~= Handle(101, toScreen(v, t.b));
        return result;
    }
    if (t.kind != ThingKind.box && t.kind != ThingKind.pad) return result;
    P3 axisU, axisV;
    int sizeU, sizeV;
    handleAxes(kind, t, axisU, sizeU, axisV, sizeV);
    auto o = orientedBox(t);
    foreach (su; -1 .. 2) foreach (sv; -1 .. 2) {
        if (su == 0 && sv == 0) continue;
        if (t.kind == ThingKind.pad && sizeV == 1 && sv != 0) continue; // Pads are flat: no height handles.
        auto p = o.center + axisU * (su * halfOf(o, sizeU)) + axisV * (sv * halfOf(o, sizeV));
        result ~= Handle((su + 1) * 3 + (sv + 1), toScreen(v, p));
    }
    return result;
}

/// The handle under a screen point, -1 for none.
int handleAt(int v, ref const Thing t, Vec2 point) {
    auto r = u(4);
    auto best = -1;
    auto bestDistance = float.max;
    foreach (h; handlesOf(v, t)) {
        auto d = (h.screen - point).magnitude;
        if (d <= r && d < bestDistance) {
            best = h.id;
            bestDistance = d;
        }
    }
    return best;
}

/// Moves a handle of `t` (a copy of `start` before the drag) to a plane point.
void applyHandle(int v, ref Thing t, const Thing start, int id, Vec2 plane) {
    auto kind = cast(ViewKind) v;
    if (t.kind == ThingKind.ramp) {
        auto q = snapped(plane);
        if (id == 100) t.a = toWorld(kind, q, start.a);
        else t.b = toWorld(kind, q, start.b);
        return;
    }
    P3 axisU, axisV;
    int sizeU, sizeV;
    handleAxes(kind, start, axisU, sizeU, axisV, sizeV);
    auto o = orientedBox(start);
    auto mouse = toWorld(kind, plane, o.center);
    auto su = id / 3 - 1, sv = id % 3 - 1;
    auto shift = P3(0, 0, 0);
    float[3] sizes = t.kind == ThingKind.pad ? [start.width, 0.1f, start.depth] : [start.b.x, start.b.y, start.b.z];
    void move(P3 axis, int s, int sizeIndex) {
        if (s == 0) return;
        auto half = halfOf(o, sizeIndex);
        auto opposite = o.center - axis * (s * half);
        auto edge = opposite.dot(axis) + s * (mouse - opposite).dot(axis);
        // Snap the moved edge along its axis: on the grid for boxes that aren't turned.
        auto distance = (snapped(edge) - opposite.dot(axis)) * s;
        auto minimum = isSnapping ? gridSnap : 0.05f;
        auto size = max(minimum, roundTo3(distance));
        shift = shift + axis * (s * (size - half * 2) * 0.5f);
        sizes[sizeIndex] = size;
    }
    move(axisU, su, sizeU);
    move(axisV, sv, sizeV);
    t.a = roundPoint(start.a + shift);
    if (t.kind == ThingKind.pad) {
        t.width = sizes[0];
        t.depth = sizes[2];
    } else {
        t.b = P3(sizes[0], sizes[1], sizes[2]);
    }
}

// ---------------------------------------------------------------------------------------------------------------------
// Drawing a view.

private int[] order;

void drawView(int v) {
    auto view = &views[v];
    auto area = view.area;
    if (area.w <= 2 || area.h <= 2) return;
    auto kind = cast(ViewKind) v;
    drawRect(area, Rgba(22, 24, 30));
    pushClip(area);
    scope (exit) popClip();
    if (kind == ViewKind.iso) {
        drawIso(v);
    } else {
        // Fills, far ones first.
        order.length = 0;
        foreach (i, ref t; things) if (isSolid(t.kind)) order ~= cast(int) i;
        float key(int i) {
            auto t = &things[i];
            if (kind == ViewKind.top) {
                auto c = thingCorners(*t);
                auto top = -float.max;
                foreach (p; c) top = max(top, p.y);
                return top;
            }
            return depthOf(kind, orientedBox(*t).center);
        }
        float[] keys;
        keys.length = things.length;
        foreach (i; order) keys[i] = key(i);
        order.sort!((a, b) => keys[a] < keys[b]);
        foreach (i; order) drawFill(v, things[i]);
        if (isGridVisible) drawGrid(v);
        foreach (i; order) drawOutline(v, i, things[i]);
        if (isNavVisible && ed.hasNav) drawNav(v);
        foreach (i, ref t; things) if (!isSolid(t.kind) && t.kind != ThingKind.unknown) drawPoint(v, cast(int) i, t);
        // The selection on top of everything.
        foreach (i; ed.selection) {
            if (isSolid(things[i].kind)) drawEdges(v, things[i], ToolTheme.accentLight, 2);
            else drawRect(iconArea(v, things[i]), ToolTheme.accentLight, 2);
        }
        if (single() >= 0) {
            foreach (h; handlesOf(v, things[single()])) {
                auto s = u(2.5f);
                auto r = Rect(h.screen.x - s, h.screen.y - s, s * 2, s * 2);
                drawRect(r, Rgba(255, 255, 255));
                drawRect(r, ToolTheme.accent, 1);
            }
        }
        drawDragOverlay(v);
    }
    // The name of the view, and a frame around the hovered one.
    auto name = viewNames[v];
    auto box = Rect(area.x, area.y, textSize(name).x + u(6), lineHeight() + u(2));
    drawRect(box, Rgba(0, 0, 0, 140));
    label(Rect(box.x + u(3), box.y + u(1), box.w - u(4), lineHeight()), name, hoveredView == v ? ToolTheme.text : ToolTheme.textDim);
    if (hoveredView == v) drawRect(area, ToolTheme.accent, 1);
}

private void drawGrid(int v) {
    auto view = &views[v];
    auto area = view.area;
    auto low = screenToPlane(v, area.position);
    auto high = screenToPlane(v, area.position + area.size);
    auto minor = Rgba(255, 255, 255, 16);
    auto major = Rgba(255, 255, 255, 40);
    auto axis = Rgba(255, 255, 255, 80);
    auto step = 1;
    while (step * view.zoom < u(3)) step *= 2;
    auto isMinorShown = view.zoom >= u(3);
    auto first = cast(int) std.math.floor(low.x / step) * step;
    for (auto x = first; x <= high.x; x += step) {
        auto isMajor = x % 8 == 0;
        if (!isMajor && !isMinorShown) continue;
        auto sx = planeToScreen(v, Vec2(x, 0)).x.floor();
        drawRect(Rect(sx, area.y, 1, area.h), x == 0 ? axis : (isMajor ? major : minor));
    }
    first = cast(int) std.math.floor(low.y / step) * step;
    for (auto y = first; y <= high.y; y += step) {
        auto isMajor = y % 8 == 0;
        if (!isMajor && !isMinorShown) continue;
        auto sy = planeToScreen(v, Vec2(0, y)).y.floor();
        drawRect(Rect(area.x, sy, area.w, 1), y == 0 ? axis : (isMajor ? major : minor));
    }
}

private void drawFill(int v, ref const Thing t) {
    auto kind = cast(ViewKind) v;
    auto zoom = views[v].zoom;
    auto color = thingColor(t);
    auto sprite = surfaceSprite(t.kind == ThingKind.pad ? "pad" : t.surface);
    auto o = orientedBox(t);
    if (kind == ViewKind.top) {
        if (t.kind == ThingKind.ramp) {
            // The top face seen from above: `width` across, the level length of a-b along.
            auto d = t.b - t.a;
            auto flat = std.math.sqrt(d.x * d.x + d.z * d.z);
            auto center = toScreen(v, (t.a + t.b) * 0.5f);
            auto rotation = cast(float) (std.math.atan2(o.ax.z, o.ax.x) * 180 / std.math.PI);
            auto sizeMeters = Vec2(t.width, max(flat, 0.05f));
            auto mid = (t.a + t.b) * 0.5f;
            if (sprite && sprite.isLoaded) drawTiled(sprite, center, sizeMeters * zoom, sizeMeters, rotation, Vec2(mid.x - t.width / 2, mid.z - flat / 2), Rgba(255, 255, 255));
            else fillConvex(convexHull(screenCorners(v, t)[]), color);
            return;
        }
        auto sizeMeters = Vec2(o.half.x * 2, o.half.z * 2);
        auto rotation = cast(float) -t.yaw;
        if (t.kind == ThingKind.pad) rotation = 0;
        auto uv = Vec2(o.center.x - o.half.x, o.center.z - o.half.z);
        if (sprite && sprite.isLoaded) drawTiled(sprite, toScreen(v, o.center), sizeMeters * zoom, sizeMeters, rotation, uv, Rgba(255, 255, 255));
        else fillConvex(convexHull(screenCorners(v, t)[]), color);
        return;
    }
    // Front and side: see-through, so things behind stay visible.
    enum ubyte alpha = 100;
    if (t.kind == ThingKind.ramp || !sprite || !sprite.isLoaded) {
        fillConvex(convexHull(screenCorners(v, t)[]), withAlpha(color, alpha));
        return;
    }
    // A box turned around Y still shows a rectangle from the front and the side.
    auto c = thingCorners(t);
    auto low = Vec2(float.max), high = Vec2(-float.max);
    foreach (p; c) {
        auto q = toPlane(kind, p);
        low = Vec2(min(low.x, q.x), min(low.y, q.y));
        high = Vec2(max(high.x, q.x), max(high.y, q.y));
    }
    auto sizeMeters = high - low;
    auto center = planeToScreen(v, (low + high) * 0.5f);
    drawTiled(sprite, center, sizeMeters * zoom, sizeMeters, 0, low, Rgba(255, 255, 255, alpha));
}

private void drawEdges(int v, ref const Thing t, Rgba color, float thickness) {
    auto s = screenCorners(v, t);
    foreach (e; edges) line(s[e[0]], s[e[1]], color, thickness);
}

private void drawOutline(int v, int index, ref const Thing t) {
    auto color = shade(thingColor(t), 0.45f);
    if (index == hoveredThing && !isSelected(index)) color = Rgba(255, 255, 255, 200);
    drawEdges(v, t, color, 1);
    auto zoom = views[v].zoom;
    if (t.kind == ThingKind.ramp) {
        // a -> b along the top.
        arrow(toScreen(v, t.a), toScreen(v, t.b), Rgba(255, 240, 160, 220), 1);
        drawCirc(toScreen(v, t.a), u(1.5f), Rgba(255, 240, 160, 220));
    } else if (t.kind == ThingKind.pad) {
        // The launch, a quarter second of it.
        auto from = t.a + P3(0, 0.1f, 0);
        auto to = from + t.b * 0.25f;
        auto a = toScreen(v, from), b = toScreen(v, to);
        if ((b - a).magnitude < u(3)) drawCirc(a, u(2), Rgba(255, 140, 240, 230), 1);
        else arrow(a, b, Rgba(255, 140, 240, 230), 1);
    }
}

private void drawPoint(int v, int index, ref const Thing t) {
    auto r = iconArea(v, t);
    auto p = toScreen(v, t.a);
    auto isHovered = index == hoveredThing && !isSelected(index);
    final switch (t.kind) {
        case ThingKind.pickup:
            if (auto s = pickupSprite(t.text)) {
                if (s.isLoaded) {
                    rl.DrawTexturePro(s.texture, Rect(0, 0, s.texture.width, s.texture.height), r, Vec2(0, 0), 0, Rgba(255, 255, 255));
                    break;
                }
            }
            drawRect(r, Rgba(240, 200, 80));
            break;
        case ThingKind.dummy:
            if (auto s = "char_front" in sprites) {
                if (s.isLoaded) {
                    rl.DrawTexturePro(s.texture, Rect(0, 0, s.texture.width, s.texture.height), r, Vec2(0, 0), 0, Rgba(255, 255, 255));
                    break;
                }
            }
            drawRect(r, Rgba(200, 120, 90));
            break;
        case ThingKind.spawn:
            drawCirc(r.centerPoint, r.w * 0.45f, Rgba(70, 200, 110));
            drawCirc(r.centerPoint, r.w * 0.45f, Rgba(10, 60, 30), 1);
            break;
        case ThingKind.waypoint:
            auto c = r.centerPoint;
            auto h = r.w * 0.4f;
            Vec2[4] diamond = [Vec2(c.x, c.y - h), Vec2(c.x + h, c.y), Vec2(c.x, c.y + h), Vec2(c.x - h, c.y)];
            fillConvex(diamond[], Rgba(80, 210, 230));
            break;
        case ThingKind.sign:
            auto board = Rect(r.x, r.y + r.h * 0.2f, r.w, r.h * 0.6f);
            drawRect(board, Rgba(235, 225, 190));
            drawRect(board, Rgba(90, 70, 40), 1);
            if (v == ViewKind.top && views[v].zoom >= 12) {
                auto text = t.text;
                auto size = textSize(text);
                drawUiText(text, Vec2(r.x + r.w + u(2), r.y + (r.h - size.y) / 2).floor(), Rgba(235, 225, 190, 220));
            }
            break;
        case ThingKind.box, ThingKind.ramp, ThingKind.pad, ThingKind.unknown:
            break;
    }
    if (isHovered) drawRect(r, Rgba(255, 255, 255, 200), 1);
    // The facing, from above.
    if (v == ViewKind.top && (t.kind == ThingKind.spawn || t.kind == ThingKind.dummy || t.kind == ThingKind.sign)) {
        auto length = max(r.h * 1.1f, views[v].zoom * 1.2f);
        auto f = facing(t.yaw);
        auto dir = Vec2(f.x, f.z);
        auto color = t.kind == ThingKind.spawn ? Rgba(120, 255, 150) : Rgba(255, 210, 140);
        arrow(p, p + dir * length, color, 2, u(3));
    }
}

private void drawNav(int v) {
    P3[int] positions;
    foreach (n; ed.nav.nodes) positions[n.id] = n.pos;
    foreach (l; ed.nav.links) {
        auto a = l.from in positions, b = l.to in positions;
        if (!a || !b) continue;
        auto lift = P3(0, 0.15f, 0);
        auto sa = toScreen(v, *a + lift), sb = toScreen(v, *b + lift);
        // Stop short of the target so links both ways show as two arrows.
        auto d = sb - sa;
        auto length = d.magnitude;
        if (length > u(6)) sb = sa + d * ((length - u(3)) / length);
        arrow(sa, sb, withAlpha(navKindColor(l.kind), 200), 1, u(3));
    }
    foreach (n; ed.nav.nodes) {
        auto p = toScreen(v, n.pos + P3(0, 0.15f, 0));
        auto r = clamp(views[v].zoom * 0.12f, 1.0f, u(1.5f));
        drawRect(Rect(p.x - r, p.y - r, r * 2, r * 2), Rgba(230, 240, 255, 230));
    }
}

// The 3D preview: the faces that look at the viewer, shaded, far boxes first.
private void drawIso(int v) {
    order.length = 0;
    foreach (i, ref t; things) if (isSolid(t.kind)) order ~= cast(int) i;
    float[] keys;
    keys.length = things.length;
    foreach (i; order) {
        auto o = orientedBox(things[i]);
        // The far corner of the box decides, so a floor goes under what stands on it.
        auto c = thingCorners(things[i]);
        auto low = float.max;
        foreach (p; c) low = min(low, p.x + p.y + p.z);
        keys[i] = low + (o.center.x + o.center.y + o.center.z) * 0.001f;
    }
    order.sort!((a, b) => keys[a] < keys[b]);
    auto toViewer = P3(1, 1, 1);
    auto light = P3(0.35f, 1, 0.6f).normalized();
    foreach (i; order) {
        auto t = &things[i];
        auto o = orientedBox(*t);
        auto s = screenCorners(v, *t);
        auto color = thingColor(*t);
        P3[3] axes = [o.ax, o.ay, o.az];
        foreach (ref f; faces) {
            auto normal = axes[f.axis] * f.side;
            if (normal.dot(toViewer) <= 0.001f) continue;
            auto brightness = 0.5f + 0.5f * max(0.0f, normal.dot(light));
            Vec2[4] quad = [s[f.c[0]], s[f.c[1]], s[f.c[2]], s[f.c[3]]];
            fillConvex(quad[], shade(color, brightness));
            auto edge = isSelected(i) ? ToolTheme.accentLight : shade(color, 0.35f);
            foreach (k; 0 .. 4) line(quad[k], quad[(k + 1) % 4], edge, isSelected(i) ? 2 : 1);
        }
    }
    foreach (i, ref t; things) {
        if (isSolid(t.kind) || t.kind == ThingKind.unknown) continue;
        auto p = toScreen(v, t.a);
        auto color = t.kind == ThingKind.spawn ? Rgba(70, 200, 110) : (t.kind == ThingKind.pickup ? Rgba(250, 210, 90) : Rgba(200, 200, 220));
        if (t.kind == ThingKind.waypoint) continue;
        auto r = isSelected(cast(int) i) ? u(3) : u(2);
        drawRect(Rect(p.x - r, p.y - r, r * 2, r * 2), isSelected(cast(int) i) ? ToolTheme.accentLight : color);
    }
}

// ---------------------------------------------------------------------------------------------------------------------
// The mouse.

enum DragKind : ubyte { none, pan, move, handle, boxSelect, create }

struct DragState {
    DragKind kind;
    int view = -1;
    Vec2 startMouse;
    Vec2 startPlane;
    bool hasMoved;
    bool isAdding;        // Box select adds to the selection.
    int handle;
    int target = -1;      // The thing pressed on.
    int[] hits;           // The things under the press.
    bool wasSelected;     // The press was on a selected thing.
    Thing[] start;        // The things before the drag.
}

DragState drag;

bool isDragging() {
    return drag.kind != DragKind.none;
}

/// Runs the views for a frame: hover, wheel, presses and drags. `isFree` is false while a dialog or menu is open.
void updateViews(bool isFree) {
    hoveredView = -1;
    hoveredThing = -1;
    foreach (v; 0 .. 4) {
        if (views[v].area.w <= 0) continue;
        if (isFree && isMouseFree(views[v].area)) {
            hoveredView = v;
            hoveredPlane = screenToPlane(v, ui.mouse);
        }
    }
    if (isDragging()) {
        continueDrag();
        return;
    }
    if (hoveredView < 0) return;
    auto v = hoveredView;
    // Zoom at the cursor.
    auto steps = takeWheel(views[v].area);
    if (steps) {
        auto before = screenToPlane(v, ui.mouse);
        auto factor = steps > 0 ? 1.25f : 0.8f;
        views[v].zoom = clamp(views[v].zoom * factor, 0.5f, 400.0f);
        views[v].center = views[v].center + before - screenToPlane(v, ui.mouse);
    }
    auto isSpace = Keyboard.space.isDown && !isTyping();
    if (v != ViewKind.iso && tool == Tool.select && !isSpace) {
        auto hits = hitsAt(v, ui.mouse);
        if (hits.length) hoveredThing = hits[0];
        auto s = single();
        if (s >= 0 && handleAt(v, things[s], ui.mouse) >= 0) hoveredThing = -1;
    }
    hint(v == ViewKind.iso ? "Wheel: zoom. Middle or Space+drag: pan." : tool == Tool.select
        ? "Click: select (again: the next). Drag: move. Shift: add. Ctrl+drag: box"
        : "Drag to draw a {}. Esc: back to Select.".fmt(toolNames[tool]));
    if (pressed(Mouse.middle) || (isSpace && pressed(Mouse.left))) {
        startDrag(DragKind.pan, v);
        return;
    }
    if (!pressed(Mouse.left)) return;
    if (v == ViewKind.iso) {
        startDrag(DragKind.pan, v);
        return;
    }
    if (tool != Tool.select) {
        startDrag(DragKind.create, v);
        drag.startPlane = snapped(drag.startPlane);
        return;
    }
    auto s = single();
    if (s >= 0) {
        auto h = handleAt(v, things[s], ui.mouse);
        if (h >= 0) {
            startDrag(DragKind.handle, v);
            drag.handle = h;
            drag.target = s;
            drag.start = things.dup;
            beginEdit();
            return;
        }
    }
    auto hits = hitsAt(v, ui.mouse);
    if (isShiftDown() && hits.length) {
        toggleSelected(hits[0]);
        return;
    }
    if (isCtrlDown() || isShiftDown() || hits.length == 0) {
        startDrag(DragKind.boxSelect, v);
        drag.isAdding = isShiftDown();
        return;
    }
    startDrag(DragKind.move, v);
    drag.hits = hits;
    drag.target = hits[0];
    foreach (h; hits) {
        if (isSelected(h)) {
            drag.target = h;
            drag.wasSelected = true;
            break;
        }
    }
    if (!drag.wasSelected) {
        selectOnly(drag.target);
        noteWorkPoint(drag.target);
    }
}

private void startDrag(DragKind kind, int v) {
    drag = DragState();
    drag.kind = kind;
    drag.view = v;
    drag.startMouse = ui.mouse;
    drag.startPlane = screenToPlane(v, ui.mouse);
}

/// The third coordinate of things drawn in the Front and Side views follows the thing picked last.
void noteWorkPoint(int index) {
    if (index < 0 || index >= things.length) return;
    auto t = &things[index];
    workPoint = isSolid(t.kind) ? orientedBox(*t).center : t.a;
}

private void continueDrag() {
    auto v = drag.view;
    auto plane = screenToPlane(v, ui.mouse);
    if ((ui.mouse - drag.startMouse).magnitude > u(2)) drag.hasMoved = true;
    auto isUp = !Mouse.left.isDown && !Mouse.middle.isDown;
    final switch (drag.kind) {
        case DragKind.none: break;
        case DragKind.pan:
            views[v].center = views[v].center - ui.mouseDelta / views[v].zoom;
            break;
        case DragKind.move:
            if (!drag.hasMoved) break;
            if (drag.start.length == 0) {
                drag.start = things.dup;
                beginEdit();
            }
            auto delta = snapped(plane - drag.startPlane);
            auto d = toWorld(cast(ViewKind) v, delta, P3(0, 0, 0));
            foreach (i; ed.selection) {
                if (i >= drag.start.length) continue;
                auto t = drag.start[i];
                moveThing(t, d);
                t.a = roundPoint(t.a);
                t.b = t.kind == ThingKind.ramp ? roundPoint(t.b) : t.b;
                things[i] = t;
            }
            edited();
            break;
        case DragKind.handle:
            if (!drag.hasMoved) break;
            if (drag.target < things.length && drag.target < drag.start.length) {
                applyHandle(v, things[drag.target], drag.start[drag.target], drag.handle, plane);
                edited();
                if (things[drag.target].kind == ThingKind.box) {
                    auto t = &things[drag.target];
                    workHeight = t.b.y;
                    workBase = roundTo3(t.a.y - t.b.y / 2);
                }
            }
            break;
        case DragKind.boxSelect, DragKind.create:
            break;
    }
    if (!isUp) return;
    // The release.
    final switch (drag.kind) {
        case DragKind.none, DragKind.pan: break;
        case DragKind.move:
            if (drag.start.length) endEdit();
            if (!drag.hasMoved && drag.wasSelected) {
                if (ed.selection.length > 1) {
                    selectOnly(drag.target);
                } else if (drag.hits.length > 1) {
                    // A click on the selected thing picks the next one under the mouse.
                    auto at = 0;
                    foreach (k, h; drag.hits) if (h == drag.target) at = cast(int) k;
                    selectOnly(drag.hits[(at + 1) % drag.hits.length]);
                }
                noteWorkPoint(single());
            }
            break;
        case DragKind.handle: endEdit(); break;
        case DragKind.boxSelect:
            auto r = boundsOf([drag.startMouse, ui.mouse]);
            if (!drag.isAdding) ed.selection = null;
            if (drag.hasMoved) {
                foreach (i, ref t; things) {
                    if (t.kind == ThingKind.unknown) continue;
                    auto b = boundsOf(outlineOf(v, t));
                    if (b.x >= r.x && b.y >= r.y && b.x + b.w <= r.x + r.w && b.y + b.h <= r.y + r.h && !isSelected(cast(int) i)) ed.selection ~= cast(int) i;
                }
            }
            break;
        case DragKind.create:
            createFromDrag(v, drag.startPlane, snapped(plane));
            break;
    }
    drag = DragState();
}

private void drawDragOverlay(int v) {
    if (drag.view != v) return;
    if (drag.kind == DragKind.boxSelect && drag.hasMoved) {
        auto r = boundsOf([drag.startMouse, ui.mouse]);
        drawRect(r, withAlpha(ToolTheme.accent, 40));
        drawRect(r, ToolTheme.accentLight, 1);
    }
    if (drag.kind == DragKind.create) {
        Thing t;
        if (makeThing(v, drag.startPlane, snapped(screenToPlane(v, ui.mouse)), t)) {
            if (isSolid(t.kind)) {
                drawFill(v, t);
                drawEdges(v, t, Rgba(255, 255, 255), 1);
            } else {
                drawPoint(v, -1, t);
                drawRect(iconArea(v, t), Rgba(255, 255, 255), 1);
            }
        }
    }
}

// ---------------------------------------------------------------------------------------------------------------------
// Creating things.

/// The thing the create tool makes from a drag between two (snapped) plane points of a view.
bool makeThing(int v, Vec2 from, Vec2 to, out Thing t) {
    auto kind = cast(ViewKind) v;
    auto low = Vec2(min(from.x, to.x), min(from.y, to.y));
    auto high = Vec2(max(from.x, to.x), max(from.y, to.y));
    auto size = high - low;
    auto mid = (low + high) * 0.5f;
    final switch (tool) {
        case Tool.select: return false;
        case Tool.box:
            t.kind = ThingKind.box;
            t.surface = lastSurface;
            if (size.x < 0.01f || size.y < 0.01f) return false;
            if (kind == ViewKind.top) {
                t.a = P3(mid.x, workBase + workHeight / 2, mid.y);
                t.b = P3(size.x, workHeight, size.y);
            } else {
                // From the front or the side: the depth of the box picked last, or the work height.
                auto depth = workDepth();
                auto c = toWorld(kind, mid, workPoint);
                if (kind == ViewKind.front) t.b = P3(size.x, size.y, depth);
                else t.b = P3(depth, size.y, size.x);
                t.a = c;
            }
            t.a = roundPoint(t.a);
            return true;
        case Tool.ramp:
            t.kind = ThingKind.ramp;
            t.surface = lastSurface == "brick" ? "metal" : lastSurface;
            t.width = 3;
            t.thickness = 0.4f;
            if ((to - from).magnitude < 0.01f) return false;
            if (kind == ViewKind.top) {
                t.a = P3(from.x, workBase, from.y);
                t.b = P3(to.x, workBase + workHeight, to.y);
            } else {
                t.a = toWorld(kind, from, workPoint);
                t.b = toWorld(kind, to, workPoint);
            }
            t.a = roundPoint(t.a);
            t.b = roundPoint(t.b);
            return true;
        case Tool.pad:
            t.kind = ThingKind.pad;
            t.surface = "pad";
            t.b = P3(0, 14, 0);
            if (kind == ViewKind.top) {
                t.a = P3(mid.x, workBase, mid.y);
                t.width = size.x >= 0.25f ? size.x : 2;
                t.depth = size.y >= 0.25f ? size.y : 2;
            } else {
                t.a = toWorld(kind, Vec2(mid.x, from.y), workPoint);
                auto w = size.x >= 0.25f ? size.x : 2;
                if (kind == ViewKind.front) { t.width = w; t.depth = 2; } else { t.width = 2; t.depth = w; }
            }
            t.a = roundPoint(t.a);
            return true;
        case Tool.spawn, Tool.waypoint, Tool.pickup, Tool.dummy, Tool.sign:
            static immutable ThingKind[5] kinds = [ThingKind.spawn, ThingKind.waypoint, ThingKind.pickup, ThingKind.dummy, ThingKind.sign];
            t.kind = kinds[tool - Tool.spawn];
            t.a = kind == ViewKind.top ? P3(to.x, workBase, to.y) : toWorld(kind, to, workPoint);
            t.a = roundPoint(t.a);
            if (t.kind == ThingKind.pickup) t.text = lastPickup;
            if (t.kind == ThingKind.dummy) t.text = "normal";
            if (t.kind == ThingKind.sign) {
                t.text = "Sign";
                t.yaw = 180;
                if (kind == ViewKind.top) t.a.y = workBase + 2.6f;
            }
            return true;
    }
}

/// The depth of boxes drawn in the Front or Side view: the box picked last, else 2 m.
float workDepth() {
    auto s = single();
    if (s >= 0 && things[s].kind == ThingKind.box) return drag.view == ViewKind.front ? things[s].b.z : things[s].b.x;
    return 2;
}

private void createFromDrag(int v, Vec2 from, Vec2 to) {
    Thing t;
    if (!makeThing(v, from, to, t)) return;
    addThing(t);
    if (t.kind == ThingKind.box) {
        workHeight = t.b.y;
        workBase = roundTo3(t.a.y - t.b.y / 2);
    }
    noteWorkPoint(single());
    tool = Tool.select;
}

// ---------------------------------------------------------------------------------------------------------------------
// Keys of the views.

/// Moves the selection by the snap step on the screen of the hovered view (Top without one).
void nudge(int dx, int dy, int dyWorld) {
    if (ed.selection.length == 0) return;
    auto step = isSnapping ? gridSnap : 0.25f;
    auto v = hoveredView >= 0 && hoveredView != ViewKind.iso ? hoveredView : ViewKind.top;
    auto d = toWorld(cast(ViewKind) v, Vec2(dx * step, dy * step), P3(0, 0, 0));
    d.y += dyWorld * step;
    beginChange();
    foreach (i; ed.selection) {
        moveThing(things[i], d);
        things[i].a = roundPoint(things[i].a);
        if (things[i].kind == ThingKind.ramp) things[i].b = roundPoint(things[i].b);
    }
}

void cancelDrag() {
    if (drag.kind == DragKind.move || drag.kind == DragKind.handle) {
        if (drag.start.length == things.length) things()[] = drag.start[];
        endEdit();
    }
    drag = DragState();
}
