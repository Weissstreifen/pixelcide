/// The toolbar, the property panel and the status bar.
module panels;

import parin;
import parin_kit.core.tool;
import paper.levelfile : Level, Thing, ThingKind, P3 = Vec3, num;
import leveldoc;
import views;
import programs_run;

// ---------------------------------------------------------------------------------------------------------------------
// The toolbar.

immutable IStr[4] snapNames = ["0.25 m", "0.5 m", "1 m", "2 m"];
immutable float[4] snapSteps = [0.25f, 0.5f, 1, 2];

enum popupSurface = 11;
enum popupPickup = 12;
enum popupMode = 13;
enum popupSnap = 14;
enum popupMultiSurface = 15;

void drawToolBar(Rect area) {
    drawToolbarBack(area);
    auto cut = toolbarCut(area);
    static immutable IStr[Tool.max + 1] tips = [
        "Select, move and resize (Ctrl+1)", "Draw a box: its footprint in Top, its face in Front or Side (Ctrl+2)",
        "Draw a ramp from its low end a to its high end b (Ctrl+3)", "Draw a jump pad's footprint (Ctrl+4)",
        "Place a player spawn (Ctrl+5)", "Place a bot waypoint (Ctrl+6)", "Place a pickup (Ctrl+7)",
        "Place a training dummy (Ctrl+8)", "Place a sign (Ctrl+9)",
    ];
    markSpot("tools", Rect(cut.rest.x, cut.rest.y, fitEach(toolNames[]), cut.rest.h));
    auto current = tool;
    tabs(cut.left(fitEach(toolNames[])), toolNames[], current, tips[]);
    if (current != tool) {
        cancelDrag();
        tool = current;
    }
    cut.left(toolbarGap());
    // Where new things go.
    auto fieldWidth = textSize("Height").x + textSize("-10.25 m").x + u(12);
    numberField(cut.left(fieldWidth), "Base", workBase, -100, 100, 0.25f, 0, "The bottom of boxes and ramps drawn in the Top view, and the height of things placed there", " m");
    numberField(cut.left(fieldWidth), "Height", workHeight, 0.05f, 100, 0.25f, 2, "The height of boxes and the rise of ramps drawn in the Top view", " m");
    // The view toggles on the right.
    auto snapIndex = 1;
    foreach (i, s; snapSteps) if (s == gridSnap) snapIndex = cast(int) i;
    auto picked = popupButton(cut.right(fit("0.25 m") + u(8)), snapNames[snapIndex], popupSnap, snapNames[], null, snapIndex, "The snap step of moving, drawing and nudging");
    if (picked >= 0) gridSnap = snapSteps[picked];
    toggle(cut.right(fit("Snap")), "Snap", isSnapping, "Snap to the grid (Alt while dragging: no snapping)");
    toggle(cut.right(fit("Grid")), "Grid", isGridVisible, "Grid lines every meter, stronger every 8 m");
    auto wasIso = isIsoVisible;
    toggle(cut.right(fit("3D")), "3D", isIsoVisible, "The 3D preview in the top right");
    if (wasIso != isIsoVisible) needsLayoutFit = true;
    toggle(cut.right(fit("Nav")), "Nav", isNavVisible, ed.hasNav ? "The bot navigation of levels/<name>.nav" : "The bot navigation (no .nav file next to this level yet; Level > Bake nav)");
}

bool needsLayoutFit;

// ---------------------------------------------------------------------------------------------------------------------
// The property panel.

private Scroll panelScroll;

private Cut fieldRow(ref Cut cut, IStr name) {
    auto row = Cut(cut.top(rowHeight()), u(2));
    label(row.left(textSize("Surface").x + u(4)), name, ToolTheme.textDim);
    return row;
}

