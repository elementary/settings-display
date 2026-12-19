project(
    'display',
    'vala', 'c',
    version: '8.0.3',
    meson_version: '>=0.58.0'
)

gettext_name = 'io.elementary.settings.' + meson.project_name()
gnome = import('gnome')
i18n = import('i18n')
fs = import('fs')

# make_monitor_label was added to Pantheon Wayland after the 1.1.0 stable
# interface shipped by elementary's stable repository. Detect the Vala API
# directly because stable and daily packages share the same upstream version.
pantheon_wayland_vapi = get_option('prefix') / get_option('datadir') / 'vala' / 'vapi' / 'pantheon-wayland-1.vapi'
if fs.exists (pantheon_wayland_vapi) and fs.read (pantheon_wayland_vapi).contains ('make_monitor_label')
    add_project_arguments ('--define=HAVE_PANTHEON_WAYLAND_MONITOR_LABEL', language: 'vala')
endif

prefix = get_option('prefix')
datadir = prefix / get_option('datadir')
libdir = prefix / get_option('libdir')

add_project_arguments(
    '-DGETTEXT_PACKAGE="@0@"'.format(gettext_name),
    '-DG_LOG_DOMAIN="@0@"'.format(gettext_name),
    language:'c'
)

config_data = configuration_data()
config_data.set_quoted('LOCALEDIR', get_option('prefix') / get_option('localedir'))
config_data.set_quoted('GETTEXT_PACKAGE', gettext_name)
config_file = configure_file(
    input: 'src/Config.vala.in',
    output: '@BASENAME@',
    configuration: config_data
)

subdir('data')
subdir('src')
subdir('po')

gnome.post_install(glib_compile_schemas: true)

# Compile the production VirtualMonitor implementation into the regression
# test target. Keeping this target at the project root preserves source paths
# for Meson's Vala-to-C generation when sources live under src/.
issue_430_test_sources = files(
    'tests/test_notify.vala',
    'src/Objects/VirtualMonitor.vala',
    'src/Objects/Monitor.vala',
    'src/Objects/MonitorMode.vala',
    'src/Objects/MonitorLayout.vala',
    'src/Interfaces/MutterDisplayConfig.vala',
    'src/Utils.vala'
)

cc = meson.get_compiler('c')
math_dependency = cc.find_library('m', required: true)

issue_430_test_exe = executable(
    'issue-430-notify-tests',
    issue_430_test_sources,
    dependencies: [
        dependency('glib-2.0'),
        dependency('gio-2.0'),
        dependency('gobject-2.0'),
        dependency('gtk4'),
        dependency('gee-0.8'),
        math_dependency
    ]
)

test('issue-430-notify-batching', issue_430_test_exe)
