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
#include <qthreadpool.h>
#include <qurl.h>
#include <qtconcurrentrun.h>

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

    // Off the UI thread: the pool waits for running work at shutdown, so a
    // slow cleanup cannot outlive the process. The marker is written only
    // after a completed pass, so a failed one retries on the next start.
    (void)QtConcurrent::run([] {
        prune();
        QSaveFile file(cacheDir() + u"/.last-prune"_s);
        if (file.open(QIODevice::WriteOnly))
            file.commit();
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
        QImage image(path);
        const QString local = QUrl(image.text(u"Thumb::URI"_s)).toLocalFile();
        const QFileInfo source(local);
        // Entries without metadata, whose source vanished, or whose source
        // changed since the entry was written cannot be shown as they are:
        // drop them and let the next request rebuild them.
        const bool valid = !image.isNull() && !local.isEmpty() && source.isFile() &&
            image.text(u"Thumb::MTime"_s) == QString::number(source.lastModified().toMSecsSinceEpoch()) &&
            image.text(u"Thumb::Size"_s) == QString::number(source.size());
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