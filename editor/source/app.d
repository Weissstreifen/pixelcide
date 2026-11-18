/// Paper Editor: the level editor of Paper Arena, in the style of the classic three-view editors. Top (X/Z), Front
/// (X/Y) and Side (Z/Y) views and a 3D preview share the selection; the panel on the right edits every field of the
/// selected thing. It runs on the studio shell of parin_kit (`parin_kit.core.tool`) and reads and writes level files
/// through `common/source/paper/levelfile.d`, like the game's server.
///
/// `paper_editor [--game PATH] [--godot PROGRAM] [file.level]`. For tests without the desktop:
/// `tools/shot.sh $PWD/paper_editor /abs/out.png --script "..."` with the steps of `parin_kit.core.tool.harness` and
/// the ones of `scriptStep` below.
module app;

import parin;
import parin_kit.core.tool;
import paper.levelfile : Level, Thing, ThingKind, P3 = Vec3, writeLevel, thingLine, num;
import leveldoc;
import views;
import panels;
import programs_run;
static import std.file;
static import std.path;
static import std.conv;

enum appName = "Paper Editor";

// ---------------------------------------------------------------------------------------------------------------------
// The document for the shell.

bool isDirty() {
    return ed.history.isDirty;
}

IStr documentPath() {
    return ed.path;
}

IStr documentName() {
    // A new level is saved as its name, like "new_level.level".
    static char[64] buffer;
    auto name = lv().name;
    auto length = 0;
    foreach (c; name) {
        if (length >= buffer.length) break;
        if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')) buffer[length++] = c;
        else if (c >= 'A' && c <= 'Z') buffer[length++] = cast(char) (c - 'A' + 'a');
        else if (length && buffer[length - 1] != '_') buffer[length++] = '_';
    }
    while (length && buffer[length - 1] == '_') length -= 1;
    return length ? buffer[0 .. length] : "level";
}

IStr saveFolder() {
    return ed.path.length ? "" : levelsFolder();
}

bool saveTo(IStr path) {
    endEdit();
    if (!writeTextFileSafely(path, levelText())) return false;
    ed.path = path.idup;
    ed.history.markSaved();
    if (navFileTime() != ed.navTime) loadNav();
    return true;
}

bool openPath(IStr path) {
    Level level;
    string error;
    if (!readLevelFile(path, level, error)) {
        toast("Can't read {}".fmt(baseName(path)));
        return false;
    }
    cancelDrag();
    setLevel(level, path.idup);
    needsFit = true;
    if (error.length) openMessage("Open level", "Some lines of " ~ std.path.baseName(cast(string) path) ~ " could not be read and are kept as they are (" ~ error ~ ").");
    else toast("Opened {}".fmt(baseName(path)));
    return true;
}

void newLevel() {
    cancelDrag();
    setLevel(blankLevel(), "");
    needsFit = true;
}

// ---------------------------------------------------------------------------------------------------------------------
// Commands.

enum Command : ubyte {
    newLevel, open, save, saveAs, quit,
    undo, redo, duplicate, remove, selectAll, deselect, turnLeft, turnRight, levelName,
    toolSelect, toolBox, toolRamp, toolPad, toolSpawn, toolWaypoint, toolPickup, toolDummy, toolSign,
    playLevel, bakeNav, stopBake, reloadNav, godotProgram,
    fitView, fitSelection, zoom100, grid, snapToGrid, nav, preview, uiSmaller, uiBigger,
    help, about,
}

alias MenuInfo = MenuOf!Command;
enum menuSeparator = cast(Command) 255;

