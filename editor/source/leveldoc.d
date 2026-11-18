/// The document of the editor (a Paper Arena level), its undo history, the selection, the game folder with its
/// surfaces and sprites, and the nav file next to the level.
module leveldoc;

import parin;
import parin_kit.core.tool;
import rl = parin.bindings.rl;
import paper.levelfile : Level, Thing, ThingKind, P3 = Vec3, NavNode, NavLink, Nav, parseLevel, writeLevel, parseNav,
    orientedBox, OrientedBox, corners;
static import std.file;
static import std.string;
static import std.path;
static import std.math;

// ---------------------------------------------------------------------------------------------------------------------
// The document.

// Every level of the document and its undo steps lives here, in memory the GC scans: `DocHistory` keeps its steps in
// memory of its own (malloc), so a step holding the GC arrays itself would lose them to the collector.
private Level[] pool;
private int[] freeSlots;

private int newSlot() {
    if (freeSlots.length) {
        auto slot = freeSlots[$ - 1];
        freeSlots = freeSlots[0 .. $ - 1];
        return slot;
    }
    pool ~= Level();
    return cast(int) pool.length - 1;
}

/// A level for `DocHistory`: a slot of the pool.
struct LevelDoc {
    int slot = -1;

    /// A deep copy (the things; their texts are immutable and shared).
    LevelDoc clone() {
        auto result = LevelDoc(newSlot());
        pool[result.slot].name = pool[slot].name;
        pool[result.slot].things = pool[slot].things.dup;
        return result;
    }

    void free() {
        if (slot < 0) return;
        pool[slot] = Level();
        freeSlots ~= slot;
        slot = -1;
    }
}

/// The editor state.
struct Editor {
    LevelDoc doc;
    DocHistory!LevelDoc history;
    string path;          /// The file, empty for a new level.
    int[] selection;      /// Indices of the selected things, in the order they were picked.
    Nav nav;
    bool hasNav;
    long navTime;         /// The time of the nav file when it was read.
}

Editor ed;

/// The level being edited. Don't keep the reference over calls that change the pool (clone, undo).
ref Level lv() {
    return pool[ed.doc.slot];
}

/// The things of the level.
ref Thing[] things() {
    return pool[ed.doc.slot].things;
}

void setLevel(Level level, string path) {
    ed.history.clear();
    ed.doc.free();
    ed.doc = LevelDoc(newSlot());
    pool[ed.doc.slot] = level;
    ed.path = path;
    ed.selection = null;
    ed.history.clear();
    loadNav();
}

/// A new level: a floor and a spawn.
Level blankLevel() {
    Level level;
    level.name = "New level";
    Thing floor;
    floor.kind = ThingKind.box;
    floor.a = P3(0, -0.5f, 0);
    floor.b = P3(32, 1, 32);
    floor.surface = "floor";
    level.things ~= floor;
    Thing spawn;
    spawn.kind = ThingKind.spawn;
    level.things ~= spawn;
    return level;
}

/// Reads a level file. Returns false (and says why in `error`) when it can't be read.
bool readLevelFile(IStr path, out Level level, out string error) {
    try {
        auto text = std.file.readText(cast(string) path);
        level = parseLevel(text, error);
        return true;
    } catch (Exception e) {
        error = e.msg;
        return false;
    }
}

/// The text of the level as the file holds it.
string levelText() {
    return writeLevel(lv());
}

// ---------------------------------------------------------------------------------------------------------------------
// Changes. Every change goes through `beginChange` (one undo step) or a drag (`beginEdit`/`endEdit`).

private bool isEditing;   // A drag or a widget drag is changing the document.
private bool hasEdited;

/// Records an undo step before a change that happens at once.
void beginChange() {
    endEdit();
    ed.history.record(ed.doc);
}

/// Starts a change that goes on for a while (a drag): one undo step at `endEdit`, if something changed.
void beginEdit() {
    endEdit();
    ed.history.beginDrag(ed.doc);
    isEditing = true;
    hasEdited = false;
}

/// Says that the running edit changed the document.
void edited() {
    hasEdited = true;
}

bool isEditRunning() {
    return isEditing;
}

