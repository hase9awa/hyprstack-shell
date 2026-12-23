// Reproduce the two Qt toplevels and modal save path of Telegram Desktop.
#include <QApplication>
#include <QDir>
#include <QFileDialog>
#include <QTimer>
#include <QWidget>
#include <cstdio>

int main(int argc, char **argv) {
    QApplication app(argc, argv);
    app.setApplicationName("com.ayugram.desktop");
    app.setDesktopFileName("com.ayugram.desktop");
    QWidget chat, viewer;
    chat.setWindowTitle("Test chat");
    viewer.setWindowTitle("Media viewer");
    chat.show();
    QTimer::singleShot(300, &viewer, &QWidget::showFullScreen);
    QTimer::singleShot(900, [&] {
        const auto path = QDir::home().filePath("photo test.jpg");
        const auto saved = QFileDialog::getSaveFileName(&viewer, "Save As", path, "Photos (*.jpg);;All files (*)");
        std::puts(qPrintable(saved));
        const auto video = QDir::home().filePath("video test.mp4");
        const auto cancelled = QFileDialog::getSaveFileName(&viewer, "Save As", video, "Video Files (*.mp4);;All files (*)");
        app.exit(saved == path && cancelled.isEmpty() ? 0 : 1);
    });
    return app.exec();
}