immutable CommandInfo[Command.max + 1] commandInfos = [
    CommandInfo("New", "Ctrl+N", Keyboard.n, true),
    CommandInfo("Open...", "Ctrl+O", Keyboard.o, true),
    CommandInfo("Save", "Ctrl+S", Keyboard.s, true),
    CommandInfo("Save as...", "Ctrl+Shift+S", Keyboard.s, true, true),
    CommandInfo("Quit", "Ctrl+Q", Keyboard.q, true),
    CommandInfo("Undo", "Ctrl+Z", Keyboard.z, true),
    CommandInfo("Redo", "Ctrl+Y", Keyboard.y, true),
    CommandInfo("Duplicate", "Ctrl+D", Keyboard.d, true),
    CommandInfo("Delete", "Ctrl+Del", Keyboard.del, true),
    CommandInfo("Select all", "Ctrl+A", Keyboard.a, true),
    CommandInfo("Deselect", "Ctrl+Shift+A", Keyboard.a, true, true),
    CommandInfo("Turn left 15°", "R", Keyboard.r),
    CommandInfo("Turn right 15°", "Shift+R", Keyboard.r, false, true),
    CommandInfo("Level name...", "", Keyboard.none),
    CommandInfo("Select", "Ctrl+1", Keyboard.n1, true),
    CommandInfo("Box", "Ctrl+2", Keyboard.n2, true),
    CommandInfo("Ramp", "Ctrl+3", Keyboard.n3, true),
    CommandInfo("Pad", "Ctrl+4", Keyboard.n4, true),
    CommandInfo("Spawn", "Ctrl+5", Keyboard.n5, true),
    CommandInfo("Waypoint", "Ctrl+6", Keyboard.n6, true),
    CommandInfo("Pickup", "Ctrl+7", Keyboard.n7, true),
    CommandInfo("Dummy", "Ctrl+8", Keyboard.n8, true),
    CommandInfo("Sign", "Ctrl+9", Keyboard.n9, true),
    CommandInfo("Play level", "Ctrl+P", Keyboard.p, true),
    CommandInfo("Bake nav", "Ctrl+B", Keyboard.b, true),
    CommandInfo("Stop the bake", "", Keyboard.none),
    CommandInfo("Read nav again", "", Keyboard.none),
    CommandInfo("Godot program...", "", Keyboard.none),
    CommandInfo("Fit to view", "F", Keyboard.f),
    CommandInfo("Fit to selection", "Shift+F", Keyboard.f, false, true),
    CommandInfo("Zoom 100%", "Ctrl+0", Keyboard.n0, true),
    CommandInfo("Grid", "", Keyboard.none),
    CommandInfo("Snap to grid", "", Keyboard.none),
    CommandInfo("Nav", "N", Keyboard.n),
    CommandInfo("3D preview", "", Keyboard.none),
    CommandInfo("UI smaller", "Ctrl+F1", Keyboard.f1, true),
    CommandInfo("UI bigger", "Ctrl+F2", Keyboard.f2, true),
    CommandInfo("Shortcuts", "F1", Keyboard.f1),
    CommandInfo("About Paper Editor", "", Keyboard.none),
];

immutable MenuInfo[] menus = [
    MenuInfo("File", [Command.newLevel, Command.open, menuSeparator, Command.save, Command.saveAs, menuSeparator, Command.quit]),
    MenuInfo("Edit", [Command.undo, Command.redo, menuSeparator, Command.duplicate, Command.remove, menuSeparator,
        Command.selectAll, Command.deselect, menuSeparator, Command.turnLeft, Command.turnRight, menuSeparator, Command.levelName]),
    MenuInfo("Tools", [Command.toolSelect, menuSeparator, Command.toolBox, Command.toolRamp, Command.toolPad, menuSeparator,
        Command.toolSpawn, Command.toolWaypoint, Command.toolPickup, Command.toolDummy, Command.toolSign]),
    MenuInfo("Level", [Command.playLevel, menuSeparator, Command.bakeNav, Command.stopBake, Command.reloadNav, menuSeparator, Command.godotProgram]),
    MenuInfo("View", [Command.fitView, Command.fitSelection, Command.zoom100, menuSeparator, Command.grid, Command.snapToGrid,
        Command.nav, Command.preview, menuSeparator, Command.uiSmaller, Command.uiBigger]),
    MenuInfo("Help", [Command.help, Command.about]),
];

Commands!Command commands;

bool isCommandEnabled(Command command) {
    switch (command) {
        case Command.undo: return ed.history.canUndo;
        case Command.redo: return ed.history.canRedo;
        case Command.duplicate, Command.remove, Command.deselect, Command.fitSelection: return ed.selection.length > 0;
        case Command.turnLeft, Command.turnRight:
            foreach (i; ed.selection) if (hasYaw(things[i].kind)) return true;
            return false;
        case Command.playLevel, Command.bakeNav: return gameFolder.length > 0 && !isBaking();
        case Command.stopBake: return isBaking();
        case Command.reloadNav: return ed.path.length > 0;
        case Command.uiSmaller: return uiScale > minUiScale;
        case Command.uiBigger: return uiScale < maxUiScale;
        default: return true;
    }
}

bool isCommandOn(Command command) {
    switch (command) {
        case Command.grid: return isGridVisible;
        case Command.snapToGrid: return isSnapping;
        case Command.nav: return isNavVisible;
        case Command.preview: return isIsoVisible;
        default:
            if (command >= Command.toolSelect && command <= Command.toolSign) return tool == command - Command.toolSelect;
            return false;
    }
}

