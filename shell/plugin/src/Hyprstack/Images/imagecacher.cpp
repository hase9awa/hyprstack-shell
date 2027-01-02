#include "imagecacher.hpp"

#include <qcryptographichash.h>
#include <qdatetime.h>
#include <qdir.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qimage.h>
#include <qimagereader.h>
#include <qloggingcategory.h>
#include <qpainter.h>
#include <qsavefile.h>
#include <qthread.h>
#include <qthreadpool.h>
#include <qtimer.h>
#include <qurl.h>
#include <qtconcurrentrun.h>

#include <QtEndian>

#include <zlib.h>

#include <algorithm>

namespace {

Q_LOGGING_CATEGORY(lcCacher, "hyprstack.images.cacher", QtInfoMsg)

} // namespace

namespace hyprstack::images {

using Qt::StringLiterals::operator""_s;

namespace {

// A cache entry covers a quantized size rather than an exact request, so a
// window resized by a few pixels reuses the same file. Freedesktop's
// thumbnail spec fixes its pools for the same reason.
constexpr int kSizeStep = 64;
constexpr qint64 kBudgetBytes = 256LL * 1024 * 1024;
constexpr qint64 kTargetBytes = 200LL * 1024 * 1024;
constexpr qint64 kPruneIntervalMs = 24LL * 60 * 60 * 1000;
// The pass waits this long after the shell starts. Startup is the busiest
// stretch for a weak machine, and nothing about cleanup is urgent; the delay
// can be overridden with HYPRSTACK_PRUNE_DELAY_MS, which the tests use.
constexpr int kPruneStartDelayMs = 30 * 1000;
constexpr int kMaxDimension = 16384;
constexpr qint64 kMaxPixels = 64LL * 1024 * 1024;
// Scaled decoders may overshoot the requested size by a codec block (at
// most 16 px for JPEG). Anything further off means setScaledSize was
// ignored and the original file came back.
constexpr int kScaleMargin = 32;

QString sha256sum(const QString& path) {
    const QFileInfo info(path);
    if (!info.isFile()) {
        return {};
    }
    // Only the path identifies an entry. Modification time and size live
    // inside the PNG (Thumb::MTime, Thumb::Size) and are checked on read, so
    // a touched file is regenerated under the same name instead of leaving
    // an orphan behind, which hashing them into the name would cause.
    return QString::fromLatin1(
        QCryptographicHash::hash(info.canonicalFilePath().toUtf8(), QCryptographicHash::Sha256).toHex());
}

QString fillSuffix(ImageCacher::FillMode fillMode) {
    switch (fillMode) {
    case ImageCacher::FillMode::Crop:
        return u"crop"_s;
    case ImageCacher::FillMode::Fit:
        return u"fit"_s;
    default:
        return u"stretch"_s;
    }
}

struct ThumbMeta {
    QString uri;
    qint64 mtime = -1;
    qint64 bytes = -1;
    bool png = false;
    bool sawText = false; // at least one text chunk was seen
    bool clean = false;   // the walk reached IDAT without error
};

// Inflates the zlib stream of a zTXt chunk. Long values such as a
// percent-encoded path are written compressed by Qt, so without this the
// URI would silently read as empty.
QByteArray inflateZlib(const QByteArray& compressed) {
    if (compressed.isEmpty())
        return {};
    z_stream stream{};
    if (inflateInit(&stream) != Z_OK)
        return {};
    stream.next_in = reinterpret_cast<Bytef*>(const_cast<char*>(compressed.constData()));
    stream.avail_in = static_cast<uInt>(compressed.size());

    QByteArray out;
    out.resize(compressed.size() * 4 + 256);
    for (;;) {
        stream.next_out = reinterpret_cast<Bytef*>(out.data() + stream.total_out);
        stream.avail_out = static_cast<uInt>(out.size() - static_cast<qsizetype>(stream.total_out));
        const int status = inflate(&stream, Z_NO_FLUSH);
        if (status == Z_STREAM_END)
            break;
        if (stream.avail_out == 0) {
            // The output buffer filled up: grow it and continue. More space
            // is exactly the fix for Z_BUF_ERROR in that case.
            if (out.size() > 1024 * 1024) { // text chunks are small; refuse runaway growth
                inflateEnd(&stream);
                return {};
            }
            out.resize(out.size() * 2);
            continue;
        }
        // Anything else with room left means the input ended mid-stream or
        // the data is corrupt; both are unreadable metadata.
        inflateEnd(&stream);
        return {};
    }
    out.truncate(static_cast<qsizetype>(stream.total_out));
    inflateEnd(&stream);
    return out;
}

// Reads the Thumb::* entries straight out of the PNG header chunks. Prune
// inspects every file in the cache, and decoding all those pixels costs
// about a second even on a fast machine; QImageReader::text() does not
// expose the metadata in this Qt version, so the chunks before IDAT are
// walked here instead.
ThumbMeta readThumbMeta(const QString& path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return {};

    static const unsigned char kSignature[8] = {0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A};
    if (file.read(8) != QByteArray(reinterpret_cast<const char*>(kSignature), 8))
        return {};

    ThumbMeta meta;
    bool firstChunk = true;
    bool reachedIdat = false;
    for (;;) {
        const QByteArray lengthBytes = file.read(4);
        if (lengthBytes.size() != 4)
            break;
        const quint32 length = qFromBigEndian<quint32>(reinterpret_cast<const uchar*>(lengthBytes.constData()));
        const QByteArray type = file.read(4);
        if (type.size() != 4)
            break;
        if (firstChunk) {
            if (type != "IHDR")
                return {};
            firstChunk = false;
            meta.png = true;
        }
        if (type == "IDAT") {
            reachedIdat = true;
            break; // our metadata always precedes the pixels
        }
        if (length > 1024 * 1024) // a text chunk is small; a bigger one is not ours
            break;
        const QByteArray data = file.read(length);
        if (static_cast<quint32>(data.size()) != length)
            break;
        file.read(4); // CRC, unchecked: the source file's stats are authoritative

        auto assign = [&meta](const QString& key, const QString& value) {
            if (key == u"Thumb::URI"_s)
                meta.uri = value;
            else if (key == u"Thumb::MTime"_s)
                meta.mtime = value.toLongLong();
            else if (key == u"Thumb::Size"_s)
                meta.bytes = value.toLongLong();
        };

        if (type == "tEXt") {
            const qsizetype nul = data.indexOf('\0');
            if (nul > 0)
                assign(QString::fromLatin1(data.left(nul)), QString::fromLatin1(data.mid(nul + 1)));
        } else if (type == "zTXt") {
            // keyword \0 compressionMethod(0 = deflate) compressed-stream
            const qsizetype nul = data.indexOf('\0');
            if (nul > 0 && nul + 2 <= data.size() && data.at(nul + 1) == '\0') {
                const QByteArray plain = inflateZlib(data.mid(nul + 2));
                if (!plain.isEmpty())
                    assign(QString::fromLatin1(data.left(nul)), QString::fromLatin1(plain));
            }
        } else if (type == "iTXt") {
            // keyword \0 compressionFlag compressionMethod language \0 translated \0 text
            const qsizetype keyEnd = data.indexOf('\0');
            if (keyEnd > 0 && keyEnd + 3 < data.size()) {
                const uchar flag = static_cast<uchar>(data.at(keyEnd + 1));
                const qsizetype langEnd = data.indexOf('\0', keyEnd + 3);
                const qsizetype transEnd = langEnd > 0 ? data.indexOf('\0', langEnd + 1) : -1;
                if (transEnd > 0 && transEnd + 1 < data.size()) {
                    QByteArray text = data.mid(transEnd + 1);
                    // Qt marks a long value as compressed (flag 1, deflate);
                    // a percent-encoded path lands here more often than not.
                    if (flag == 1)
                        text = inflateZlib(text);
                    if (!text.isEmpty())
                        assign(QString::fromLatin1(data.left(keyEnd)), QString::fromUtf8(text));
                }
            }
        }
        if (!meta.uri.isEmpty() && meta.mtime >= 0 && meta.bytes >= 0)
            break;
        if (type == "tEXt" || type == "zTXt" || type == "iTXt")
            meta.sawText = true;
    }
    // Reaching IDAT means every header chunk parsed; stopping early does
    // not, and a file whose walk failed is never condemned on evidence.
    meta.clean = reachedIdat;
    return meta;
}

Qt::AspectRatioMode scaleModeFor(ImageCacher::FillMode fillMode) {
    switch (fillMode) {
    case ImageCacher::FillMode::Crop:
        return Qt::KeepAspectRatioByExpanding;
    case ImageCacher::FillMode::Fit:
        return Qt::KeepAspectRatio;
    default:
        return Qt::IgnoreAspectRatio;
    }
}

// Adapts a decoded bitmap to the exact size the item asked for. The cache
// keeps the quantized frame; this runs on top of a hit or a fresh decode so
// the provider honours its contract of returning the requested dimensions.
QImage drawTo(const QImage& image, const QSize& size, ImageCacher::FillMode fillMode) {
    if (image.size() == size)
        return image;

    QImage canvas(size, QImage::Format_ARGB32);
    if (canvas.isNull())
        return {};
    canvas.fill(Qt::transparent);
    QPainter painter(&canvas);
    painter.setRenderHint(QPainter::SmoothPixmapTransform);
    if (fillMode == ImageCacher::FillMode::Crop) {
        const auto factor = std::min(static_cast<qreal>(image.width()) / size.width(),
                                     static_cast<qreal>(image.height()) / size.height());
        const auto width = size.width() * factor;
        const auto height = size.height() * factor;
        painter.drawImage(QRectF(QPointF(0, 0), QSizeF(size)), image,
                          QRectF((image.width() - width) / 2, (image.height() - height) / 2, width, height));
    } else {
        const auto scaleMode = fillMode == ImageCacher::FillMode::Fit ? Qt::KeepAspectRatio : Qt::IgnoreAspectRatio;
        const auto dimensions = image.size().scaled(size, scaleMode);
        painter.drawImage(QRect(QPoint((size.width() - dimensions.width()) / 2,
                                       (size.height() - dimensions.height()) / 2), dimensions), image);
    }
    painter.end();
    return canvas;
}

} // namespace

const QString& ImageCacher::cacheDir() {
    static const QString k_dir = [] {
        QString cache = qEnvironmentVariable("XDG_CACHE_HOME");
        if (cache.isEmpty())
            cache = QDir::homePath() + u"/.cache"_s;
        return cache + u"/hyprstack/imagecache"_s;
    }();
    return k_dir;
}

QSize ImageCacher::quantized(const QSize& size) {
    const auto round = [](int value) {
        return std::max(kSizeStep, ((value + kSizeStep - 1) / kSizeStep) * kSizeStep);
    };
    return QSize(round(size.width()), round(size.height()));
}

QString ImageCacher::cachePathFor(const QString& sourcePath, const QSize& size, FillMode fillMode) {
    const QString sha = sha256sum(sourcePath);
    if (sha.isEmpty())
        return {};

    const QString filename = u"%1@%2x%3-%4.png"_s.arg(
        sha, QString::number(size.width()), QString::number(size.height()), fillSuffix(fillMode));

    // A versioned directory: changing the entry format bumps the name and
    // drops the whole generation at once instead of hunting individual files.
    return cacheDir() + u"/previews-v1/"_s + filename;
}

QImage ImageCacher::load(const QString& sourcePath, const QSize& size, FillMode fillMode) {
    if (!size.isValid() || size.isEmpty() || size.width() > kMaxDimension || size.height() > kMaxDimension ||
        static_cast<qint64>(size.width()) * size.height() > kMaxPixels)
        return {};

    const QSize bucket = quantized(size);
    if (static_cast<qint64>(bucket.width()) * bucket.height() > kMaxPixels)
        return {};

    const auto cachePath = cachePathFor(sourcePath, bucket, fillMode);

    // Stat before the decode: the metadata written further down must describe
    // the bytes that were read, not a version of the file that replaced them
    // halfway through.
    const QFileInfo sourceInfo(sourcePath);
    const auto sourceMtime = sourceInfo.lastModified().toMSecsSinceEpoch();
    const auto sourceBytes = sourceInfo.size();

    if (!cachePath.isEmpty() && QFile::exists(cachePath)) {
        QImageReader cached(cachePath);
        QImage image = cached.read();
        // Freshness comes from the metadata: the entry was written for this
        // exact version of the source, and reading the pixels was needed
        // anyway, so the check costs nothing.
        const bool fresh = !image.isNull() && image.text(u"Thumb::MTime"_s) == QString::number(sourceMtime) &&
            image.text(u"Thumb::Size"_s) == QString::number(sourceBytes);
        if (fresh)
            return drawTo(image, size, fillMode);
    }

    const auto scaleMode = scaleModeFor(fillMode);

    QImageReader reader(sourcePath);
    reader.setAutoTransform(true);
    const auto sourceSize = reader.size();
    // What the decoder is expected to produce, in view coordinates. A null
    // size means the format gave no dimensions, so nothing is scaled upfront
    // and the read result is bounded after the fact.
    QSize expected = bucket;
    if (sourceSize.isValid()) {
        const bool rotated = reader.transformation().testFlag(QImageIOHandler::TransformationRotate90);
        // QImageReader scales in file coordinates before applying EXIF orientation.
        const auto target = rotated ? bucket.transposed() : bucket;
        auto decodedSize = sourceSize.scaled(target, scaleMode);
        if (decodedSize.width() > kMaxDimension || decodedSize.height() > kMaxDimension ||
            static_cast<qint64>(decodedSize.width()) * decodedSize.height() > kMaxPixels)
            decodedSize = sourceSize.scaled(target, Qt::KeepAspectRatio);
        reader.setScaledSize(decodedSize.expandedTo(QSize(1, 1)));
        expected = rotated ? decodedSize.transposed() : decodedSize;
    }
    QImage image = reader.read();

    if (image.isNull()) {
        qCWarning(lcCacher).noquote() << "Failed to scale" << sourcePath;
        return {};
    }

    // A decoder that ignored setScaledSize returns the original file, the
    // very thing the quantized request exists to avoid. Bring it back to the
    // bucket; the result stays uncropped so the item applies its own fill
    // mode once, which keeps the framing identical to a direct load.
    if (image.width() > expected.width() + kScaleMargin || image.height() > expected.height() + kScaleMargin)
        image = image.scaled(bucket, scaleMode, Qt::SmoothTransformation);

    if (!cachePath.isEmpty()) {
        image.setText(
            u"Thumb::URI"_s, QUrl::fromLocalFile(sourceInfo.canonicalFilePath()).toString(QUrl::FullyEncoded));
        image.setText(u"Thumb::MTime"_s, QString::number(sourceMtime));
        image.setText(u"Thumb::Size"_s, QString::number(sourceBytes));
        image.setText(u"Software"_s, u"Hyprstack imagecache"_s);

        const QString parent = QFileInfo(cachePath).absolutePath();
        if (!QDir().mkpath(parent)) {
            qCWarning(lcCacher).noquote() << "Failed to create cache dir" << parent;
        } else {
            QSaveFile saveFile(cachePath);
            if (!saveFile.open(QIODevice::WriteOnly) || !image.save(&saveFile, "PNG") || !saveFile.commit()) {
                qCWarning(
                    lcCacher, "Failed to save to %s: %s", qUtf8Printable(cachePath), qUtf8Printable(saveFile.errorString()));
            } else {
                qCDebug(lcCacher).noquote() << "Saved to" << cachePath;
            }
        }
    }

    return drawTo(image, size, fillMode);
}

void ImageCacher::pruneDue() {
    const QString dir = cacheDir();
    if (!QDir(dir).exists())
        return;

    const QString marker = dir + u"/.last-prune"_s;
    const QFileInfo info(marker);
    if (info.exists() && info.lastModified().msecsTo(QDateTime::currentDateTime()) < kPruneIntervalMs)
        return;

    // Startup is the busiest stretch for a weak machine, so the pass waits
    // until the shell has settled instead of fighting it for CPU and disk.
    // The marker is written only after a completed pass: a shell that exits
    // before the delay elapses simply retries on the next start.
    int delay = qEnvironmentVariableIntValue("HYPRSTACK_PRUNE_DELAY_MS");
    if (delay <= 0)
        delay = kPruneStartDelayMs;
    QTimer::singleShot(delay, [] {
        (void)QtConcurrent::run([] {
            // Cleanup must never outrank the interface for a core.
            QThread::currentThread()->setPriority(QThread::LowestPriority);
            prune();
            QSaveFile file(cacheDir() + u"/.last-prune"_s);
            if (file.open(QIODevice::WriteOnly))
                file.commit();
        });
    });
}

void ImageCacher::prune() {
    const QString dir = cacheDir();

    // Older entries sat flat in the cache root while current ones live in
    // previews-v1/, so a PNG left in the root is a leftover of the old
    // naming scheme. Subdirectories (notifications, clipboard) are untouched.
    const QDir root(dir);
    for (const auto& entry : root.entryInfoList({u"*.png"_s}, QDir::Files)) {
        if (entry.fileName().contains(u'@') && !QFile::remove(entry.absoluteFilePath()))
            qCWarning(lcCacher).noquote() << "Failed to remove stale cache file" << entry.absoluteFilePath();
    }

    const QDir previews(dir + u"/previews-v1"_s);
    struct Candidate {
        QString path;
        qint64 bytes;
        QDateTime touched;
    };
    QList<Candidate> fresh;
    qint64 total = 0;
    for (const auto& entry : previews.entryInfoList({u"*.png"_s}, QDir::Files)) {
        const QString path = entry.absoluteFilePath();
        const ThumbMeta meta = readThumbMeta(path);
        // A PNG carrying none of our metadata is not one of ours — an
        // interrupted walk is treated as partial evidence instead, so a
        // parsing bug can never read as "everything is foreign".
        if (!meta.png || (meta.clean && !meta.sawText)) {
            if (!QFile::remove(path))
                qCWarning(lcCacher).noquote() << "Failed to remove stale cache file" << path;
            continue;
        }
        // Only complete evidence may condemn an entry. Partially readable
        // metadata is left alone — the load path revalidates it on use — so
        // that a parsing bug can never empty the cache on its own.
        if (meta.uri.isEmpty() || meta.mtime < 0 || meta.bytes < 0) {
            fresh.append({path, entry.size(), entry.lastModified()});
            total += entry.size();
            continue;
        }
        const QString local = QUrl(meta.uri).toLocalFile();
        const QFileInfo source(local);
        // Entries whose source vanished or changed since the entry was
        // written cannot be shown as they are: drop them and let the next
        // request rebuild them.
        const bool valid =
            source.isFile() && meta.mtime == source.lastModified().toMSecsSinceEpoch() && meta.bytes == source.size();
        if (!valid) {
            if (!QFile::remove(path))
                qCWarning(lcCacher).noquote() << "Failed to remove stale cache file" << path;
            continue;
        }
        fresh.append({path, entry.size(), entry.lastModified()});
        total += entry.size();
    }

    if (total <= kBudgetBytes)
        return;

    // Over budget: drop the least recently written entries first. Wallpaper
    // collections are bounded, so creation order stands in for usage, and
    // touching files on every hit would trade writes for little gain.
    std::sort(fresh.begin(), fresh.end(), [](const Candidate& a, const Candidate& b) { return a.touched < b.touched; });
    for (const auto& candidate : fresh) {
        if (total <= kTargetBytes)
            break;
        if (QFile::remove(candidate.path))
            total -= candidate.bytes;
    }
}

} // namespace hyprstack::images