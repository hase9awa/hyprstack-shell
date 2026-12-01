#pragma once

#include <qfilesystemwatcher.h>
#include <qjsonvalue.h>
#include <qobject.h>
#include <qstringlist.h>
#include <qtimer.h>

namespace hyprstack::settings {

class SettingsFile : public QObject {
    Q_OBJECT

public:
    enum class LoadResult : quint8 {
        Unchanged,
        Changed,
        ParseError,
        Error,
    };

    struct Location {
        QString path;
        QStringList section;
        QString legacyPath;
    };

    explicit SettingsFile(Location location, QObject* parent = nullptr);

    [[nodiscard]] std::optional<QJsonValue> read() const;
    void write(const QJsonValue& json);

    LoadResult load(bool reportErrors = true);

signals:
    void changed(); // Data changed, not file watcher event
    void saved();
    void readFailed(const QString& error);
    void writeFailed(const QString& error);

private:
    Location m_location;
    QFileSystemWatcher* m_watcher;
    QTimer* m_saveDebounce;
    QTimer* m_loadDebounce;
    int m_loadRetries;
    std::optional<QJsonValue> m_lastData;
    std::optional<QJsonValue> m_pendingWrite;

    void onFileChanged();
    void onDirChanged();

    void initWatcher();
    void scheduleLoad();
    void onLoadDebounced();
    void save();
};

} // namespace hyprstack::settings