/// Three number fields for a point. Returns true when one changed (the new value is in `p`).
private bool pointRow(ref Cut cut, IStr name, ref P3 p, IStr tip, float low = -10_000, float high = 10_000) {
    auto row = fieldRow(cut, name);
    auto w = ((row.rest.w - u(4)) / 3).floor();
    auto step = isSnapping ? gridSnap : 0.05f;
    auto isChanged = false;
    isChanged |= numberField(row.left(w), "", p.x, low, high, step, 0, tip ~ ": x");
    isChanged |= numberField(row.left(w), "", p.y, low, high, step, 0, tip ~ ": y");
    isChanged |= numberField(row.rest, "", p.z, low, high, step, 0, tip ~ ": z");
    return isChanged;
}

private bool numberRow(ref Cut cut, IStr name, ref float value, float low, float high, float step, float reset, IStr tip, IStr unit = " m") {
    auto row = fieldRow(cut, name);
    return numberField(row.rest, "", value, low, high, step, reset, tip, unit);
}

private int indexOf(const(string)[] names, string name) {
    foreach (i, n; names) if (n == name) return cast(int) i;
    return -1;
}

void drawPropertyPanel(Rect area) {
    drawPanel(area);
    panelArea(area);
    markSpot("properties", area);
    auto inner = inset(area, u(4));
    auto top = beginScroll(panelScroll, inner);
    auto cut = Cut(Rect(inner.x, top, inner.w - u(4), 100_000), u(3));
    heading(cut.top(rowHeight()), "Level");
    auto row = fieldRow(cut, "Name");
    if (textField(row.rest, lv().name, "The display name of the level")) {
        auto name = ui.edit.text.idup;
        if (name != lv().name) {
            beginChange();
            lv().name = name;
        }
    }
    label(cut.top(lineHeight()), "{} things".fmt(things.length), ToolTheme.textDim);
    label(cut.top(lineHeight()), "{} spawns, {} pickups".fmt(countOf(ThingKind.spawn), countOf(ThingKind.pickup)), ToolTheme.textDim);
    auto navText = ed.hasNav ? "Nav: {} nodes, {} links".fmt(ed.nav.nodes.length, ed.nav.links.length) : "Nav: none yet";
    if (isBaking()) navText = "Nav: baking...";
    label(cut.top(lineHeight()), navText, ToolTheme.textDim);
    cut.top(u(3));
    auto s = single();
    if (ed.selection.length == 0) {
        heading(cut.top(rowHeight()), "Selection");
        auto text = "Nothing selected. Click a thing in a view, or draw a new one with a tool of the toolbar.";
        paragraph(cut.top(paragraphHeight(cut.rest.w, text)), text, ToolTheme.textDim);
    } else if (s < 0) {
        drawMultiSelection(cut);
    } else {
        drawThing(cut, s);
    }
    endScroll(panelScroll, cut.rest.y);
}

private int countOf(ThingKind kind) {
    auto count = 0;
    foreach (ref t; things) count += t.kind == kind;
    return count;
}

private void drawMultiSelection(ref Cut cut) {
    heading(cut.top(rowHeight()), "{} things selected".fmt(ed.selection.length));
    // The surface of every selected box and ramp at once.
    auto hasSurface = false;
    string common;
    auto isSame = true;
    foreach (i; ed.selection) {
        auto t = &things[i];
        if (t.kind != ThingKind.box && t.kind != ThingKind.ramp) continue;
        if (!hasSurface) common = t.surface;
        else if (common != t.surface) isSame = false;
        hasSurface = true;
    }
    if (hasSurface) {
        auto row = fieldRow(cut, "Surface");
        auto current = isSame ? indexOf(surfaceNames, common) : -1;
        auto picked = surfacePopup(row.rest, isSame ? common : "(several)", popupMultiSurface, current);
        if (picked >= 0) {
            beginChange();
            foreach (i; ed.selection) {
                auto t = &things[i];
                if (t.kind == ThingKind.box || t.kind == ThingKind.ramp) t.surface = surfaceNames[picked];
            }
            lastSurface = surfaceNames[picked];
        }
    }
    auto row = Cut(cut.top(rowHeight()), u(2));
    auto half = ((row.rest.w - u(2)) / 2).floor();
    if (button(row.left(half), "Duplicate", false, "Copies of the selection (Ctrl+D)")) duplicateSelection(isSnapping ? gridSnap : 0.5f);
    if (button(row.rest, "Delete", false, "Delete the selection (Del)")) deleteSelection();
}