static immutable IStr[2][] mouseHelp = [
    ["Left click", "Select; again on the same spot: the next thing under it"],
    ["Shift+click", "Add to or take from the selection"],
    ["Left drag", "Move the selection in the view's plane (snapped)"],
    ["Ctrl+drag", "Box select (Shift+drag adds)"],
    ["Handles", "Resize boxes and pads, move the ends of ramps"],
    ["Middle drag", "Pan (or Space+drag)"],
    ["Wheel", "Zoom at the cursor"],
    ["Arrows", "Nudge by the snap step in the hovered view"],
    ["Page up/down", "Nudge up and down"],
    ["Del", "Delete the selection"],
    ["Esc", "Back to Select, then deselect"],
];

void runCommand(Command command) {
    final switch (command) {
        case Command.newLevel: askToDiscard(&newLevel); break;
        case Command.open:
            static void chosen(int task, IStr path) {
                askToOpen(path);
            }
            openFileDialog(FileRequest(0, "Open level", ".level", false, "", &chosen, ed.path.length ? "" : levelsFolder()));
            break;
        case Command.save: saveDocument(); break;
        case Command.saveAs: saveDocumentAs(); break;
        case Command.quit: askToQuit(); break;
        case Command.undo: if (undo()) toast("Undo"); break;
        case Command.redo: if (redo()) toast("Redo"); break;
        case Command.duplicate: duplicateSelection(isSnapping ? gridSnap : 0.5f); break;
        case Command.remove: deleteSelection(); break;
        case Command.selectAll: selectAll(); break;
        case Command.deselect: ed.selection = null; break;
        case Command.turnLeft: rotateSelection(15); break;
        case Command.turnRight: rotateSelection(-15); break;
        case Command.levelName:
            static void named(int task, IStr text) {
                if (text == lv().name) return;
                beginChange();
                lv().name = text.idup;
            }
            static IStr check(int task, IStr text) {
                foreach (c; text) if (c == '"') return "The name can't have a \"";
                return text.length ? null : "The name can't be empty";
            }
            openTextDialog(TextRequest(0, "Level name", "The name the game shows for the level.", lv().name, "Rename", "", &named, &check));
            break;
        case Command.toolSelect, Command.toolBox, Command.toolRamp, Command.toolPad, Command.toolSpawn, Command.toolWaypoint,
            Command.toolPickup, Command.toolDummy, Command.toolSign:
            cancelDrag();
            tool = cast(Tool) (command - Command.toolSelect);
            break;
        case Command.playLevel: playLevel(); break;
        case Command.bakeNav: bakeNav(); break;
        case Command.stopBake: stopBake(); break;
        case Command.reloadNav:
            toast(loadNav() ? "Nav: {} nodes, {} links".fmt(ed.nav.nodes.length, ed.nav.links.length) : "No {} yet".fmt(std.path.baseName(navPath())));
            break;
        case Command.godotProgram: askGodotProgram(); break;
        case Command.fitView: fitViews(); break;
        case Command.fitSelection: foreach (v; 0 .. 4) fitView(v, true); break;
        case Command.zoom100: zoomViews(8); break;
        case Command.grid: isGridVisible = !isGridVisible; break;
        case Command.snapToGrid: isSnapping = !isSnapping; break;
        case Command.nav: isNavVisible = !isNavVisible; break;
        case Command.preview: isIsoVisible = !isIsoVisible; needsLayoutFit = true; break;
        case Command.uiSmaller: changeUiScale(-1); break;
        case Command.uiBigger: changeUiScale(1); break;
        case Command.help: openHelp([HelpSection("Mouse and keys", mouseHelp)], commandInfos[]); break;
        case Command.about:
            openMessage("About Paper Editor", "The level editor of Paper Arena. Top, Front and Side views with a 3D preview; levels are the plain text files of levels/ (docs/level_format.md). Zoom 100% shows the surface textures at one screen pixel per texture pixel.");
            break;
    }
}

bool runCommandNamed(IStr name) {
    Command command;
    if (!commandNamed!Command(name, command)) return false;
    commands.runIfEnabled(command);
    return true;
}

bool isBusy() {
    return isShellBusy() || isMenuOpen() || isContextMenuOpen();
}

