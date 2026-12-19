test_sources = files(
    'test_notify.vala',
    '../src/Objects/VirtualMonitor.vala',
    '../src/Objects/Monitor.vala',
    '../src/Objects/MonitorMode.vala',
    '../src/Objects/MonitorLayout.vala',
    '../src/Interfaces/MutterDisplayConfig.vala',
    '../src/Utils.vala'
)

test_exe = executable(
    'issue-430-notify-tests',
    test_sources,
    dependencies: [
        dependency('glib-2.0'),
        dependency('gio-2.0'),
        dependency('gobject-2.0'),
        dependency('gtk4'),
        dependency('gee-0.8')
    ]
)

test('issue-430-notify-batching', test_exe)
