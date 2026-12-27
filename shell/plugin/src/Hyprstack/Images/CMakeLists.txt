find_package(ZLIB REQUIRED)

qml_module(hyprstack-images
    URI Hyprstack.Images
    SOURCES
        cachingimageprovider.cpp
        imagecacher.cpp
        imageanalyser.cpp
        iutils.cpp
    LIBRARIES
        Qt::Gui
        Qt::Quick
        Qt::Concurrent
        ZLIB::ZLIB
)
