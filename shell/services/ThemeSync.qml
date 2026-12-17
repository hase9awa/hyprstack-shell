pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Hyprstack
import Hyprstack.Config
import Hyprstack.I18n
import qs.utils

Singleton {
    id: root

    readonly property bool busy: process.running || debounce.running
    property bool pending
    property var errors: []
    property var skipped: []
    // Keep the shell's allocator defaults out of applications we launch.
    property var launchEnvironment: Quickshell.env("HYPRSTACK_DEFAULT_MALLOC_CONF") === "1"
        ? { MALLOC_CONF: null, HYPRSTACK_DEFAULT_MALLOC_CONF: null } : ({})
    readonly property var options: {
        const config = GlobalConfig.appearance.themeSync;
        return {enabled: config.enabled, gtk: config.gtk, qt: config.qt, java: config.java,
            system: config.system, terminals: config.terminals, liveReload: config.liveReload,
            kitty: config.kitty, foot: config.foot, alacritty: config.alacritty, wezterm: config.wezterm,
            ghostty: config.ghostty, konsole: config.konsole, xfce4Terminal: config.xfce4Terminal,
            gnomeTerminal: config.gnomeTerminal, tilix: config.tilix, xterm: config.xterm};
    }
    property string payload

    function requestSync(): void {
        debounce.restart();
    }

    function exec(command, workingDirectory = ""): void {
        // A detached launch reports nothing, so a command that is not
        // installed leaves a button looking broken. Say it instead.
        if (command.length > 0 && !CUtils.findExecutable(command[0])) {
            Toaster.toast(Tr.tr("Cannot open this"),
                Tr.tr("%1 is not installed. Pick another application in Settings.").arg(command[0]),
                "error", Toast.Error);
            return;
        }

        // Quickshell launches children with its startup environment, even after
        // qputenv(). Supply the current overrides explicitly for every launch.
        Quickshell.execDetached({command: command, workingDirectory: workingDirectory,
            environment: root.launchEnvironment});
    }

    function launchEntry(entry: DesktopEntry, argument: string): void {
        const command = entry.runInTerminal
            ? [...GlobalConfig.general.apps.terminal, `${Quickshell.shellDir}/assets/wrap_term_launch.sh`, ...entry.command]
            : entry.command;
        exec(argument ? [...command, argument] : command, entry.workingDirectory);
    }

    onOptionsChanged: requestSync()

    IpcHandler {
        function apply(): void { root.requestSync(); }

        function status(): string {
            return JSON.stringify({enabled: root.options.enabled, busy: root.busy,
                errors: root.errors, skipped: root.skipped});
        }

        target: "themeSync"
    }

    FileView {
        path: `${Paths.state}/scheme.json`
        watchChanges: true
        onFileChanged: { reload(); root.requestSync(); }
        onLoaded: root.requestSync()
    }

    Timer {
        id: debounce

        interval: 200
        onTriggered: {
            if (process.running) {
                root.pending = true;
                return;
            }
            root.pending = false;
            root.payload = JSON.stringify(root.options);
            process.stdinEnabled = true;
            process.running = true;
        }
    }

    Process {
        id: process

        command: ["python3", Paths.toLocalFile(Qt.resolvedUrl("../assets/theme_sync.py")), "--settings-stdin"]
        onStarted: {
            write(root.payload);
            stdinEnabled = false;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const report = JSON.parse(text);
                    root.errors = report.errors ?? [];
                    root.skipped = report.skipped ?? [];
                    root.launchEnvironment = Object.assign({}, root.launchEnvironment, report.environment ?? {});
                    CUtils.setThemeEnvironment(report.environment ?? {});
                } catch (error) {
                    root.errors = [Tr.tr("Unable to synchronize application colours: %1").arg(error)];
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            if ((exitCode !== 0 || exitStatus !== 0) && !root.errors.length)
                root.errors = [Tr.tr("Unable to synchronize application colours")];
            if (root.pending)
                root.requestSync();
        }
    }
}