void updateKeys() {
    if (isTyping() || isBusy() || !hasKeyboard()) return;
    Command command;
    if (pressedCommand(commands, command)) {
        commands.runIfEnabled(command);
        return;
    }
    if (isCtrlDown() || isAltDown()) return;
    if (pressed(Keyboard.del) || pressed(Keyboard.backspace)) deleteSelection();
    if (pressed(Keyboard.esc)) {
        if (isDragging()) cancelDrag();
        else if (tool != Tool.select) tool = Tool.select;
        else ed.selection = null;
    }
    if (pressed(Keyboard.left)) nudge(-1, 0, 0);
    if (pressed(Keyboard.right)) nudge(1, 0, 0);
    if (pressed(Keyboard.up)) nudge(0, -1, 0);
    if (pressed(Keyboard.down)) nudge(0, 1, 0);
    if (pressed(Keyboard.pageUp)) nudge(0, 0, 1);
    if (pressed(Keyboard.pageDown)) nudge(0, 0, -1);
}

// ---------------------------------------------------------------------------------------------------------------------
// The frame.

struct Layout {
    Rect menuBar, toolbar, status, right, canvas;
}

Layout layout;

void computeLayout() {
    auto frame = studioFrame(screenArea());
    layout.menuBar = frame.menuBar;
    layout.toolbar = frame.toolbar;
    layout.status = frame.status;
    auto cut = Cut(frame.body);
    layout.right = sidePanelCut(cut, PanelSide.right, u(200));
    layout.canvas = cut.rest;
    layoutViews(layout.canvas);
}

bool update(float dt) {
    beginStudio(dt);
    computeLayout();
    if (needsLayoutFit) {
        needsLayoutFit = false;
        needsFit = true;
    }
    if (needsFit && layout.canvas.w > 0) {
        needsFit = false;
        fitViews();
    }
    updateBake(dt);
    updateKeys();
    updateViews(!isBusy());
    updatePanelEdit(isDragging());
    foreach (v; 0 .. 4) drawView(v);
    markSpot("views", layout.canvas);
    drawPropertyPanel(layout.right);
    drawToolBar(layout.toolbar);
    drawStatusBar(layout.status);
    auto extra = "{} things".fmt(things.length);
    drawMenuBar(layout.menuBar, commands, documentBarText(extra));
    drawOpenMenu(commands);
    return endStudio();
}

// ---------------------------------------------------------------------------------------------------------------------
// Tests, settings and the session.

/// The steps of the editor, besides the ones of the harness:
/// `top:X,Z`, `front:X,Y`, `side:Z,Y` move the mouse to a world point in that view; `select:N` selects thing N
/// (0-based, `select:-1` none, `select:1,4,7` several); `tool:NAME` picks a tool (`box`, `ramp`, ...);
/// `set:NAME=VALUE` sets `snap`, `snapping`, `base`, `height`; `fit` fits the views.
bool scriptStep(IStr name, IStr value) {
    switch (name) {
        case "top", "front", "side":
            auto v = name == "top" ? ViewKind.top : (name == "front" ? ViewKind.front : ViewKind.side);
            auto p = scriptPoint(value);
            Vec2 q = v == ViewKind.top ? p : (v == ViewKind.front ? Vec2(p.x, -p.y) : Vec2(-p.x, -p.y));
            moveScriptMouse(planeToScreen(v, q));
            return true;
        case "select":
            ed.selection = null;
            IStr rest = value;
            while (rest.length) {
                auto comma = rest.findStart(',');
                auto part = comma < 0 ? rest : rest[0 .. comma];
                rest = comma < 0 ? "" : rest[comma + 1 .. $];
                auto i = cast(int) toSigned(part).getOr(-1);
                if (i >= 0 && i < things.length) ed.selection ~= i;
            }
            return true;
        case "tool":
            foreach (i, n; toolNames) {
                char[16] lower;
                foreach (k, c; n) lower[k] = (c >= 'A' && c <= 'Z') ? cast(char) (c + 32) : c;
                if (lower[0 .. n.length] == value) tool = cast(Tool) i;
            }
            return true;
        case "set":
            auto eq = value.findStart('=');
            if (eq < 0) return true;
            auto key = value[0 .. eq];
            auto number = cast(float) toFloating(value[eq + 1 .. $]).getOr(0);
            if (key == "snap") gridSnap = number;
            else if (key == "snapping") isSnapping = number != 0;
            else if (key == "base") workBase = number;
            else if (key == "height") workHeight = number;
            return true;
        case "fit": fitViews(); return true;
        default: return false;
    }
}

