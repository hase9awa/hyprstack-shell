#pragma once

#include <qdbusconnection.h>
#include <qdbusunixfiledescriptor.h>
#include <qobject.h>
#include <qqmlintegration.h>
#include <qstring.h>
#include <qstringlist.h>
#include <qtimer.h>
#include <qvariant.h>

#include <optional>

namespace hyprstack::services {

class SessionManager : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(bool preparingForSleep READ preparingForSleep NOTIFY preparingForSleepChanged)

public:
    explicit SessionManager(QObject* parent = nullptr);

    [[nodiscard]] bool preparingForSleep() const { return m_preparingForSleep; }

    Q_INVOKABLE void logout();
    Q_INVOKABLE void suspend();
    Q_INVOKABLE void suspendThenHibernate();
    Q_INVOKABLE void hibernate();
    Q_INVOKABLE void poweroff();
    Q_INVOKABLE void reboot();

    Q_INVOKABLE bool exec(const QStringList& command);

    // Lets go of the sleep delay inhibitor once the session is locked and
    // painted, so suspend can proceed.
    Q_INVOKABLE void releaseSleepInhibitor();

signals:
    void aboutToSleep();
    void resumed();
    void lockRequested();
    void unlockRequested();
    void preparingForSleepChanged();

private slots:
    void handlePrepareForSleep(bool sleep);
    void handleLockRequested();
    void handleUnlockRequested();

private:
    [[nodiscard]] static std::optional<QDBusConnection> getSystemBus();
    [[nodiscard]] static bool queryHibernateAvailable();
    void acquireSleepInhibitor();
    void call(const QString& path, const QString& iface, const QString& method, const QVariantList& args = {});
    void callManager(const QString& method);
    void callSession(const QString& method);

    QString m_sessionPath;
    // Held while the shell runs so logind waits for the lock to be painted
    // before suspending, and closed once that is done.
    QDBusUnixFileDescriptor m_sleepInhibitor;
    QTimer m_sleepReleaseTimeout;
    bool m_sleepInhibitorPending = false;
    bool m_preparingForSleep = false;
};

} // namespace hyprstack::services
