"""Exercise the QML NetworkManager service on a private bus with a fake nmcli."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
FAKE_NMCLI = r'''#!/bin/sh
echo "$*" >> "$NET_FIXTURE/calls"
case "$*" in
    monitor)
        while [ ! -f "$NET_FIXTURE/emit" ]; do sleep .05; done
        echo BURST >> "$NET_FIXTURE/calls"
        for i in 1 2 3 4 5 6 7 8; do echo 'device changed'; done
        exec sleep 60 ;;
    'device wifi connect needs-secret') sleep .1; echo 'Secrets were required for this activation' >&2; exit 10 ;;
    'connection show unrelated') echo 'Secrets were required for an unrelated query' >&2; exit 10 ;;
    'device wifi connect superseded') sleep .2; echo failure >&2; exit 10 ;;
    'device wifi connect changed password fixture bssid AA:BB') echo 'Secrets were required' >&2; exit 10 ;;
    *'connection show id changed') printf '%s\n' 'connection.uuid:fixture-uuid' '802-11-wireless.ssid:changed' '802-11-wireless-security.key-mgmt:sae' ;;
    'device wifi connect retry')
        if [ ! -f "$NET_FIXTURE/retried" ]; then touch "$NET_FIXTURE/retried"; exit 10; fi ;;
    'radio wifi') echo enabled ;;
    *'d w') printf '%s\n' 'yes:80:2412:Lab\:A\\B:AA\:BB:WPA2' ;;
    *'device status') printf '%s\n' 'wlan0:wifi:connected:Lab\:A\\B' 'ppp0:ppp:connected:PPPoE Profile' ;;
    'device show wlan0') echo 'IP4.ADDRESS[1]: 192.0.2.1/24' ;;
    *'NAME,TYPE,AUTOCONNECT connection show') printf '%s\n' 'Profile\:1:802-11-wireless:yes' 'Ethernet:802-3-ethernet:yes' 'PPPoE Profile:pppoe:yes' 'Backup PPPoE:pppoe:yes' ;;
    *'connection show Profile:1') printf '%s\n' '802-11-wireless.ssid:Lab\:A\\B' '802-11-wireless-security.key-mgmt:sae' ;;
    *'connection show Ethernet') printf '%s\n' 'connection.interface-name:eth0' ;;
    '--show-secrets -t -f pppoe.username,pppoe.password,pppoe.service,pppoe.parent,ppp.mtu,connection.autoconnect,connection.interface-name connection show PPPoE Profile')
        printf '%s\n' 'pppoe.username:ispuser' 'pppoe.password:secret' 'pppoe.service:' 'pppoe.parent:eth0' 'ppp.mtu:1400' 'connection.autoconnect:yes' 'connection.interface-name:ppp0' ;;
    '--show-secrets -t -f pppoe.username,pppoe.password,pppoe.service,pppoe.parent,ppp.mtu,connection.autoconnect,connection.interface-name connection show Old PPPoE')
        echo "Error: invalid property 'pppoe.parent'" >&2; exit 2 ;;
    '--show-secrets -t -f pppoe.username,pppoe.password,pppoe.service,ppp.mtu,connection.autoconnect,connection.interface-name connection show Old PPPoE')
        printf '%s\n' 'pppoe.username:olduser' 'pppoe.password:oldsecret' 'pppoe.service:' 'ppp.mtu:auto' 'connection.autoconnect:no' 'connection.interface-name:ppp0' ;;
    'connection add type pppoe con-name New PPPoE ifname eth0 pppoe.username user pppoe.password pass pppoe.parent eth0 pppoe.service svc ppp.mtu 1400 connection.autoconnect-retries 1 connection.autoconnect yes')
        echo "Connection 'New PPPoE' added." ;;
    *'con-name Old PPPoE'*'pppoe.parent'*)
        echo "Error: invalid property 'pppoe.parent'" >&2; exit 2 ;;
    'connection add type pppoe con-name Old PPPoE ifname eth0 pppoe.username user pppoe.password pass connection.autoconnect-retries 1 connection.autoconnect yes')
        echo "Connection 'Old PPPoE' added." ;;
    'connection modify PPPoE Profile connection.interface-name eth1 pppoe.username ispuser2 pppoe.password newpass pppoe.service svc2 ppp.mtu 1300 pppoe.parent eth1 connection.autoconnect-retries 1 connection.autoconnect no')
        echo "Connection 'PPPoE Profile' modified." ;;
    'connection modify PPPoE Profile connection.autoconnect no') echo "Connection 'PPPoE Profile' modified." ;;
    'connection modify Backup PPPoE connection.autoconnect no') echo "Connection 'Backup PPPoE' modified." ;;
    'connection up Ethernet') echo 'Connection successfully activated' ;;
    'connection up PPPoE Profile') echo 'Connection successfully activated' ;;
    'connection down PPPoE Profile') echo "Connection 'PPPoE Profile' successfully deactivated" ;;
    'connection up Broken') echo 'Error: Connection activation failed: (4) No carrier.' >&2; exit 4 ;;
esac
'''
QML = '''import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
ShellRoot {
    id: root
    property int completed: 0
    property int savedReplies: 0
    property list<QtObject> commands
    Component.onCompleted: {
        for (let i = 0; i < 4; ++i)
            Nmcli.loadSavedConnections(ssids => { if (ssids.length === 1) root.savedReplies++; });
        for (let i = 0; i < 24; ++i) {
            Nmcli.executeCommand(["test"], () => root.completed++);
            commands.push(Nmcli.activeProcesses[Nmcli.activeProcesses.length - 1]);
        }
    }
    FileView {
        id: trigger
        path: Quickshell.env("NET_FIXTURE") + "/emit"
        printErrors: false
    }
    Timer {
        running: root.completed === 24
        interval: 150
        onTriggered: trigger.setText("go")
    }
    Timer {
        running: true
        interval: 2500
        onTriggered: {
            console.log("NETWORK_RESULT", JSON.stringify({completed: root.completed,
                retained: root.commands.filter(p => p !== null).length, ssid: Nmcli.active?.ssid,
                bssid: Nmcli.active?.bssid, connection: Nmcli.wirelessInterfaces[0]?.connection,
                address: Nmcli.wirelessDeviceDetails?.ipAddress, saved: Nmcli.savedConnectionSsids,
                savedReplies: root.savedReplies, security: Nmcli.savedSecurityFor(Nmcli.active?.ssid ?? "")}));
            Qt.quit();
        }
    }
}'''


@unittest.skipUnless(os.environ.get("HYPRSTACK_TEST_PREFIX"), "set HYPRSTACK_TEST_PREFIX to a staged build")
class NetworkServiceTests(unittest.TestCase):
    def run_service(self, qml):
        with tempfile.TemporaryDirectory() as temp:
            base = Path(temp)
            (base / "runtime").mkdir(mode=0o700)
            (base / "services").mkdir()
            (base / "services/Nmcli.qml").symlink_to(ROOT / "shell/services/Nmcli.qml")
            (base / "shell.qml").write_text(qml)
            nmcli = base / "nmcli"
            nmcli.write_text(FAKE_NMCLI)
            nmcli.chmod(0o755)
            qml_path = str(Path(os.environ["HYPRSTACK_TEST_PREFIX"]).resolve() / "share/hyprstack/qml")
            env = dict(os.environ, HOME=temp, XDG_RUNTIME_DIR=str(base / "runtime"),
                       XDG_CONFIG_HOME=temp, XDG_CACHE_HOME=temp, XDG_STATE_HOME=temp, XDG_DATA_HOME=temp,
                       QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software", NET_FIXTURE=temp,
                       QML_IMPORT_PATH=qml_path, QML2_IMPORT_PATH=qml_path, PATH=temp + ":" + os.environ["PATH"])
            result = subprocess.run(["dbus-run-session", "--", "qs", "-p", temp, "--no-color"],
                                    env=env, text=True, capture_output=True, timeout=15)
            output = result.stdout + result.stderr
            marker = next((s.partition("NETWORK_RESULT ")[2] for s in output.splitlines() if "NETWORK_RESULT " in s), "")
            self.assertTrue(marker, output)
            state = json.loads(marker)
            calls_path = base / "calls"
            calls = calls_path.read_text().splitlines() if calls_path.exists() else []
            return state, calls

    def test_monitor_burst_and_command_lifetime(self):
        state, calls = self.run_service(QML)
        queries = [c for c in calls[calls.index("BURST") + 1:] if c.endswith(" d w")]
        self.assertEqual((len(queries), state["retained"], state["completed"]), (1, 0, 24))
        self.assertEqual(state["ssid"], r"Lab:A\B")
        self.assertEqual(state["connection"], state["ssid"])
        self.assertEqual(state["bssid"], "AA:BB")
        self.assertEqual(state["address"], "192.0.2.1")
        self.assertEqual((state["saved"], state["security"], state["savedReplies"]), ([state["ssid"]], "sae", 4))
        self.assertEqual(sum(c.endswith("NAME,TYPE,AUTOCONNECT connection show") for c in calls), 2)

    def test_wireless_signal_dbm_parsing(self):
        state, _ = self.run_service('''import QtQuick
import Quickshell
import qs.services
ShellRoot {
    Timer {
        running: true
        interval: 100
        onTriggered: {
            const proc = "Inter-| sta-|   Quality        |   Discarded packets | Missed | WE\\n"
                + " face | tus | link level noise |  nwid  crypt   frag  retry | beacon | 22\\n"
                + " wlan0: 0000   47.  -63.  -256        0      0      0      0    613        0\\n";
            console.log("NETWORK_RESULT", JSON.stringify({
                dbm: Nmcli.parseWirelessSignalDbm(proc, "wlan0"),
                unknown: Nmcli.parseWirelessSignalDbm(proc.replace("-63.", "-256"), "wlan0"),
                malformed: Nmcli.parseWirelessSignalDbm(proc.replace("-63.", "-63foo"), "wlan0"),
                otherInterface: Nmcli.parseWirelessSignalDbm(proc, "wlan1"),
                nonDbm: Nmcli.parseWirelessSignalDbm(" wlan0: 0000 47. 63. -256\\n", "wlan0"),
                empty: Nmcli.parseWirelessSignalDbm("", "wlan0"),
                noInterface: Nmcli.parseWirelessSignalDbm(proc, "")
            }));
            Qt.quit();
        }
    }
}''')
        self.assertEqual(state, {"dbm": -63, "unknown": 0, "malformed": 0, "otherInterface": 0, "nonDbm": 0, "empty": 0, "noInterface": 0})

    def test_device_details_parsing(self):
        state, _ = self.run_service('''import QtQuick
import Quickshell
import qs.services
ShellRoot {
    Timer {
        running: true
        interval: 100
        onTriggered: {
            const details = Nmcli.parseDeviceDetails("GENERAL.MTU:1492\\nIP4.ADDRESS[1]: 192.0.2.5/24\\nIP4.GATEWAY: 192.0.2.1\\nIP4.DNS[1]: 192.0.2.53\\nGENERAL.HWADDR: 00:11:22:33:44:55\\n", true);
            console.log("NETWORK_RESULT", JSON.stringify(details));
            Qt.quit();
        }
    }
}''')
        self.assertEqual(state, {"ipAddress": "192.0.2.5", "gateway": "192.0.2.1", "dns": ["192.0.2.53"],
                                  "subnet": "255.255.255.0", "macAddress": "00:11:22:33:44:55", "speed": "", "mtu": "1492"})

    def test_activation_results_belong_to_the_request(self):
        state, calls = self.run_service('''import QtQuick
import Quickshell
import qs.services
ShellRoot {
    id: root
    property var replies: []
    property int step: 0
    function record(label: string, result: var): void {
        replies.push([label, result.success, result.needsPassword === true, result.error.trim()]);
    }
    Timer {
        interval: 60
        running: true
        repeat: true
        onTriggered: {
            if (root.step === 0) {
                root.step++;
                Nmcli.connectToNetwork("needs-secret", "", "", r => root.record("secret", r));
                Nmcli.executeCommand(["connection", "show", "unrelated"], r => root.record("query", r));
            } else if (root.step === 1 && root.replies.length >= 2) {
                root.step++;
                Nmcli.connectToNetwork("superseded", "", "", r => root.record("stale", r));
                Nmcli.connectToNetwork("good", "", "", r => root.record("good", r));
            } else if (root.step === 2 && root.replies.some(r => r[0] === "good")) {
                root.step++;
                Nmcli.connectToNetwork("retry", "", "", r => root.record("retry", r));
            } else if (root.step === 3 && root.replies.some(r => r[0] === "retry")) {
                root.step++;
                Nmcli.connectToNetwork("changed", "fixture", "AA:BB", r => root.record("saved", r));
            } else if (root.step === 4 && root.replies.some(r => r[0] === "saved")) {
                console.log("NETWORK_RESULT", JSON.stringify({replies: root.replies,
                    pending: Nmcli.pendingConnection, subnet: Nmcli.cidrToSubnetMask("0")}));
                Qt.quit();
            }
        }
    }
}''')
        self.assertEqual(sorted(state["replies"]), [
            ["good", True, False, ""],
            ["query", False, False, "Secrets were required for an unrelated query"],
            ["retry", True, False, ""],
            ["saved", True, False, ""],
            ["secret", False, True, "Secrets were required for this activation"],
        ])
        self.assertEqual(calls.count("device wifi connect superseded"), 1)
        self.assertEqual(calls.count("device wifi connect retry"), 2)
        self.assertIn("connection modify uuid fixture-uuid 802-11-wireless-security.psk fixture", calls)
        self.assertIn("connection up uuid fixture-uuid ap AA:BB", calls)
        self.assertFalse(any("connection delete" in call for call in calls))
        self.assertIsNone(state["pending"])
        self.assertEqual(state["subnet"], "0.0.0.0")

    def test_pppoe_profiles(self):
        state, calls = self.run_service('''import QtQuick
import Quickshell
import Hyprstack
import qs.services
ShellRoot {
    id: root
    property var replies: []
    property var config: null
    property var oldConfig: null
    property bool devicesLoaded: false
    property int step: 0
    function record(label: string, result: var): void {
        replies.push([label, result.success, (result.error || "").trim()]);
    }
    Timer {
        interval: 60
        running: true
        repeat: true
        onTriggered: {
            if (root.step === 0) {
                root.step++;
                Nmcli.loadSavedConnections(() => {});
            } else if (root.step === 1 && Nmcli.pppoeConnections.length > 0) {
                root.step++;
                Nmcli.getEthernetInterfaces(() => { root.devicesLoaded = true; });
                Nmcli.addPppoeConnection("New PPPoE", "eth0", "user", "pass", "svc", "1400", true, r => {
                    root.record("add", r);
                    Nmcli.addPppoeConnection("Old PPPoE", "eth0", "user", "pass", "", "", true, r2 => root.record("add-old", r2));
                });
            } else if (root.step === 2 && root.replies.length >= 2) {
                root.step++;
                Nmcli.getPppoeConfig("PPPoE Profile", cfg => root.config = cfg);
                Nmcli.getPppoeConfig("Old PPPoE", cfg => root.oldConfig = cfg);
                Nmcli.updatePppoeConnection("PPPoE Profile", {username: "ispuser2", password: "newpass", service: "svc2", mtu: "1300", parent: "eth1", autoconnect: false}, r => root.record("modify", r));
            } else if (root.step === 3 && root.replies.length >= 3 && root.devicesLoaded && root.config !== null && root.oldConfig !== null) {
                root.step++;
                Nmcli.connectPppoe("PPPoE Profile", r => root.record("connect", r));
            } else if (root.step === 4 && root.replies.some(r => r[0] === "connect")) {
                root.step++;
                Nmcli.disconnectPppoe("PPPoE Profile", r => root.record("disconnect", r));
            } else if (root.step === 5 && root.replies.some(r => r[0] === "disconnect")) {
                root.step++;
                Nmcli.connectPppoe("Broken", r => root.record("broken", r));
            } else if (root.step === 6 && root.replies.some(r => r[0] === "broken")) {
                console.log("NETWORK_RESULT", JSON.stringify({replies: root.replies,
                    profiles: Nmcli.pppoeConnections, autoconnectProfiles: Nmcli.pppoeAutoconnectConnections,
                    active: Nmcli.activePppoe?.connection,
                    device: Nmcli.activePppoe?.device, config: root.config, oldConfig: root.oldConfig,
                    toasts: Toaster.toasts.map(t => [t.title, t.message,
                        t.type === Toast.Error ? "error" : t.type === Toast.Success ? "success" : "info"])}));
                Qt.quit();
            }
        }
    }
}''')
        self.assertEqual([reply[:2] for reply in state["replies"]],
                         [["add", True], ["add-old", True], ["modify", True], ["connect", True], ["disconnect", True], ["broken", False]])
        self.assertEqual(state["profiles"], ["PPPoE Profile", "Backup PPPoE"])
        self.assertEqual(state["autoconnectProfiles"], ["PPPoE Profile", "Backup PPPoE"])
        self.assertEqual((state["active"], state["device"]), ("PPPoE Profile", "ppp0"))
        self.assertEqual(state["config"], {"username": "ispuser", "password": "secret", "service": "", "parent": "eth0", "mtu": "1400", "autoconnect": True, "ifname": "ppp0"})
        # Old NetworkManager has no pppoe.parent: the retry drops it, but the
        # parent still comes from connection.interface-name.
        self.assertEqual(state["oldConfig"], {"username": "olduser", "password": "oldsecret", "service": "", "parent": "ppp0", "mtu": "", "autoconnect": False, "ifname": "ppp0"})
        self.assertIn("connection add type pppoe con-name New PPPoE ifname eth0 pppoe.username user pppoe.password pass pppoe.parent eth0 pppoe.service svc ppp.mtu 1400 connection.autoconnect-retries 1 connection.autoconnect yes", calls)
        self.assertIn("connection add type pppoe con-name Old PPPoE ifname eth0 pppoe.username user pppoe.password pass pppoe.parent eth0 connection.autoconnect-retries 1 connection.autoconnect yes", calls)
        self.assertIn("connection add type pppoe con-name Old PPPoE ifname eth0 pppoe.username user pppoe.password pass connection.autoconnect-retries 1 connection.autoconnect yes", calls)
        self.assertIn("connection modify PPPoE Profile connection.interface-name eth1 pppoe.username ispuser2 pppoe.password newpass pppoe.service svc2 ppp.mtu 1300 pppoe.parent eth1 connection.autoconnect-retries 1 connection.autoconnect no", calls)
        self.assertIn("connection up PPPoE Profile", calls)
        self.assertIn("connection down PPPoE Profile", calls)
        # Enabling autoconnect on a PPPoE profile turns it off on the others.
        self.assertIn("connection modify PPPoE Profile connection.autoconnect no", calls)
        self.assertIn("connection modify Backup PPPoE connection.autoconnect no", calls)
        # Progress and result toasts, plus an error toast carrying the nmcli
        # exit code for a failed activation.
        self.assertTrue(any(toast[2] == "success" and toast[1] == "PPPoE Profile" for toast in state["toasts"]))
        self.assertTrue(any(toast[2] == "info" and toast[1] == "PPPoE Profile" for toast in state["toasts"]))
        self.assertTrue(any(toast[2] == "error" and "4" in toast[1] for toast in state["toasts"]))

    def test_ethernet_actions_skip_pppoe(self):
        state, calls = self.run_service('''import QtQuick
import Quickshell
import Hyprstack
import qs.services
ShellRoot {
    id: root
    property var replies: []
    property int step: 0
    Timer {
        interval: 50
        running: true
        repeat: true
        onTriggered: {
            if (root.step === 0) {
                root.step++;
                Nmcli.loadSavedConnections(() => {});
            } else if (root.step === 1 && Nmcli.pppoeConnections.length > 0 && Nmcli.ethernetProfiles.length > 0) {
                root.step++;
                Nmcli.connectEthernet("PPPoE Profile", "eth0", r => root.replies.push(["connect", r.success]));
                Nmcli.disconnectEthernet("PPPoE Profile", r => root.replies.push(["disconnect", r.success]));
            } else if (root.step === 2 && root.replies.length >= 2) {
                console.log("NETWORK_RESULT", JSON.stringify({replies: root.replies,
                    ethernetProfiles: Nmcli.ethernetProfiles}));
                Qt.quit();
            }
        }
    }
}''')
        self.assertEqual(state["replies"], [["connect", True], ["disconnect", True]])
        self.assertEqual(state["ethernetProfiles"], [{"name": "Ethernet", "ifname": "eth0"}])
        # The wired controls activate the Ethernet profile, never the PPPoE one.
        self.assertIn("connection up Ethernet", calls)
        self.assertNotIn("connection up PPPoE Profile", calls)
        self.assertIn("connection down PPPoE Profile", calls)


if __name__ == "__main__":
    unittest.main()
