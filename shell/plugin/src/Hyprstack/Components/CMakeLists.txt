qml_module(hyprstack-components
    URI Hyprstack.Components
    SOURCES
        animatedrepeater.cpp
        edgereservation.cpp
        lazylistview.cpp
        wavyline.cpp
        buttonrow.cpp
        circularindicatormanager.cpp
        linearindicatormanager.cpp
        sparklineitem.cpp
        visualiserbars.cpp
    LIBRARIES
        Qt::Gui
        Qt::Quick
        hyprstack-core
    DEPENDENCIES
        Hyprstack
)

# Reserve transparent margins without a Qt Quick render thread per edge.
find_package(LayerShellQt 6.6 QUIET)
if(TARGET LayerShellQt::Interface)
    target_link_libraries(hyprstack-components PRIVATE LayerShellQt::Interface)
    target_compile_definitions(hyprstack-components PRIVATE HAVE_LAYER_SHELL_QT)
endif()