void endEdit() {
    if (!isEditing) return;
    isEditing = false;
    ed.history.endDrag(ed.doc, hasEdited);
}

/// A change from a widget of the panel: one undo step for a whole drag of a number field, one per typed value.
void panelChange() {
    if (ui.isLeftDown) {
        if (!isEditing) beginEdit();
        edited();
    } else {
        beginChange();
    }
}

/// Ends the panel's drag edit once the mouse is up. Call every frame.
void updatePanelEdit(bool isCanvasDragging) {
    if (isEditing && !isCanvasDragging && !ui.isLeftDown) endEdit();
}

bool undo() {
    endEdit();
    if (!ed.history.undo(ed.doc)) return false;
    fixSelection();
    return true;
}

bool redo() {
    endEdit();
    if (!ed.history.redo(ed.doc)) return false;
    fixSelection();
    return true;
}

// ---------------------------------------------------------------------------------------------------------------------
// The selection.

void fixSelection() {
    int[] kept;
    foreach (i; ed.selection) {
        if (i >= 0 && i < things.length) {
            auto isTwice = false;
            foreach (k; kept) isTwice |= k == i;
            if (!isTwice) kept ~= i;
        }
    }
    ed.selection = kept;
}

bool isSelected(int index) {
    foreach (i; ed.selection) if (i == index) return true;
    return false;
}

void selectOnly(int index) {
    ed.selection = index < 0 ? null : [index];
}

void toggleSelected(int index) {
    if (isSelected(index)) {
        int[] kept;
        foreach (i; ed.selection) if (i != index) kept ~= i;
        ed.selection = kept;
    } else {
        ed.selection ~= index;
    }
}

/// The selected thing when exactly one is selected, else -1.
int single() {
    return ed.selection.length == 1 ? ed.selection[0] : -1;
}

void selectAll() {
    ed.selection = null;
    foreach (i; 0 .. things.length) ed.selection ~= cast(int) i;
}

void deleteSelection() {
    if (ed.selection.length == 0) return;
    beginChange();
    Thing[] kept;
    foreach (i, ref t; things) if (!isSelected(cast(int) i)) kept ~= t;
    things() = kept;
    ed.selection = null;
}

void duplicateSelection(float offset) {
    if (ed.selection.length == 0) return;
    beginChange();
    int[] copies;
    foreach (i; ed.selection) {
        auto t = things[i];
        moveThing(t, P3(offset, 0, offset));
        things() ~= t;
        copies ~= cast(int) things.length - 1;
    }
    ed.selection = copies;
}

/// Adds a thing and selects it.
void addThing(Thing t) {
    beginChange();
    things() ~= t;
    selectOnly(cast(int) things.length - 1);
}

void moveThing(ref Thing t, P3 delta) {
    t.a = t.a + delta;
    if (t.kind == ThingKind.ramp) t.b = t.b + delta;
}

bool hasYaw(ThingKind kind) {
    return kind == ThingKind.box || kind == ThingKind.spawn || kind == ThingKind.dummy || kind == ThingKind.sign || kind == ThingKind.ramp;
}

/// Turns the selected things around their own centers (ramps around the middle of a-b).
void rotateSelection(float degrees) {
    auto isAny = false;
    foreach (i; ed.selection) isAny |= hasYaw(things[i].kind);
    if (!isAny) return;
    beginChange();
    foreach (i; ed.selection) {
        auto t = &things[i];
        if (t.kind == ThingKind.ramp) {
            auto mid = (t.a + t.b) * 0.5f;
            t.a = mid + turnY(t.a - mid, degrees);
            t.b = mid + turnY(t.b - mid, degrees);
            t.a = roundPoint(t.a);
            t.b = roundPoint(t.b);
        } else if (hasYaw(t.kind)) {
            auto yaw = t.yaw + degrees;
            while (yaw > 180) yaw -= 360;
            while (yaw <= -180) yaw += 360;
            t.yaw = yaw;
        }
    }
}