private int surfacePopup(Rect area, IStr text, int id, int current) {
    static IStr[] items;
    items.length = surfaceNames.length;
    foreach (i, n; surfaceNames) items[i] = n;
    // A swatch of the texture's color before the name.
    auto picked = popupButton(area, "", id, items, null, current, "The texture: assets/sprites/surface_<name>.png", surfaceNames.length > 0);
    auto swatchArea = Rect(area.x + u(3), area.y + u(3), area.h - u(6), area.h - u(6));
    if (auto sprite = surfaceSprite(cast(string) text)) {
        drawRect(swatchArea, sprite.average);
        drawRect(swatchArea, ToolTheme.border, 1);
    }
    label(Rect(swatchArea.x + swatchArea.w + u(3), area.y, area.w - swatchArea.w - u(14), area.h), text, ToolTheme.text);
    return picked;
}

private void drawThing(ref Cut cut, int index) {
    auto t = things[index]; // A copy: the fields change it, then it goes back with an undo step.
    auto before = t;
    heading(cut.top(rowHeight()), "{} {}".fmt(kindNames[t.kind], index + 1));
    final switch (t.kind) {
        case ThingKind.box:
            pointRow(cut, "Center", t.a, "The center of the box");
            pointRow(cut, "Size", t.b, "The full size of the box", 0.01f, 10_000);
            numberRow(cut, "Yaw", t.yaw, -360, 360, 7.5f, 0, "The turn around Y, counter-clockwise from above (R, Shift+R)", "°");
            surfaceRow(cut, t);
            auto bottom = t.a.y - t.b.y / 2;
            label(cut.top(lineHeight()), "Bottom {} m, top {} m".fmt(num(bottom), num(bottom + t.b.y)), ToolTheme.textDim);
            break;
        case ThingKind.ramp:
            pointRow(cut, "A", t.a, "The low end on the walking surface");
            pointRow(cut, "B", t.b, "The high end on the walking surface");
            numberRow(cut, "Width", t.width, 0.05f, 1000, 0.25f, 3, "The width across the ramp");
            numberRow(cut, "Thick", t.thickness, 0.05f, 100, 0.05f, 0.4f, "The thickness of the slab under the walking surface");
            surfaceRow(cut, t);
            auto d = t.b - t.a;
            auto flat = sqrtOf(d.x * d.x + d.z * d.z);
            label(cut.top(lineHeight()), "Rise {} m over {} m".fmt(num(d.y), num(flat)), ToolTheme.textDim);
            break;
        case ThingKind.pad:
            pointRow(cut, "Point", t.a, "The point on the floor");
            pointRow(cut, "Launch", t.b, "The launch velocity in m/s", -1000, 1000);
            numberRow(cut, "Width", t.width, 0.05f, 100, 0.25f, 2, "The footprint along X");
            numberRow(cut, "Depth", t.depth, 0.05f, 100, 0.25f, 2, "The footprint along Z");
            break;
        case ThingKind.spawn:
            pointRow(cut, "Feet", t.a, "Where the player stands");
            numberRow(cut, "Yaw", t.yaw, -360, 360, 7.5f, 0, "The facing: 0 faces -Z, positive turns left (R, Shift+R)", "°");
            break;
        case ThingKind.waypoint:
            pointRow(cut, "Point", t.a, "An extra point of the bot navigation");
            break;
        case ThingKind.pickup:
            pointRow(cut, "Point", t.a, "Where the pickup floats");
            auto row = fieldRow(cut, "Kind");
            auto current = indexOf(pickupKinds, t.text);
            static IStr[] kinds;
            kinds.length = pickupKinds.length;
            foreach (i, k; pickupKinds) kinds[i] = k;
            auto picked = popupButton(row.rest, t.text, popupPickup, kinds, null, current, "What the pickup gives");
            if (picked >= 0) {
                t.text = pickupKinds[picked];
                lastPickup = t.text;
            }
            auto number = 0;
            foreach (i; 0 .. index) number += things[i].kind == ThingKind.pickup;
            label(cut.top(lineHeight()), "Item {} of the network protocol".fmt(number), ToolTheme.textDim);
            break;
        case ThingKind.dummy:
            pointRow(cut, "Feet", t.a, "Where the dummy stands");
            numberRow(cut, "Yaw", t.yaw, -360, 360, 7.5f, 0, "The facing: 0 faces -Z (R, Shift+R)", "°");
            auto row = fieldRow(cut, "Mode");
            static immutable IStr[3] modes = ["normal", "spin", "duck"];
            auto current = -1;
            foreach (i, m; modes) if (m == t.text) current = cast(int) i;
            auto picked = popupButton(row.rest, t.text, popupMode, modes[], null, current, "How the dummy moves");
            if (picked >= 0) t.text = modes[picked];
            break;
        case ThingKind.sign:
            pointRow(cut, "Point", t.a, "Where the text floats");
            numberRow(cut, "Yaw", t.yaw, -360, 360, 7.5f, 0, "The way the text faces (R, Shift+R)", "°");
            auto row = fieldRow(cut, "Text");
            if (textField(row.rest, t.text, "The text of the sign")) {
                // The file has no escapes: a quote would end the text.
                static import std.array;
                t.text = std.array.replace(ui.edit.text.idup, "\"", "'");
            }
            break;
        case ThingKind.unknown:
            label(cut.top(lineHeight()), "A line the editor doesn't know:", ToolTheme.textDim);
            paragraph(cut.top(paragraphHeight(cut.rest.w, t.raw)), t.raw, ToolTheme.text);
            label(cut.top(lineHeight()), "It is written back unchanged.", ToolTheme.textDim);
            break;
    }
    if (t != before) {
        panelChange();
        things[index] = t;
        if (t.kind == ThingKind.box) {
            workHeight = t.b.y;
            workBase = roundTo3(t.a.y - t.b.y / 2);
        }
    }
    cut.top(u(3));
    auto row = Cut(cut.top(rowHeight()), u(2));
    auto half = ((row.rest.w - u(2)) / 2).floor();
    if (button(row.left(half), "Duplicate", false, "A copy next to it (Ctrl+D)")) duplicateSelection(isSnapping ? gridSnap : 0.5f);
    if (button(row.rest, "Delete", false, "Delete it (Del)")) deleteSelection();
}

