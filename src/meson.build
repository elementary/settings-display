plug_files = files(
    'Utils.vala',
    'SettingsDaemon.vala',
    'DisplayPlug.vala',
    'Interfaces/NightLightManager.vala',
    'Interfaces/MutterDisplayConfig.vala',
    'Interfaces/SensorManager.vala',
    'Objects/VirtualMonitor.vala',
    'Objects/MonitorMode.vala',
    'Objects/MonitorManager.vala',
    'Objects/Monitor.vala',
    'Objects/MonitorLayoutManager.vala',
    'Objects/MonitorLayout.vala',
    'Views/NightLightView.vala',
    'Views/DisplaysView.vala',
    'Views' / 'FiltersView.vala',
    'Widgets/DisplayWidget.vala',
    'Widgets/DisplaysOverlay.vala',
    'Widgets' / 'MonitorLabel.vala',
)

switchboard_dep = dependency('switchboard-3')
switchboard_plugsdir = switchboard_dep.get_variable('plugsdir', pkgconfig_define: ['libdir', libdir])

shared_module(
    meson.project_name(),
    plug_files,
    config_file,
    gresource,
    dependencies: [
        dependency('glib-2.0'),
        dependency('gio-2.0'),
        dependency('gobject-2.0'),
        dependency('granite-7', version: '>=7.7.0'),
        dependency('gtk4'),
        dependency('gtk4-x11'),
        dependency('libadwaita-1'),
        dependency('pantheon-wayland-1'),
        meson.get_compiler('vala').find_library('posix'),
        switchboard_dep
    ],
    install: true,
    install_dir : switchboard_plugsdir / 'hardware'
)

# Build a test host that instantiates the production DisplaysView and
# DisplaysOverlay against a headless Mutter DisplayConfig service. This is
# opt-in so stable builds are not affected by the upstream MonitorLabel issue.
if get_option('visual-smoke')
    executable(
        'issue-430-visual-smoke',
        plug_files,
        config_file,
        gresource,
        'Issue430VisualSmoke.vala',
        dependencies: [
            dependency('glib-2.0'),
            dependency('gio-2.0'),
            dependency('gobject-2.0'),
            dependency('granite-7', version: '>=7.7.0'),
            dependency('gtk4'),
            dependency('gtk4-x11'),
            dependency('libadwaita-1'),
            dependency('pantheon-wayland-1'),
            meson.get_compiler('vala').find_library('posix'),
            meson.get_compiler('c').find_library('m'),
            switchboard_dep
        ],
        install: false
    )
endif
