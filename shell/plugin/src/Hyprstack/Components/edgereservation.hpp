#pragma once

#include <qobject.h>
#include <qqmlintegration.h>
#include <qrasterwindow.h>

#include <memory>

namespace hyprstack::components {

// An exclusive zone needs a mapped surface, but never draws any content.
class EdgeReservation : public QObject {
    Q_OBJECT
    QML_ELEMENT

public:
    using QObject::QObject;

    Q_INVOKABLE bool reserve(const QString& output, Qt::Edge edge, int size);

private:
    std::unique_ptr<QRasterWindow> m_surface;
};

}