private float sqrtOf(float v) {
    static import std.math;
    return cast(float) std.math.sqrt(v);
}

private void surfaceRow(ref Cut cut, ref Thing t) {
    auto row = fieldRow(cut, "Surface");
    auto picked = surfacePopup(row.rest, t.surface, popupSurface, indexOf(surfaceNames, t.surface));
    if (picked >= 0) {
        t.surface = surfaceNames[picked];
        lastSurface = t.surface;
    }
}

// ---------------------------------------------------------------------------------------------------------------------
// The status bar.

void drawStatusBar(Rect area) {
    auto view = hoveredView >= 0 ? viewNames[hoveredView] : "";
    auto cursor = cursorText();
    auto selection = ed.selection.length == 1 ? "1 selected" : "{} selected".fmt(ed.selection.length);
    IStr bake = isBaking() ? "baking nav {} s   ".fmt(cast(int) bakeSeconds()) : "";
    // While baking, the hint side shows the baker's last line.
    if (isBaking()) hint(bakeProgress().length ? bakeProgress() : "Baking nav... (Level > Stop the bake)");
    auto snapText = isSnapping ? "snap {} m".fmt(num(gridSnap)) : "snap off";
    auto info = cursor.length
        ? "{}{}  {}   {}   {}".fmt(bake, view, cursor, snapText, selection)
        : "{}{}   {}".fmt(bake, snapText, selection);
    drawStatusLine(area, info);
}
