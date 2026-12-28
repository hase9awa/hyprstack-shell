#include "cachingimageprovider.hpp"

#include <qelapsedtimer.h>
#include <qfileinfo.h>
#include <qimage.h>
#include <qimagereader.h>
#include <qloggingcategory.h>
#include <qrunnable.h>
#include <qthread.h>
#include <qthreadpool.h>

#include <atomic>
#include <limits>
#include <utility>

#include "imagecacher.hpp"

namespace {

Q_LOGGING_CATEGORY(lcCProv, "hyprstack.images.cacheprovider", QtInfoMsg)

} // namespace

namespace hyprstack::images {

using Qt::StringLiterals::operator""_s;

namespace {

// A fresh folder misses on every visible tile at once, and decoding those
// originals at full speed on the shared pool starves the interface: the
// compositor gets no core left to paint with and the screen freezes until
// the batch is through. Responses therefore get a pool of their own that
// always leaves one core free, so the grid keeps rendering while its
// previews are built.
QThreadPool& responsePool() {
    struct Pool {
        QThreadPool pool;
        Pool() { pool.setMaxThreadCount(qMax(1, QThread::idealThreadCount() - 1)); }
    };
    static Pool instance;
    return instance.pool;
}

// One line per burst of tile requests says how long the pool stayed busy
// and how much of that was actual decoding, which separates a slow folder
// from a slow interface. Enable with
// QT_LOGGING_RULES="hyprstack.images.cacheprovider.debug=true".
struct BurstStats {
    std::atomic<int> inFlight { 0 };
    std::atomic<int> peak { 0 };
    std::atomic<int> count { 0 };
    std::atomic<qint64> workMs { 0 };
    QElapsedTimer since;
};
BurstStats g_burst;

class CachingImageResponse final : public QQuickImageResponse, public QRunnable {
public:
    CachingImageResponse(QString id, const QSize& requestedSize, ImageCacher::FillMode fillMode);

    [[nodiscard]] QQuickTextureFactory* textureFactory() const override;

    [[nodiscard]] QString errorString() const override;

    void run() override;
    void cancel() override { m_cancelled.store(true, std::memory_order_relaxed); }

private:
    void process();

    QString m_id;
    QSize m_requestedSize;
    ImageCacher::FillMode m_fillMode;
    std::atomic_bool m_cancelled = false;
    QImage m_image;
    QString m_error;
};

CachingImageResponse::CachingImageResponse(QString id, const QSize& requestedSize, ImageCacher::FillMode fillMode)
    : m_id(std::move(id))
    , m_requestedSize(requestedSize)
    , m_fillMode(fillMode) {
    setAutoDelete(false);
}

QQuickTextureFactory* CachingImageResponse::textureFactory() const {
    return QQuickTextureFactory::textureFactoryForImage(m_image);
}

QString CachingImageResponse::errorString() const {
    return m_error;
}

void CachingImageResponse::run() {
    // The pool is ours alone, so demoting it cannot starve anything but our
    // own previews: a cold batch yields to the interface instead of
    // competing with it for a core.
    QThread::currentThread()->setPriority(QThread::LowestPriority);
    QElapsedTimer work;
    work.start();
    if (!m_cancelled.load(std::memory_order_relaxed))
        process();

    // The line prints when the last response of the batch leaves the pool.
    const auto pending = g_burst.inFlight.fetch_sub(1, std::memory_order_relaxed);
    g_burst.count.fetch_add(1, std::memory_order_relaxed);
    g_burst.workMs.fetch_add(work.elapsed(), std::memory_order_relaxed);
    const int live = pending;
    int peak = g_burst.peak.load(std::memory_order_relaxed);
    while (live > peak && !g_burst.peak.compare_exchange_weak(peak, live, std::memory_order_relaxed)) {}
    if (pending == 1)
        qCDebug(lcCProv).noquote() << "response burst:" << g_burst.count.exchange(0) << "responses in"
                                   << g_burst.since.elapsed() << "ms (pool work" << g_burst.workMs.exchange(0)
                                   << "ms, peak parallel" << g_burst.peak.exchange(0) << ")";
    emit finished();
}

void CachingImageResponse::process() {
    QString path = QString::fromUtf8(m_id.toUtf8().percentDecoded());
    if (!path.startsWith(u'/'))
        path.prepend(u'/');

    if (!QFileInfo::exists(path)) {
        m_error = u"Source file does not exist: "_s + path;
        qCWarning(lcCProv).noquote() << m_error;
        return;
    }

    QSize size = m_requestedSize;
    const bool needsW = size.width() <= 0;
    const bool needsH = size.height() <= 0;

    // If both dimensions are missing, return the original directly
    if (needsW && needsH) {
        qCDebug(lcCProv).noquote() << "Given source size is invalid, returning original:" << path;
        QImageReader reader(path);
        reader.setAutoTransform(true);
        m_image = reader.read();
        if (m_image.isNull()) {
            m_error = u"Failed to decode source: "_s + path;
            qCWarning(lcCProv).noquote() << m_error;
        }
        return;
    }

    // If one dimension is missing, derive it from the source aspect ratio
    if (needsW || needsH) {
        const QImageReader sourceReader(path);
        auto sourceSize = sourceReader.size();
        if (sourceReader.transformation().testFlag(QImageIOHandler::TransformationRotate90))
            sourceSize.transpose();
        if (!sourceSize.isValid() || sourceSize.isEmpty()) {
            m_error = u"Could not determine source size for: "_s + path;
            qCWarning(lcCProv).noquote() << m_error;
            return;
        }

        const qint64 missing = needsW
            ? qRound64(static_cast<qreal>(size.height()) * sourceSize.width() / sourceSize.height())
            : qRound64(static_cast<qreal>(size.width()) * sourceSize.height() / sourceSize.width());
        if (missing > std::numeric_limits<int>::max()) {
            m_error = u"Requested image size is too large"_s;
            return;
        }
        const int dimension = std::max(1, static_cast<int>(missing));
        if (needsW)
            size.setWidth(dimension);
        else
            size.setHeight(dimension);
    }

    // Decode once in this worker and always return the requested dimensions,
    // including the first load, so small cards never upload a full wallpaper.
    m_image = ImageCacher::load(path, size, m_fillMode);
    if (m_image.isNull()) {
        m_error = u"Failed to decode source: "_s + path;
        qCWarning(lcCProv).noquote() << m_error;
    }
}

} // namespace

CachingImageProvider::CachingImageProvider(FillMode fillMode)
    : m_fillMode(fillMode) {}

QQuickImageResponse* CachingImageProvider::requestImageResponse(const QString& id, const QSize& requestedSize) {
    auto* const response = new CachingImageResponse(id, requestedSize, m_fillMode);
    if (g_burst.inFlight.fetch_add(1, std::memory_order_relaxed) == 0)
        g_burst.since.restart();
    responsePool().start(response);
    return response;
}

} // namespace hyprstack::images
