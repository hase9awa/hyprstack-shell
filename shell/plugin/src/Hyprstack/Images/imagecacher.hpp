#pragma once

#include <qimage.h>
#include <qsize.h>
#include <qstring.h>

namespace hyprstack::images {

class ImageCacher {
public:
    enum class FillMode : quint8 {
        Crop,
        Fit,
        Stretch,
    };

    static QImage load(const QString& sourcePath, const QSize& size, FillMode fillMode);

    // Starts a background cleanup when one has not run for a day. Cheap
    // enough to call on every engine start: it only stats the marker file.
    static void pruneDue();

    // Removes entries whose source changed or disappeared and enforces the
    // size budget. Runs off the UI thread, see pruneDue().
    static void prune();

private:
    static const QString& cacheDir();
    static QString cachePathFor(const QString& sourcePath, const QSize& size, FillMode fillMode);
    static QSize quantized(const QSize& size);
};

} // namespace hyprstack::images