/// Turns a vector around Y like a positive yaw (counter-clockwise from above).
P3 turnY(P3 v, float degrees) {
    auto r = degrees * std.math.PI / 180.0;
    auto c = cast(float) std.math.cos(r), s = cast(float) std.math.sin(r);
    // Godot's rotation around Y: x' = x cos + z sin, z' = -x sin + z cos.
    return P3(v.x * c + v.z * s, v.y, -v.x * s + v.z * c);
}

float roundTo3(float v) {
    return cast(float) (std.math.round(v * 1000.0) / 1000.0);
}

P3 roundPoint(P3 p) {
    return P3(roundTo3(p.x), roundTo3(p.y), roundTo3(p.z));
}

/// The facing of a yaw: yaw 0 faces -Z.
P3 facing(float yaw) {
    auto r = yaw * std.math.PI / 180.0;
    return P3(cast(float) -std.math.sin(r), 0, cast(float) -std.math.cos(r));
}

/// Things with a box (box, ramp, pad); the rest are points.
bool isSolid(ThingKind kind) {
    return kind == ThingKind.box || kind == ThingKind.ramp || kind == ThingKind.pad;
}

immutable IStr[ThingKind.max + 1] kindNames = ["Box", "Ramp", "Pad", "Spawn", "Waypoint", "Pickup", "Dummy", "Sign", "Line"];

/// The 8 corners of a thing with a box, or the point 8 times.
P3[8] thingCorners(ref const Thing t) {
    P3[8] result;
    if (isSolid(t.kind)) {
        auto box = orientedBox(t);
        result = corners(box);
    } else {
        result[] = t.a;
    }
    return result;
}

// ---------------------------------------------------------------------------------------------------------------------
// The game folder and its assets.

string gameFolder;     /// The Godot project, without a trailing `/`.
string godotProgram = "godot";

string levelsFolder() {
    return gameFolder.length ? gameFolder ~ "/levels" : "";
}

/// Finds the game: `--game PATH`, else the folder above the editor's program, else above the working folder.
void findGameFolder(const(IStr)[] args) {
    foreach (i, arg; args) {
        if (arg == "--game" && i + 1 < args.length) gameFolder = std.path.absolutePath(cast(string) args[i + 1].idup);
        if (arg == "--godot" && i + 1 < args.length) godotProgram = args[i + 1].idup;
    }
    if (gameFolder.length == 0) {
        string[] candidates;
        auto exe = programFolder().idup;
        if (exe.length) candidates ~= [exe ~ "/..", exe];
        candidates ~= [std.file.getcwd() ~ "/..", std.file.getcwd()];
        foreach (c; candidates) {
            if (std.file.exists(c ~ "/project.godot")) {
                gameFolder = c;
                break;
            }
        }
    }
    if (gameFolder.length) gameFolder = std.path.buildNormalizedPath(std.path.absolutePath(gameFolder));
    while (gameFolder.length > 1 && gameFolder[$ - 1] == '/') gameFolder = gameFolder[0 .. $ - 1];
}

/// A texture of the game with its average color.
struct Tex {
    rl.Texture texture;
    Rgba average = Rgba(128, 128, 128, 255);
    bool isLoaded;
}

struct SurfaceTex {
    string name;
    Tex sprite;
}

SurfaceTex[] surfaces;     /// Every `surface_*.png` of `assets/sprites`, sorted by name.
string[] surfaceNames;  /// ditto, the names only (for popups).
Tex[string] sprites; /// Other sprites by file stem, like "health", "pickup_mg", "char_front".
string[] pickupKinds;   /// health ammo grenade weapon:...

Tex loadSprite(string path) {
    Tex result;
    if (!std.file.exists(path)) return result;
    auto cpath = std.string.toStringz(path);
    auto image = rl.LoadImage(cpath);
    if (image.data is null) return result;
    auto colors = rl.LoadImageColors(image);
    long r, g, b, count;
    foreach (i; 0 .. image.width * image.height) {
        auto c = colors[i];
        if (c.a < 128) continue;
        r += c.r;
        g += c.g;
        b += c.b;
        count += 1;
    }
    if (count) result.average = Rgba(cast(ubyte) (r / count), cast(ubyte) (g / count), cast(ubyte) (b / count), 255);
    rl.UnloadImageColors(colors);
    result.texture = rl.LoadTextureFromImage(image);
    rl.UnloadImage(image);
    rl.SetTextureFilter(result.texture, rl.TEXTURE_FILTER_POINT);
    rl.SetTextureWrap(result.texture, rl.TEXTURE_WRAP_REPEAT);
    result.isLoaded = result.texture.id != 0;
    return result;
}

