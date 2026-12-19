#!/usr/bin/env bash
set -euo pipefail

mkdir -p artifacts
runtime_dir="$(mktemp -d)"
chmod 700 "$runtime_dir"

# The visual smoke host runs from the build tree, so Meson's post-install
# schema compilation does not run. Compile the project's schema into an
# isolated directory and point GSettings at it for this test session.
schema_dir="$runtime_dir/schemas"
mkdir -p "$schema_dir"
cp data/display.gschema.xml "$schema_dir/io.elementary.settings.display.gschema.xml"
glib-compile-schemas --strict "$schema_dir"

cleanup() {
    rm -rf "$runtime_dir"
}
trap cleanup EXIT

dbus-run-session -- bash -euo pipefail -c '
    export XDG_RUNTIME_DIR="$1"
    export DISPLAY=:99
    export GDK_BACKEND=x11
    export GSETTINGS_SCHEMA_DIR="$1/schemas"

    Xvfb :99 -screen 0 1600x1200x24 -nolisten tcp > artifacts/xvfb.log 2>&1 &
    xvfb_pid=$!

    mutter --headless \
        --wayland-display=wayland-issue430 \
        --virtual-monitor=1920x1080 \
        --virtual-monitor=2560x1440 \
        --virtual-monitor=1080x1920 \
        > artifacts/mutter.log 2>&1 &
    mutter_pid=$!

    cleanup_session() {
        kill "$mutter_pid" "$xvfb_pid" 2>/dev/null || true
        wait "$mutter_pid" "$xvfb_pid" 2>/dev/null || true
    }
    trap cleanup_session EXIT

    ready=0
    for attempt in $(seq 1 30); do
        if ! kill -0 "$mutter_pid" 2>/dev/null; then
            cat artifacts/mutter.log
            echo "Mutter exited before exposing DisplayConfig" >&2
            exit 1
        fi
        if gdbus call --session \
            --dest org.gnome.Mutter.DisplayConfig \
            --object-path /org/gnome/Mutter/DisplayConfig \
            --method org.gnome.Mutter.DisplayConfig.GetCurrentState \
            >/dev/null 2>&1; then
            ready=1
            break
        fi
        sleep 1
    done

    if [ "$ready" -ne 1 ]; then
        cat artifacts/mutter.log
        echo "Mutter DisplayConfig did not become ready" >&2
        exit 1
    fi

    ./build/src/issue-430-visual-smoke > artifacts/visual-smoke.log 2>&1 &
    app_pid=$!
    sleep 6

    if ! kill -0 "$app_pid" 2>/dev/null; then
        cat artifacts/visual-smoke.log
        echo "Visual smoke-test host exited unexpectedly" >&2
        exit 1
    fi

    import -window root artifacts/issue-430-three-monitor-layout.png
    kill "$app_pid"
    wait "$app_pid" 2>/dev/null || true

    test -s artifacts/issue-430-three-monitor-layout.png
    cat artifacts/visual-smoke.log
' _ "$runtime_dir"
