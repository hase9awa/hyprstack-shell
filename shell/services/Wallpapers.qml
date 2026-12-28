pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Hyprstack.Config
import Hyprstack.Models
import qs.services
import qs.utils

Searcher {
    id: root

    readonly property string currentNamePath: `${Paths.state}/wallpaper/path.txt`
    readonly property list<string> smartArg: GlobalConfig.services.smartScheme ? [] : ["--no-smart"]

    property bool showPreview: false
    readonly property string current: showPreview ? previewPath : actualCurrent
    property string previewPath
    property string actualCurrent
    property bool previewColourLock
    property bool pendingPreviewClear

    // The CLI decodes wallpapers with PIL, and its random mode only takes
    // these suffixes (shell/assets/hyprstack_cli.py). Anything else would
    // fail on every attempt, so the automatic change leaves it out.
    readonly property list<string> changeableSuffixes: ["png", "jpg", "jpeg", "webp", "gif"]

    // Wallpapers in a stable order, so "next" means the same thing after a
    // restart or after the folder contents change.
    readonly property list<string> orderedPaths: {
        const paths = [];
        for (const entry of list) {
            if (changeableSuffixes.includes(entry.suffix.toLowerCase()))
                paths.push(entry.path);
        }
        paths.sort((a, b) => a.localeCompare(b));
        return paths;
    }
    // Random order draws from a shuffled bag, so every wallpaper is shown
    // once before any repeats. The bag is saved on each successful change to
    // continue the rotation after a restart.
    property var randomBag: []
    readonly property bool canAdvance: autoStateLoaded && GlobalConfig.background.enabled
        && GlobalConfig.background.wallpaperEnabled && !showPreview && !GameMode.wallpaperSuppressed
        && !changeProc.running && availablePaths().length > 1
    property bool autoStateLoaded: false
    // Images the CLI refused once are skipped for the rest of the session
    // instead of trapping "next" on the same broken file.
    property var failedPaths: []

    onListChanged: root.failedPaths = []

    function availablePaths(): list<string> {
        return root.orderedPaths.filter(path => !root.failedPaths.includes(path));
    }

    function currentIndex(paths: list<string>): int {
        const exact = paths.indexOf(root.actualCurrent);
        if (exact >= 0)
            return exact;

        // path.txt holds the CLI's resolved path, which differs from the
        // model's when the wallpaper folder is reached through a symlink.
        for (const entry of root.list) {
            if (entry.relativePath && root.actualCurrent.endsWith(`/${entry.relativePath}`)) {
                const index = paths.indexOf(entry.path);
                if (index >= 0)
                    return index;
            }
        }
        return -1;
    }

    function nextSequential(paths: list<string>): string {
        const index = root.currentIndex(paths);
        return paths[(index + 1) % paths.length];
    }

    function nextRandom(paths: list<string>): string {
        const current = paths[root.currentIndex(paths)];
        let bag = root.randomBag.filter(path => paths.includes(path) && path !== current);
        if (!bag.length) {
            bag = [...paths];
            for (let i = bag.length - 1; i > 0; i--) {
                const j = Math.floor(Math.random() * (i + 1));
                const swap = bag[i];
                bag[i] = bag[j];
                bag[j] = swap;
            }
            // The bag is drawn from its end; keep the first draw from
            // repeating the wallpaper already on screen.
            if (bag.length > 1 && bag[bag.length - 1] === current) {
                const swap = bag[0];
                bag[0] = bag[bag.length - 1];
                bag[bag.length - 1] = swap;
            }
        }
        const next = bag.pop();
        changeProc.remaining = bag;
        return next;
    }

    function changeTo(target: string): bool {
        if (!target || changeProc.running)
            return false;
        changeProc.target = target;
        changeProc.running = true;
        return true;
    }

    // Shared by the automatic tick and the Next button, so both follow the
    // configured order.
    function next(): bool {
        if (!root.canAdvance)
            return false;
        changeProc.remaining = null;
        const paths = root.availablePaths();
        return root.changeTo(GlobalConfig.background.autoChange.order === WallpaperOrder.Random
            ? root.nextRandom(paths)
            : root.nextSequential(paths));
    }

    // The base directory is passed in rather than read from Paths here:
    // during a folder switch the path has already changed while the entries
    // still belong to the old folder, so callers pin it to the folder their
    // list was built from.
    function getCategoryFor(w: FileSystemEntry, baseDir: string): string {
        let category = w.parentDir.slice(baseDir.length + 1);
        if (category.includes("/"))
            category = category.slice(0, category.indexOf("/"));
        return category;
    }

    function setRandom(): void {
        // The CLI only knows the environment variable and its own default, so
        // the folder shown in the settings is passed to it explicitly.
        Quickshell.execDetached(["hyprstack", "wallpaper", "-r", Paths.wallsdir, ...smartArg]);
    }

    function setWallpaper(path: string): void {
        actualCurrent = path;
        failedPaths = failedPaths.filter(failed => failed !== path);
        Quickshell.execDetached(["hyprstack", "wallpaper", "-f", path, ...smartArg]);
    }

    function preview(path: string): void {
        previewPath = path;
        showPreview = true;
        pendingPreviewClear = false;

        if (Colours.scheme === "dynamic")
            requestPreviewColours();
        else
            Colours.showPreview = false;
    }

    function requestPreviewColours(): void {
        if (!showPreview || Colours.scheme !== "dynamic" || getPreviewColoursProc.running)
            return;
        getPreviewColoursProc.requestedPath = previewPath;
        getPreviewColoursProc.running = true;
    }

    function stopPreview(): void {
        showPreview = false;
        if (previewColourLock)
            pendingPreviewClear = true;
        else
            Colours.showPreview = false;
    }

    onPreviewColourLockChanged: {
        if (!previewColourLock && pendingPreviewClear)
            Colours.showPreview = false;
    }

    list: wallpapers.entries
    // True while the folder scan runs in the background. Derived lists, such
    // as the wallpaper grid, wait for it so a folder switch applies in one
    // rebuild instead of measuring the old entries against the new folder.
    readonly property bool scanning: wallpapers.loading
    key: "relativePath"
    useFuzzy: GlobalConfig.launcher.useFuzzy.wallpapers
    extraOpts: useFuzzy ? ({}) : ({
            forward: false
        })

    IpcHandler {
        function get(): string {
            return root.actualCurrent;
        }

        function set(path: string): void {
            root.setWallpaper(path);
        }

        function list(): string {
            return root.list.map(w => w.path).join("\n");
        }

        target: "wallpaper"
    }

    FileView {
        path: root.currentNamePath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            root.actualCurrent = text().trim();
            root.previewColourLock = false;
        }
        onLoadFailed: {
            root.actualCurrent = "";
            root.previewColourLock = false;
        }
    }

    // The random bag is the only part of the rotation that cannot be derived
    // from path.txt and the wallpapers folder, so it is kept beside them.
    FileView {
        id: autoState

        path: `${Paths.state}/wallpaper/auto.json`
        printErrors: false
        onLoaded: {
            root.autoStateLoaded = true;
            root.randomBag = autoStateAdapter.randomBag;
        }
        onLoadFailed: root.autoStateLoaded = true
        onAdapterUpdated: if (root.autoStateLoaded) writeAdapter()

        JsonAdapter {
            id: autoStateAdapter

            property list<string> randomBag: []
        }
    }

    FileSystemModel {
        id: wallpapers

        recursive: true
        path: Paths.wallsdir
        filter: FileSystemModel.Images
    }

    // One shared tick for both orders: every interval runs one change.
    // Paused while the wallpaper is hidden, a settings preview is open or
    // game mode suppresses wallpaper changes.
    Timer {
        id: autoChangeTimer

        readonly property bool allowed: GlobalConfig.background.autoChange.enabled
            && GlobalConfig.background.enabled
            && GlobalConfig.background.wallpaperEnabled
            && !GameMode.wallpaperSuppressed
            && !root.showPreview

        interval: Math.max(10000, GlobalConfig.background.autoChange.interval)
        repeat: true
        running: allowed && root.autoStateLoaded && root.availablePaths().length > 1
        onTriggered: root.next()
    }

    Process {
        id: changeProc

        property string target
        property var remaining: null

        command: ["hyprstack", "wallpaper", "-f", target, ...root.smartArg]
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0 || exitStatus !== 0) {
                console.warn(`Unable to change wallpaper: ${target}`);
                root.failedPaths = [...root.failedPaths, target];
                return;
            }
            root.actualCurrent = target;
            if (remaining !== null) {
                root.randomBag = remaining;
                autoStateAdapter.randomBag = remaining;
            }
            // A change, automatic or forced from the button, starts the
            // interval over.
            if (autoChangeTimer.running)
                autoChangeTimer.restart();
        }
    }

    Process {
        id: getPreviewColoursProc

        property string requestedPath
        command: ["hyprstack", "wallpaper", "-p", requestedPath, ...root.smartArg]
        onExited: if (requestedPath !== root.previewPath) Qt.callLater(root.requestPreviewColours)
        stdout: StdioCollector {
            onStreamFinished: {
                // A cancelled preview must not replace the selected static
                // theme when its asynchronous colour extraction finishes.
                if (!root.showPreview || Colours.scheme !== "dynamic" || getPreviewColoursProc.requestedPath !== root.previewPath)
                    return;
                Colours.load(text, true);
                Colours.showPreview = true;
            }
        }
    }
}