void loadAssets() {
    surfaces = null;
    surfaceNames = null;
    pickupKinds = ["health", "ammo", "grenade"];
    auto folder = gameFolder ~ "/assets/sprites";
    if (gameFolder.length == 0 || !std.file.exists(folder)) return;
    string[] files;
    foreach (entry; std.file.dirEntries(folder, "*.png", std.file.SpanMode.shallow)) files ~= std.path.baseName(entry.name);
    import std.algorithm.sorting : sort;
    files.sort();
    foreach (file; files) {
        auto stem = std.path.stripExtension(file);
        auto path = folder ~ "/" ~ file;
        if (stem.length > 8 && stem[0 .. 8] == "surface_") {
            surfaces ~= SurfaceTex(stem[8 .. $], loadSprite(path));
            surfaceNames ~= stem[8 .. $];
        } else if (stem.length > 7 && stem[0 .. 7] == "pickup_") {
            sprites[stem] = loadSprite(path);
            pickupKinds ~= "weapon:" ~ stem[7 .. $];
        } else if (stem == "health" || stem == "ammo" || stem == "grenade" || stem == "char_front") {
            sprites[stem] = loadSprite(path);
        }
    }
}

void freeAssets() {
    foreach (ref s; surfaces) if (s.sprite.isLoaded) rl.UnloadTexture(s.sprite.texture);
    foreach (ref s; sprites) if (s.isLoaded) rl.UnloadTexture(s.texture);
    surfaces = null;
    sprites = null;
}

/// The texture of a surface, null when there is none.
Tex* surfaceSprite(string name) {
    foreach (ref s; surfaces) if (s.name == name) return &s.sprite;
    return null;
}

/// The sprite of a pickup kind, null when there is none.
Tex* pickupSprite(string kind) {
    string stem = kind;
    if (kind.length > 7 && kind[0 .. 7] == "weapon:") stem = "pickup_" ~ kind[7 .. $];
    return stem in sprites;
}

/// The fill color of a thing: its surface's average color.
Rgba thingColor(ref const Thing t) {
    auto name = t.kind == ThingKind.pad ? "pad" : t.surface;
    if (auto s = surfaceSprite(name)) return s.average;
    switch (t.kind) {
        case ThingKind.pad: return Rgba(220, 80, 200, 255);
        case ThingKind.ramp: return Rgba(150, 150, 170, 255);
        default: return Rgba(140, 140, 140, 255);
    }
}

// ---------------------------------------------------------------------------------------------------------------------
// The nav file next to the level: `levels/<stem>.nav`.

string navPath() {
    if (ed.path.length == 0) return "";
    return std.path.stripExtension(ed.path) ~ ".nav";
}

/// Reads the nav file again. Returns true when there is one.
bool loadNav() {
    ed.nav = Nav();
    ed.hasNav = false;
    ed.navTime = 0;
    auto path = navPath();
    if (path.length == 0 || !std.file.exists(path)) return false;
    try {
        ed.nav = parseNav(std.file.readText(path));
        ed.hasNav = true;
        ed.navTime = std.file.timeLastModified(path).stdTime;
    } catch (Exception) {
        return false;
    }
    return true;
}

/// The time of the nav file, 0 when there is none.
long navFileTime() {
    auto path = navPath();
    if (path.length == 0 || !std.file.exists(path)) return 0;
    try return std.file.timeLastModified(path).stdTime;
    catch (Exception) return 0;
}

Rgba navKindColor(string kind) {
    switch (kind) {
        case "walk": return Rgba(110, 220, 120, 255);
        case "jump": return Rgba(250, 220, 80, 255);
        case "duck": return Rgba(250, 150, 60, 255);
        case "pad": return Rgba(240, 100, 230, 255);
        case "drop": return Rgba(90, 170, 250, 255);
        default: return Rgba(200, 200, 200, 255);
    }
}
