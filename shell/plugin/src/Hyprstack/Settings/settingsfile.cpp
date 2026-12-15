#include "settingsfile.hpp"

#include <qdir.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qjsondocument.h>
#include <qjsonobject.h>
#include <qloggingcategory.h>
#include <qsavefile.h>
#include <qset.h>

#include <cerrno>
#include <sys/file.h>
#include <utility>

#include "util/i18n.hpp"

namespace {

Q_LOGGING_CATEGORY(lcSettingsFile, "hyprstack.settings.file", QtInfoMsg)

} // namespace

namespace hyprstack::settings {

using Qt::StringLiterals::operator""_s;
using util::i18n::mark;

namespace {

// Max retries for loads which fail due to malformed JSON, e.g. partial writes
constexpr int k_maxLoadRetries = 3;
const QStringList k_sections { u"monitors"_s, u"tokens"_s, u"monitorTokens"_s };
const QJsonValue k_absent(QJsonValue::Undefined);

SettingsFile::LoadResult readDocument(const QString& path, QJsonObject& result, QString& message) {
    using Result = SettingsFile::LoadResult;
    QFile file(path);
    if (!file.exists())
        return Result::Unchanged;
    if (!file.open(QIODevice::ReadOnly)) {
        message = mark(u"Failed to open: %1"_s, { file.errorString() });
        return Result::Error;
    }

    QJsonParseError error;
    const auto doc = QJsonDocument::fromJson(file.readAll(), &error);
    if (error.error != QJsonParseError::NoError || !doc.isObject()) {
        message = mark(u"Failed to parse: %1"_s, { error.errorString() });
        return Result::ParseError;
    }
    result = doc.object();
    return Result::Unchanged;
}

QJsonValue getSection(QJsonObject doc, const QStringList& section) {
    for (const auto& key : section) {
        const auto value = doc.value(key);
        if (!value.isObject())
            return value;
        doc = value.toObject();
    }
    if (section.isEmpty()) {
        for (const auto& key : k_sections)
            doc.remove(key);
    }
    return doc;
}

QJsonObject setSection(QJsonObject doc, const QStringList& section, const QJsonObject& value, qsizetype index = 0) {
    if (section.isEmpty()) {
        auto result = value;
        for (const auto& key : k_sections) {
            if (doc.contains(key))
                result.insert(key, doc.value(key));
        }
        return result;
    }

    const auto& key = section.at(index);
    doc.insert(key, index + 1 == section.size() ? value : setSection(doc.value(key).toObject(), section, value, index + 1));
    return doc;
}

// Each writer owns the fields it changed, including deletions. Rebase those
// edits on the latest document so layout and shell writes can overlap.
QJsonValue mergeChanges(const QJsonValue& before, const QJsonValue& after, const QJsonValue& stored) {
    if (before == after)
        return stored;
    if ((!after.isUndefined() && !after.isObject()) || (!before.isObject() && !after.isObject()))
        return after;

    const auto previous = before.toObject();
    const auto edited = after.toObject();
    auto result = stored.toObject();
    const auto previousKeys = previous.keys();
    const auto editedKeys = edited.keys();
    QSet<QString> keys(previousKeys.begin(), previousKeys.end());
    for (const auto& key : editedKeys)
        keys.insert(key);
    for (const auto& key : keys) {
        const auto value = mergeChanges(previous.value(key), edited.value(key), result.value(key));
        if (value.isUndefined())
            result.remove(key);
        else
            result.insert(key, value);
    }
    return result.isEmpty() && after.isUndefined() ? k_absent : QJsonValue(result);
}

} // namespace

SettingsFile::SettingsFile(Location location, QObject* parent)
    : QObject(parent)
    , m_location(std::move(location))
    , m_watcher(new QFileSystemWatcher(this))
    , m_saveDebounce(new QTimer(this))
    , m_loadDebounce(new QTimer(this))
    , m_loadRetries(0) {
    m_saveDebounce->setSingleShot(true);
    m_saveDebounce->setInterval(500); // Save at most once every 500ms
    QObject::connect(m_saveDebounce, &QTimer::timeout, this, &SettingsFile::save);

    m_loadDebounce->setSingleShot(true);
    m_loadDebounce->setInterval(50); // Coalesce watcher events within 50ms
    QObject::connect(m_loadDebounce, &QTimer::timeout, this, &SettingsFile::onLoadDebounced);

    QObject::connect(m_watcher, &QFileSystemWatcher::fileChanged, this, &SettingsFile::onFileChanged);
    QObject::connect(m_watcher, &QFileSystemWatcher::directoryChanged, this, &SettingsFile::onDirChanged);

    initWatcher();
}

std::optional<QJsonValue> SettingsFile::read() const {
    return m_pendingWrite ? m_pendingWrite : m_lastData;
}

void SettingsFile::write(const QJsonValue& json) {
    m_pendingWrite = json;
    save();
}

void SettingsFile::onFileChanged() {
    initWatcher(); // Re-add path in case the file was replaced
    scheduleLoad();
}

void SettingsFile::onDirChanged() {
    initWatcher();
    scheduleLoad();
}

void SettingsFile::initWatcher() {
    for (const auto& path : { m_location.path, m_location.legacyPath }) {
        if (path.isEmpty())
            continue;
        const QFileInfo info(path);
        const auto dir = info.absolutePath();
        if (QDir(dir).exists() && !m_watcher->directories().contains(dir))
            m_watcher->addPath(dir);
        if (info.exists() && !m_watcher->files().contains(path))
            m_watcher->addPath(path);
    }
}

void SettingsFile::scheduleLoad() {
    // Ignore if a load is already pending
    if (m_loadDebounce->isActive())
        return;

    m_loadRetries = 0;
    m_loadDebounce->start();
}

void SettingsFile::onLoadDebounced() {
    const auto isFinalTry = m_loadRetries >= k_maxLoadRetries;

    if (load(isFinalTry) == LoadResult::ParseError && !isFinalTry) {
        // Likely a partial write, retry after another debounce
        ++m_loadRetries;
        qCDebug(lcSettingsFile, "Retrying load of %s (%d/%d)", qUtf8Printable(m_location.path), m_loadRetries, k_maxLoadRetries);
        m_loadDebounce->start();
    }
}

SettingsFile::LoadResult SettingsFile::load(bool reportErrors) {
    QJsonObject doc;
    QString message;
    auto result = readDocument(m_location.path, doc, message);
    auto value = getSection(doc, m_location.section);
    if (result == LoadResult::Unchanged && value.isUndefined() && doc.value(u"schemaVersion"_s).toInt() < 1
        && !m_location.legacyPath.isEmpty() && QFile::exists(m_location.legacyPath)) {
        QJsonObject legacy;
        result = readDocument(m_location.legacyPath, legacy, message);
        value = legacy;
    }
    if (result != LoadResult::Unchanged) {
        if (result != LoadResult::ParseError || reportErrors) {
            qCWarning(lcSettingsFile) << m_location.path << message;
            emit readFailed(message);
        }
        return result;
    }

    const auto json = value.isUndefined() ? std::optional<QJsonValue>() : std::optional(value);
    if (json == m_lastData)
        return LoadResult::Unchanged;

    if (m_pendingWrite)
        m_pendingWrite = mergeChanges(m_lastData.value_or(k_absent), *m_pendingWrite, value);
    m_lastData = json;
    emit changed();
    return LoadResult::Changed;
}

void SettingsFile::save() {
    if (!m_pendingWrite || m_saveDebounce->isActive())
        return;
    m_saveDebounce->start();

    const auto fail = [this](const QString& message) {
        m_pendingWrite.reset();
        qCWarning(lcSettingsFile) << m_location.path << message;
        emit writeFailed(message);
    };
    const auto dir = QFileInfo(m_location.path).absolutePath();

    if (!QDir().mkpath(dir)) {
        fail(mark(u"Failed to create parent directory"_s));
        return;
    }

    QFile lock(dir + u"/.settings.lock"_s);
    if (!lock.open(QIODevice::ReadWrite)) {
        fail(mark(u"Failed to open: %1"_s, { lock.errorString() }));
        return;
    }
    if (flock(lock.handle(), LOCK_EX | LOCK_NB) < 0) {
        if (errno != EWOULDBLOCK && errno != EINTR)
            fail(mark(u"Failed to write: %1"_s, { lock.fileName() }));
        return;
    }

    QJsonObject doc;
    QString message;
    if (readDocument(m_location.path, doc, message) != LoadResult::Unchanged) {
        fail(message);
        return;
    }
    auto current = getSection(doc, m_location.section);
    if (current.isUndefined() && doc.value(u"schemaVersion"_s).toInt() < 1)
        current = m_lastData.value_or(k_absent);
    const auto merged = mergeChanges(m_lastData.value_or(k_absent), *m_pendingWrite, current).toObject();
    const auto next = setSection(doc, m_location.section, merged);
    if (next != doc || !QFile::exists(m_location.path)) {
        QSaveFile file(m_location.path);
        if (!file.open(QIODevice::WriteOnly)) {
            fail(mark(u"Failed to open: %1"_s, { file.errorString() }));
            return;
        }
        const auto data = QJsonDocument(next).toJson();
        if (file.write(data) != data.size() || !file.commit()) {
            fail(mark(u"Failed to write: %1"_s, { file.errorString() }));
            return;
        }
    }

    lock.close();
    const auto changedOnDisk = *m_pendingWrite != QJsonValue(merged);
    m_pendingWrite.reset();
    m_lastData = merged;
    initWatcher(); // The file may have just been created, or replaced by the rename
    if (changedOnDisk)
        emit changed();
    emit saved();
}

} // namespace hyprstack::settings
