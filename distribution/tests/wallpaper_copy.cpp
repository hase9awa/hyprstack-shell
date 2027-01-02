// Build against Hyprstack.Models, Hyprstack.Images and Qt6 Gui/Qml.
#include "Models/filesystemmodel.hpp"
#include "Images/imagecacher.hpp"
#include <QBuffer>
#include <QElapsedTimer>
#include <QCoreApplication>
#include <QTemporaryDir>
#include <QThread>
#include <cassert>

using namespace hyprstack::models;
using hyprstack::images::ImageCacher;

static void waitFor(auto condition) {
    QElapsedTimer timer;
    timer.start();
    while (!condition()) {
        QCoreApplication::processEvents();
        QThread::msleep(10);
        assert(timer.elapsed() < 6000);
    }
}

int main(int argc, char** argv) {
    QCoreApplication app(argc, argv);
    QTemporaryDir directory;
    assert(directory.isValid());
    qputenv("XDG_CACHE_HOME", directory.path().toUtf8());
    const QString folder = directory.filePath("walls");
    assert(QDir().mkpath(folder + "/nested"));
    FileSystemModel model;
    model.setFilter(FileSystemModel::Filter::Images);
    model.setRecursive(true);
    model.setPath(folder);
    waitFor([&] { return !model.loading(); });

    QImage image(100, 50, QImage::Format_RGB32);
    image.fill(Qt::red);
    QBuffer png;
    assert(image.save(&png, "PNG"));
    int scans = 0, changes = 0;
    QObject::connect(&model, &FileSystemModel::loadingChanged, [&] { scans += !model.loading(); });
    QObject::connect(&model, &FileSystemModel::entriesChanged, [&] { ++changes; });
    QFile file(folder + "/nested/test.png");
    assert(file.open(QIODevice::WriteOnly));
    waitFor([&] { return scans >= 2; });
    assert(model.rowCount() == 0);
    assert(file.write(png.data()) == png.size());
    file.close();
    waitFor([&] { return model.rowCount() == 1; });

    const auto preview = [&] {
        return ImageCacher::load(file.fileName(), {31, 29}, ImageCacher::FillMode::Crop);
    };
    assert(preview().size() == QSize(31, 29));
    assert(preview().pixelColor(0, 0) == Qt::red);
    QFile partial(folder + "/partial.png");
    assert(partial.open(QIODevice::WriteOnly));
    assert(partial.write(png.data().left(40)) == 40 && partial.flush());
    waitFor([&] { return model.rowCount() == 2; });
    const int before = changes;
    assert(partial.write(png.data().mid(40)) == png.size() - 40);
    partial.close();
    waitFor([&] { return changes > before; });
    image.fill(Qt::green);
    assert(image.save(file.fileName()));
    assert(preview().pixelColor(0, 0) == Qt::green);
    assert(file.remove());
    ImageCacher::prune();
    assert(QDir(directory.filePath("hyprstack/imagecache/previews-v1")).entryList({"*.png"}).isEmpty());
}
