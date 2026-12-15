#include "edgereservation.hpp"

#ifdef HAVE_LAYER_SHELL_QT
#include <LayerShellQt/Window>
#include <qguiapplication.h>
#include <qpainter.h>
#include <qscreen.h>

namespace {

class TransparentSurface final : public QRasterWindow {
    void paintEvent(QPaintEvent*) override {
        QPainter painter(this);
        painter.setCompositionMode(QPainter::CompositionMode_Source);
        painter.fillRect(QRect(QPoint(), size()), Qt::transparent);
    }
};

}
#endif

namespace hyprstack::components {

bool EdgeReservation::reserve(const QString& output, Qt::Edge edge, int size) {
#ifdef HAVE_LAYER_SHELL_QT
    using Layer = LayerShellQt::Window;
    // A changed zone requires a new layer commit even though the transparent
    // pixel never changes. Remap only when the bound edge, output or size changes.
    m_surface.reset();
    if (size <= 0)
        return true;

    QScreen* screen = nullptr;
    for (auto* candidate : QGuiApplication::screens()) {
        if (candidate->name() == output) {
            screen = candidate;
            break;
        }
    }
    if (!screen || !QGuiApplication::platformName().startsWith(QStringLiteral("wayland")))
        return false;

    auto surface = std::make_unique<TransparentSurface>();
    surface->setFlags(Qt::FramelessWindowHint | Qt::WindowTransparentForInput | Qt::WindowDoesNotAcceptFocus);
    auto format = surface->format();
    format.setAlphaBufferSize(8);
    surface->setFormat(format);
    surface->setScreen(screen);
    surface->resize(1, 1);

    auto* layer = Layer::get(surface.get());
    layer->setScreen(screen);
    layer->setScope(QStringLiteral("hyprstack-border-exclusion"));
    layer->setLayer(Layer::LayerTop);
    layer->setKeyboardInteractivity(Layer::KeyboardInteractivityNone);
    switch (edge) {
    case Qt::TopEdge: layer->setAnchors(Layer::AnchorTop); break;
    case Qt::BottomEdge: layer->setAnchors(Layer::AnchorBottom); break;
    case Qt::LeftEdge: layer->setAnchors(Layer::AnchorLeft); break;
    case Qt::RightEdge: layer->setAnchors(Layer::AnchorRight); break;
    }
    layer->setExclusiveZone(size);
    surface->show();
    m_surface = std::move(surface);
    return true;
#else
    Q_UNUSED(output)
    Q_UNUSED(edge)
    Q_UNUSED(size)
    return false;
#endif
}

}