/// The values for `print:NAME` and `expect:NAME=VALUE`: `count`, `selected` (the count), `sel` (the first selected
/// index), `line` (the file line of the selected thing, spaces as `_`), `line:N` (of thing N), `dirty`, `undo`,
/// `tool`, `name`, `nav` (nodes), `path`, `hovered` (the thing under the mouse).
IStr scriptQuery(IStr name) {
    static string keep;
    static string lineOf(int i) {
        if (i < 0 || i >= things.length) return "none";
        auto text = thingLine(things[i]).dup;
        foreach (ref c; text) if (c == ' ') c = '_';
        return cast(string) text;
    }
    if (name == "count") return keep = std.conv.to!string(things.length);
    if (name == "selected") return keep = std.conv.to!string(ed.selection.length);
    if (name == "sel") return keep = std.conv.to!string(ed.selection.length ? ed.selection[0] : -1);
    if (name == "line") return keep = lineOf(ed.selection.length ? ed.selection[0] : -1);
    if (name.length > 5 && name[0 .. 5] == "line:") return keep = lineOf(cast(int) toSigned(name[5 .. $]).getOr(-1));
    if (name == "dirty") return isDirty() ? "1" : "0";
    if (name == "undo") return keep = std.conv.to!string(ed.history.undoCount);
    if (name == "tool") return toolNames[tool];
    if (name == "name") return lv().name;
    if (name == "nav") return keep = std.conv.to!string(ed.nav.nodes.length);
    if (name == "path") return ed.path;
    if (name == "hovered") return keep = std.conv.to!string(hoveredThing);
    return null;
}

void loadSettings(ref SettingsFile settings) {
    godotProgram = settings.get("godot", godotProgram).idup;
    isGridVisible = settings.getBool("grid", true);
    isSnapping = settings.getBool("snapping", true);
    isNavVisible = settings.getBool("nav", true);
    isIsoVisible = settings.getBool("preview", true);
    auto s = settings.getInt("snapQuarters", 2);
    gridSnap = clamp(s, 1, 8) * 0.25f;
}

void saveSettings(ref SettingsFile settings) {
    settings.set("godot", godotProgram);
    settings.set("grid", isGridVisible ? "1" : "0");
    settings.set("snapping", isSnapping ? "1" : "0");
    settings.set("nav", isNavVisible ? "1" : "0");
    settings.set("preview", isIsoVisible ? "1" : "0");
    settings.set("snapQuarters", "{}".fmt(cast(int) (gridSnap * 4 + 0.5f)));
}

void saveSession() {
    if (isTestRun) return;
    writeTextFileSafely(configPath("session.level"), levelText());
    auto state = SessionState();
    scope (exit) state.free();
    state.path.append(ed.path);
    state.isDirty = isDirty();
    state.save();
}

bool loadSession() {
    auto state = SessionState();
    scope (exit) state.free();
    if (!state.load()) return false;
    Level level;
    string error;
    if (!readLevelFile(configPath("session.level"), level, error)) return false;
    setLevel(level, state.path.items.idup);
    if (state.isDirty) ed.history.markChanged();
    return true;
}

void ready() {
    setWindowMinSize(1000, 640);
    findGameFolder(envArgs);
    auto config = StudioConfig(appName, "paper_editor", "level", ".level");
    config.isDirty = &isDirty;
    config.documentPath = &documentPath;
    config.documentName = &documentName;
    config.saveTo = &saveTo;
    config.openPath = &openPath;
    config.saveFolder = &saveFolder;
    config.loadSettings = &loadSettings;
    config.saveSettings = &saveSettings;
    config.scriptStep = &scriptStep;
    config.scriptQuery = &scriptQuery;
    config.runCommandNamed = &runCommandNamed;
    config.newDocument = &newLevel;
    startStudio(config);
    // `--godot` wins over the setting.
    foreach (i, arg; envArgs) if (arg == "--godot" && i + 1 < envArgs.length) godotProgram = envArgs[i + 1].idup;
    commands = Commands!Command(commandInfos[], menus, &runCommand, &isCommandEnabled, &isCommandOn);
    commands.openRecent = &askToOpen;
    commands.recentExtensions = ".level";
    commands.redo = Command.redo;
    loadAssets();
    auto isOpen = false;
    if (studioArgs.file.length) isOpen = openPath(absolutePath(studioArgs.file));
    if (!isOpen && !studioArgs.isFresh) isOpen = loadSession();
    if (!isOpen && gameFolder.length && std.file.exists(levelsFolder() ~ "/arena_01.level")) isOpen = openPath(levelsFolder() ~ "/arena_01.level");
    if (!isOpen) newLevel();
    if (gameFolder.length == 0) toast("No game folder: start with --game PATH");
}

void finish() {
    saveSession();
    freeBake();
    finishStudio();
    freeAssets();
    ed.history.free();
}

mixin runGame!(ready, update, finish, 1600, 960, appName);
