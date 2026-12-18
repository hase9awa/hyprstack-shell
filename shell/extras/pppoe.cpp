// One profile per invocation. NetworkManager owns permissions, storage and
// connection selection. Neither credentials nor diagnostic payloads are logged.
#include <NetworkManager.h>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <cstdio>

namespace {
struct Pending {
    GMainLoop* loop;
    bool ok = false;
};

void saved(GObject* source, GAsyncResult* result, gpointer data) {
    auto& pending = *static_cast<Pending*>(data);
    if (NM_IS_CLIENT(source)) {
        g_autoptr(NMRemoteConnection) added = nm_client_add_connection_finish(NM_CLIENT(source), result, nullptr);
        pending.ok = added != nullptr;
    } else {
        pending.ok = nm_remote_connection_commit_changes_finish(NM_REMOTE_CONNECTION(source), result, nullptr);
    }
    g_main_loop_quit(pending.loop);
}

bool configure(NMConnection* connection, const QJsonObject& input) {
    const auto name = input.value(QStringLiteral("name")).toString().toUtf8();
    const auto parent = input.value(QStringLiteral("parent")).toString().toUtf8();
    const auto user = input.value(QStringLiteral("username")).toString().toUtf8();
    const auto password = input.value(QStringLiteral("password")).toString().toUtf8();
    const auto service = input.value(QStringLiteral("service")).toString().toUtf8();
    const auto mtu = input.value(QStringLiteral("mtu")).toInt(-1);
    if (name.isEmpty() || parent.isEmpty() || user.isEmpty() || (mtu != 0 && (mtu < 128 || mtu > 1500)))
        return false;

    if (!nm_connection_get_setting_connection(connection)) {
        nm_connection_add_setting(connection, nm_setting_connection_new());
        nm_connection_add_setting(connection, nm_setting_pppoe_new());
    }
    auto* pppoe = nm_connection_get_setting_pppoe(connection);
    if (!pppoe)
        return false;
    // As with nmcli, bind regular profiles directly to the Ethernet device.
    // Preserve the PPP interface name of profiles with a separate parent.
    auto* settings = nm_connection_get_setting_connection(connection);
    if (nm_setting_pppoe_get_parent(pppoe))
        g_object_set(pppoe, NM_SETTING_PPPOE_PARENT, parent.constData(), nullptr);
    else
        g_object_set(settings, NM_SETTING_CONNECTION_INTERFACE_NAME, parent.constData(), nullptr);
    g_object_set(settings,
        NM_SETTING_CONNECTION_ID, name.constData(), NM_SETTING_CONNECTION_TYPE, NM_SETTING_PPPOE_SETTING_NAME,
        NM_SETTING_CONNECTION_AUTOCONNECT, input.value(QStringLiteral("autoconnect")).toBool() ? TRUE : FALSE,
        NM_SETTING_CONNECTION_AUTOCONNECT_RETRIES, 1, nullptr);
    g_object_set(pppoe, NM_SETTING_PPPOE_USERNAME, user.constData(),
        NM_SETTING_PPPOE_SERVICE, service.isEmpty() ? nullptr : service.constData(), nullptr);
    if (!password.isEmpty())
        g_object_set(pppoe, NM_SETTING_PPPOE_PASSWORD, password.constData(), nullptr);
    if (!nm_connection_get_setting_ppp(connection))
        nm_connection_add_setting(connection, nm_setting_ppp_new());
    g_object_set(nm_connection_get_setting_ppp(connection), NM_SETTING_PPP_MTU, static_cast<guint>(mtu), nullptr);
    return nm_connection_normalize(connection, nullptr, nullptr, nullptr);
}
} // namespace

int main() {
    QFile pipe;
    if (!pipe.open(stdin, QIODevice::ReadOnly))
        return 1;
    const auto input = QJsonDocument::fromJson(pipe.readAll()).object();
    const auto name = input.value(QStringLiteral("name")).toString().toUtf8();
    if (name.isEmpty() || !input.value(QStringLiteral("editing")).isBool())
        return 1;
    g_autoptr(NMClient) client = nm_client_new(nullptr, nullptr);
    if (!client || !nm_client_get_nm_running(client))
        return 1;

    // Reject ambiguous names, including a collision with a non-PPPoE profile.
    NMRemoteConnection* existing = nullptr;
    const auto* profiles = nm_client_get_connections(client);
    for (guint i = 0; i < profiles->len; ++i) {
        auto* profile = NM_REMOTE_CONNECTION(profiles->pdata[i]);
        if (name != nm_connection_get_id(NM_CONNECTION(profile)))
            continue;
        if (existing || !nm_connection_get_setting_pppoe(NM_CONNECTION(profile)))
            return 1;
        existing = profile;
    }
    if (input.value(QStringLiteral("editing")).toBool() != (existing != nullptr))
        return 1;

    g_autoptr(NMConnection) profile = existing ? NM_CONNECTION(g_object_ref(existing)) : nm_simple_connection_new();
    if (existing && input.value(QStringLiteral("password")).toString().isEmpty()) {
        // Only fetch a system-owned secret when retaining it during a save.
        // Never send a saved password back to the editor.
        auto* setting = nm_connection_get_setting_pppoe(profile);
        if (nm_setting_pppoe_get_password_flags(setting) == NM_SETTING_SECRET_FLAG_NONE) {
            g_autoptr(GVariant) secrets = nm_remote_connection_get_secrets(existing, NM_SETTING_PPPOE_SETTING_NAME, nullptr, nullptr);
            if (!secrets || !nm_connection_update_secrets(profile, NM_SETTING_PPPOE_SETTING_NAME, secrets, nullptr))
                return 1;
        }
    }
    if (!configure(profile, input))
        return 1;
    g_autoptr(GMainLoop) loop = g_main_loop_new(nullptr, FALSE);
    Pending pending{loop};
    if (existing)
        nm_remote_connection_commit_changes_async(existing, TRUE, nullptr, saved, &pending);
    else
        nm_client_add_connection_async(client, profile, TRUE, nullptr, saved, &pending);
    g_main_loop_run(loop);
    return pending.ok ? 0 : 1;
}
