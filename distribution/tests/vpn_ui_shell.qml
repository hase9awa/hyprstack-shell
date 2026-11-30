import QtQuick
import QtTest
import Quickshell
import Hyprstack.Config
import qs.components
import qs.services
import qs.modules.nexus
import qs.modules.dashboard.dash
import qs.modules.nexus.pages
import "fixtures" as Fixtures
import "modules/bar/popouts" as Popouts

ShellRoot {
    Component.onCompleted: GlobalConfig.general.language = "en"
    ScreenState { id: state; modelData: Quickshell.screens[0]; dashboard: true }
    Popouts.PopoutState { id: quickState; screen: Quickshell.screens[0] }
    FloatingWindow {
        id: host
        visible: true
        color: Colours.palette.m3surface
        implicitWidth: 1100
        implicitHeight: 650
        contentItem.Config.screen: screen.name
        contentItem.Tokens.screen: screen.name
        Row {
            id: dashboardPreview
            x: 20; y: 20; height: calendar.implicitHeight; spacing: 12
            Item {
                width: 440; height: parent.height
                Calendar { id: calendar; screenState: state }
            }
            Item {
                width: resources.implicitWidth; height: parent.height
                Resources { id: resources; screenState: state; width: parent.width }
            }
        }
        AboutPage { id: about; visible: false; width: 600; height: 600; nState: null }
        Fixtures.VpnToggle { id: barVpn; x: 480; y: 30; screenState: state }
        Fixtures.NotificationCenterButton { id: barNotifs; x: 520; y: 30; screenState: state }
        Row {
            id: quickPreview
            visible: false
            x: 20; y: 120; spacing: 32
            Popouts.VpnQuickActions { id: quickVpn; popouts: quickState }
            Popouts.NotificationQuickActions { id: quickNotifs; popouts: quickState }
        }
        TestCase {
            name: "FriendlyVpn"
            when: ManagedVPN.window !== null && ManagedVPN.loaded
            property int serial: 0
            function control(name) {
                function visual(item) {
                    if (item.objectName === name) return item;
                    for (const child of item.children ?? []) {
                        const found = visual(child);
                        if (found) return found;
                    }
                    return null;
                }
                return findChild(ManagedVPN.window, name) ?? visual(ManagedVPN.window.contentItem);
            }
            function click(item) {
                verify(!!item);
                verify(item.visible);
                mouseClick(item, item.width / 2, item.height / 2);
            }
            function fixture(changes) {
                VPN.otherConnected = false;
                VPN.nativeSelected = true;
                ManagedVPN.error = "";
                const value = Object.assign({profiles:[
                    {id:"a12bc34d",name:"Server A",type:"trojan",latency_ms:23,country:"DE"},
                    {id:"b56de78f",name:"Server B",type:"vless",latency_ms:-1,country:"FR"}],
                    groups:[],exceptions:[],routes:[{id:"all",name:"All traffic",active:true}],
                    selectedProfile:"a12bc34d",mode:"tun",connected:false,
                    installed:true,canTun:true,fixtureSerial:++serial}, changes ?? {});
                ManagedVPN.run("fixture", value);
                tryVerify(() => !ManagedVPN.busy && ManagedVPN.data.fixtureSerial === serial, 3000);
                wait(40);
            }
            function init() { fixture({}); }
            function cleanup() {
                quickPreview.visible = false;
                dashboardPreview.visible = true;
                console.log("VPN_UI_CASE " + qtest_results.functionName + " failed=" + qtest_results.failed);
            }
            function quickControl(name, parent) {
                if (parent.objectName === name) return parent;
                for (const child of parent.children ?? []) {
                    const found = quickControl(name,child);
                    if (found) return found;
                }
                return null;
            }
            function showQuickActions() {
                dashboardPreview.visible = false;
                quickState.hasCurrent = true;
                quickPreview.visible = true;
                wait(80);
            }
            function test_quick_vpn_connect_select_and_disconnect() {
                showQuickActions();
                compare(ManagedVPN.data.operations.length,0);
                click(quickControl("vpnQuickToggle",quickVpn));
                tryVerify(() => !ManagedVPN.busy && ManagedVPN.connected);
                click(quickControl("vpnQuickProfile_b56de78f",quickVpn));
                tryVerify(() => !ManagedVPN.busy && ManagedVPN.data.selectedProfile === "b56de78f");
                compare(ManagedVPN.connected,true);
                click(quickControl("vpnQuickToggle",quickVpn));
                tryVerify(() => !ManagedVPN.busy && !ManagedVPN.connected);
                compare(JSON.stringify(ManagedVPN.data.operations),JSON.stringify(["connect","select","disconnect"]));
            }
            function test_quick_vpn_settings_close_the_popout() {
                showQuickActions();
                click(quickControl("vpnQuickSettings",quickVpn));
                compare(quickState.hasCurrent,false);
                tryCompare(ManagedVPN.window,"visible",true);
                compare(ManagedVPN.data.operations.length,0);
            }
            function test_quick_vpn_lists_every_connection_and_displays_country_flags() {
                fixture({profiles:Array.from({length:12},(_,i)=>({id:"node"+i,name:"Server "+i,
                    type:"vless",latency_ms:-1,country:i===0?"DE":"FI"})),selectedProfile:"node0"});
                showQuickActions();
                const list=quickControl("vpnQuickProfiles",quickVpn);
                compare(list.count,12);
                compare(quickControl("vpnQuickFlag_node0",quickVpn).text,"🇩🇪");
                list.positionViewAtEnd();wait(100);
                const last=quickControl("vpnQuickProfile_node11",quickVpn);
                verify(!!last);
                compare(quickControl("vpnQuickFlag_node11",quickVpn).text,"🇫🇮");
                click(last);
                tryVerify(()=>!ManagedVPN.busy && ManagedVPN.data.selectedProfile==="node11");
            }
            function test_notification_quick_actions_are_explicit_and_use_the_same_screen() {
                Notifs.unreadCount=2;Notifs.notClosed=[1,2];Notifs.dnd=false;
                Notifs.readCalls=0;Notifs.clearCalls=0;ShellState.sidebar=false;
                showQuickActions();
                compare(Notifs.unreadCount,2);
                compare(Notifs.readCalls,0);
                click(quickControl("notificationQuickDnd",quickNotifs));
                compare(Notifs.dnd,true);
                click(quickControl("notificationQuickRead",quickNotifs));
                compare(Notifs.unreadCount,0);compare(Notifs.readCalls,1);
                verify(quickControl("notificationQuickRead",quickNotifs).disabled);
                click(quickControl("notificationQuickClear",quickNotifs));
                compare(Notifs.notClosed.length,0);compare(Notifs.clearCalls,1);
                verify(quickControl("notificationQuickClear",quickNotifs).disabled);
                click(quickControl("notificationQuickOpen",quickNotifs));
                compare(quickState.hasCurrent,false);compare(ShellState.sidebar,true);
                compare(ShellState.requestedScreen,quickState.screen);
            }
            function test_about_has_no_plugin_placeholder() {
                verify(about.pluginCount === undefined);
                function labels(item) {
                    if (item.text === "Loaded plugins" || item.text === "Plugins") return true;
                    return [...(item.children ?? [])].some(labels);
                }
                verify(!labels(about));
            }
            function test_dashboard_opens_settings_on_the_same_screen() {
                state.dashboard = true;
                const before = WindowFactory.opened;
                verify(findChild(calendar, "dashboardSettingsButton") === null);
                click(findChild(resources, "dashboardSettingsButton"));
                compare(state.dashboard, false);
                compare(WindowFactory.opened, before + 1);
                compare(WindowFactory.lastScreen, state.modelData);
            }
            function test_dashboard_settings_fit_the_resource_block() {
                const button = findChild(resources, "dashboardSettingsButton");
                const point = button.mapToItem(resources, 0, 0);
                verify(point.x >= 0 && point.x + button.width <= resources.width);
                verify(point.y >= 0 && point.y + button.height <= resources.height);
            }
            function test_empty_state_has_one_obvious_import_action() {
                fixture({profiles:[],selectedProfile:-1,installed:false,canTun:false});
                compare(ManagedVPN.window.primaryAction, "import");
                compare(control("vpnConnectButton").text, "Add connection");
                click(control("vpnConnectButton"));
                tryVerify(() => control("vpnImportDialog").opened);
                control("vpnImportDialog").close();
            }
            function test_setup_steps_do_not_connect_implicitly() {
                fixture({installed:false,canTun:false});
                compare(ManagedVPN.window.primaryAction, "install");
                click(control("vpnConnectButton"));
                tryVerify(() => !ManagedVPN.busy && ManagedVPN.data.installed === true);
                compare(ManagedVPN.window.primaryAction, "authorize");
                verify(!ManagedVPN.connected);
                click(control("vpnConnectButton"));
                tryVerify(() => !ManagedVPN.busy && ManagedVPN.data.canTun === true);
                compare(ManagedVPN.window.primaryAction, "connect");
                verify(!ManagedVPN.connected);
            }
            function test_connect_and_disconnect_are_explicit() {
                click(control("vpnConnectButton"));
                tryVerify(() => ManagedVPN.connected && !ManagedVPN.busy);
                compare(control("vpnConnectButton").text, "Disconnect");
                click(control("vpnConnectButton"));
                tryVerify(() => !ManagedVPN.connected && !ManagedVPN.busy);
            }
            function test_server_selection_preserves_opaque_ids() {
                click(control("vpnProfile_b56de78f"));
                tryVerify(() => ManagedVPN.data.selectedProfile === "b56de78f" && !ManagedVPN.busy);
                wait(60);
                const operations = ManagedVPN.data.operations.length;
                click(control("vpnProfile_b56de78f"));
                wait(100);
                compare(ManagedVPN.data.operations.length, operations);
                verify(!ManagedVPN.connected);
            }
            function test_other_provider_is_never_silently_replaced() {
                VPN.nativeSelected = false;
                VPN.otherConnected = true;
                compare(ManagedVPN.window.primaryAction, "disconnect-other");
                click(control("vpnConnectButton"));
                verify(!VPN.otherConnected);
                verify(!ManagedVPN.connected);
                compare(ManagedVPN.data.operations.length, 0);
                click(control("vpnConnectButton"));
                tryVerify(() => ManagedVPN.connected && !ManagedVPN.busy);
                verify(VPN.nativeSelected);
            }
            function test_keyboard_can_choose_a_server() {
                const server = control("vpnProfile_b56de78f");
                verify(!!server);
                server.forceActiveFocus();
                keyClick(Qt.Key_Space);
                tryVerify(() => ManagedVPN.data.selectedProfile === "b56de78f" && !ManagedVPN.busy);
                verify(!ManagedVPN.connected);
            }
            function test_bar_vpn_icon_opens_settings_without_changing_the_connection() {
                for (const connected of [false,true]) {
                    fixture({connected:connected});
                    const before=ShellState.closedPopouts;
                    click(barVpn);wait(50);
                    compare(ShellState.closedPopouts,before+1);
                    compare(ManagedVPN.connected,connected);
                    compare(ManagedVPN.data.operations.length,0);
                }
            }
            function test_bar_notification_icon_closes_the_popout_when_opening_the_center() {
                state.sidebar=false;
                const before=ShellState.closedPopouts;
                click(barNotifs);
                compare(state.sidebar,true);
                compare(ShellState.closedPopouts,before+1);
                click(barNotifs);
                compare(state.sidebar,false);
            }
            function test_import_success_closes_the_form_and_failure_keeps_input() {
                click(control("vpnAddConnectionButton"));
                tryVerify(() => control("vpnImportDialog").opened);
                control("vpnImportInput").text = "invalid";
                click(control("vpnImportButton"));
                tryVerify(() => !!ManagedVPN.error && !ManagedVPN.busy);
                verify(control("vpnImportDialog").opened);
                compare(control("vpnImportInput").text, "invalid");
                control("vpnImportInput").text = "trojan://example@example.com:443#Demo";
                click(control("vpnImportButton"));
                tryVerify(() => !control("vpnImportDialog").opened && ManagedVPN.profiles.length === 3);
                compare(control("vpnImportInput").text, "");
                verify(!ManagedVPN.connected);
            }
            function test_delete_confirmation_keeps_the_original_target() {
                click(control("vpnDeleteButton"));
                tryVerify(() => control("vpnDeleteDialog").opened);
                ManagedVPN.run("select", {id:"b56de78f"});
                tryVerify(() => !ManagedVPN.busy && ManagedVPN.data.selectedProfile === "b56de78f");
                click(control("vpnConfirmDeleteButton"));
                tryVerify(() => !ManagedVPN.busy && ManagedVPN.profiles.length === 1);
                compare(ManagedVPN.profiles[0].id, "b56de78f");
            }
            function test_proxy_mode_needs_no_tunnel_authorization() {
                fixture({mode:"proxy",canTun:false});
                compare(ManagedVPN.window.primaryAction, "connect");
            }
            function test_hwid_toggle_and_user_agent_field_persist() {
                function ensureVisible(item) {
                    const scroll = control("vpnScrollView");
                    const flick = scroll.contentItem;
                    const p = item.mapToItem(scroll, 0, 0);
                    if (p.y >= 0 && p.y + item.height <= scroll.height)
                        return;
                    const delta = p.y < 0 ? p.y - 8 : p.y + item.height - scroll.height + 8;
                    flick.contentY = Math.max(0, Math.min(flick.contentHeight - scroll.height, flick.contentY + delta));
                    wait(80);
                }
                try {
                    click(control("vpnAdvancedButton"));
                    const toggle = control("vpnSendHwidToggle");
                    const field = control("vpnUserAgentField");
                    verify(!!toggle);
                    verify(!!field);
                    compare(toggle.checked, false);
                    verify(field.placeholderText.indexOf("hyprstack/") === 0);
                    ensureVisible(toggle);
                    click(toggle);
                    tryVerify(() => !ManagedVPN.busy && ManagedVPN.data.sendHwid === true);
                    compare(toggle.checked, true);
                    compare(ManagedVPN.data.operations[ManagedVPN.data.operations.length - 1], "settings");
                    field.editingFinished("custom-agent/2");
                    tryVerify(() => !ManagedVPN.busy && ManagedVPN.data.userAgent === "custom-agent/2");
                    compare(field.field.text, "custom-agent/2");
                    ensureVisible(toggle);
                    click(toggle);
                    tryVerify(() => !ManagedVPN.busy && ManagedVPN.data.sendHwid === false);
                    compare(ManagedVPN.data.userAgent, "custom-agent/2");
                } finally {
                    ManagedVPN.window.advancedOpen = false;
                    control("vpnScrollView").contentItem.contentY = 0;
                }
            }
            function test_exceptions_are_added_and_removed() {
                function ensureVisible(item) {
                    const scroll = control("vpnScrollView");
                    const flick = scroll.contentItem;
                    const p = item.mapToItem(scroll, 0, 0);
                    if (p.y >= 0 && p.y + item.height <= scroll.height)
                        return;
                    const delta = p.y < 0 ? p.y - 8 : p.y + item.height - scroll.height + 8;
                    flick.contentY = Math.max(0, Math.min(flick.contentHeight - scroll.height, flick.contentY + delta));
                    wait(80);
                }
                try {
                    click(control("vpnAdvancedButton"));
                    const field = control("vpnExceptionsField");
                    const add = control("vpnExceptionsAdd");
                    verify(!!field && !!add);
                    verify(add.disabled);
                    field.text = "Example.COM";
                    tryVerify(() => !add.disabled);
                    ensureVisible(add);
                    click(add);
                    tryVerify(() => !ManagedVPN.busy && ManagedVPN.data.exceptions?.indexOf("example.com") >= 0);
                    compare(ManagedVPN.data.operations[ManagedVPN.data.operations.length - 1], "exceptions-add");
                    compare(field.text, "");
                    tryVerify(() => !!control("vpnExceptionsRemove_0"));
                    const remove = control("vpnExceptionsRemove_0");
                    ensureVisible(remove);
                    click(remove);
                    tryVerify(() => !ManagedVPN.busy && ManagedVPN.data.exceptions?.length === 0);
                    compare(ManagedVPN.data.operations[ManagedVPN.data.operations.length - 1], "exceptions-remove");
                } finally {
                    ManagedVPN.window.advancedOpen = false;
                    control("vpnScrollView").contentItem.contentY = 0;
                }
            }
            function test_small_window_keeps_import_actions_reachable() {
                const height = ManagedVPN.window.height;
                const scale = GlobalConfig.appearance.scale;
                try {
                    GlobalConfig.appearance.scale = 1.5;
                    ManagedVPN.window.height = 480;
                    click(control("vpnAddConnectionButton"));
                    tryVerify(() => control("vpnImportDialog").opened);
                    control("vpnImportType").currentIndex = 1;
                    wait(100);
                    const button = control("vpnImportButton");
                    const point = button.mapToItem(ManagedVPN.window.contentItem, 0, 0);
                    verify(point.y >= 0 && point.y + button.height <= ManagedVPN.window.height);
                } finally {
                    control("vpnImportDialog").close();
                    GlobalConfig.appearance.scale = scale;
                    ManagedVPN.window.height = height;
                }
            }
            function cleanupTestCase() {
                const directory = Quickshell.env("HYPRSTACK_UI_SCREENSHOT_DIR");
                if (directory) {
                    fixture({});
                    GlobalConfig.general.language = "ru_RU";
                    wait(150);
                    grabImage(ManagedVPN.window.contentItem).save(directory + "/vpn.png");
                    grabImage(dashboardPreview).save(directory + "/dashboard.png");
                    click(control("vpnAddConnectionButton"));
                    tryVerify(() => control("vpnImportDialog").opened);
                    grabImage(ManagedVPN.window.contentItem).save(directory + "/vpn-import.png");
                }
                console.log("VPN_UI_COMPLETE " + JSON.stringify({failures:qtest_results.failCount,passed:qtest_results.passCount}));
                Qt.quit();
            }
        }
    }
    Timer { interval:100;running:true;onTriggered:ManagedVPN.openSettings() }
    Timer { interval:30000;running:true;onTriggered:{console.error("VPN_UI_TIMEOUT");Qt.quit();} }
}
