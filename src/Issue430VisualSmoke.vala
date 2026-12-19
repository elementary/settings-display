// Launch the real production DisplaysView against Mutter's DBus monitor state.

// Log the actual GTK allocations of production display widgets and their parents.
bool validate_display_widgets (Gtk.Widget widget, ref int count) {
    if (widget is Display.DisplayWidget) {
        count++;
        Gtk.Allocation allocation;
        widget.get_allocation (out allocation);
        stderr.printf (
            "DisplayWidget placement: x=%d y=%d size=%dx%d opacity=%.2f css-classes=%s\n",
            allocation.x,
            allocation.y,
            allocation.width,
            allocation.height,
            widget.get_opacity (),
            string.joinv (",", widget.get_css_classes ())
        );
        if (!widget.get_mapped () || widget.get_width () <= 0 || widget.get_height () <= 0) {
            stderr.printf (
                "Display widget failed visibility/allocation check: mapped=%s allocation=%dx%d\n",
                widget.get_mapped ().to_string (),
                widget.get_width (),
                widget.get_height ()
            );
            return false;
        }
    }

    for (var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
        if (!validate_display_widgets (child, ref count)) {
            return false;
        }
    }

    return true;
}

void log_widget_tree (Gtk.Widget widget, int depth = 0) {
    string indent = "";
    for (int i = 0; i < depth * 2; i++) {
        indent += " ";
    }
    stderr.printf (
        "%s%s visible=%s child-visible=%s mapped=%s allocation=(%dx%d)\n",
        indent,
        widget.get_type ().name (),
        widget.get_visible ().to_string (),
        widget.get_child_visible ().to_string (),
        widget.get_mapped ().to_string (),
        widget.get_width (),
        widget.get_height ()
    );

    for (var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
        log_widget_tree (child, depth + 1);
    }
}

int main (string[] args) {
    var application = new Gtk.Application (
        "io.elementary.settings.display.issue430.visual",
        GLib.ApplicationFlags.NON_UNIQUE
    );

    application.activate.connect (() => {
        // The real Switchboard host initializes Granite's stylesheet and palette.
        // Mirror that setup so production Display.css colors resolve in this host.
        Granite.init ();

        var monitor_manager = Display.MonitorManager.get_default ();
        if (monitor_manager.virtual_monitors.size != 3) {
            stderr.printf (
                "Expected exactly 3 Mutter virtual monitors, found %u\n",
                monitor_manager.virtual_monitors.size
            );
            application.quit ();
            return;
        }

        var displays_view = new Display.DisplaysView ();
        var window = new Gtk.ApplicationWindow (application) {
            title = "Issue 430 — Three Monitor Layout",
            default_width = 1440,
            default_height = 1000,
            child = displays_view
        };
        window.present ();

        // Wait until GTK has mapped and allocated the production view before
        // recording diagnostics. A successful process launch alone does not
        // prove that the monitor cards were actually laid out.
        Timeout.add (2000, () => {
            stderr.printf (
                "Visual diagnostics: Mutter virtual monitors=%u, active display widgets=%d, overlay allocation=%dx%d\n",
                monitor_manager.virtual_monitors.size,
                displays_view.displays_overlay.active_displays,
                displays_view.displays_overlay.get_width (),
                displays_view.displays_overlay.get_height ()
            );
            stderr.printf ("GTK widget allocation tree:\n");
            log_widget_tree (displays_view);

            int widget_count = 0;
            bool widgets_valid = validate_display_widgets (displays_view, ref widget_count);
            if (!widgets_valid || widget_count != 3) {
                stderr.printf (
                    "Visual assertions FAILED: expected 3 mapped, non-zero DisplayWidgets; found %d\n",
                    widget_count
                );
                application.quit ();
                return Source.REMOVE;
            }

            stderr.printf (
                "Visual assertions passed: %d production DisplayWidgets are mapped with non-zero allocations.\n",
                widget_count
            );

            // Exercise a real position change through Mutter's production Apply
            // path, then read the new coordinates back from Mutter.
            int[] expected_x = {};
            int[] expected_y = {};
            foreach (var virtual_monitor in monitor_manager.virtual_monitors) {
                expected_x += virtual_monitor.x;
                expected_y += virtual_monitor.y;
            }

            // Reproduce the issue reporter's same-Y arrangement: align the
            // middle (Samsung-sized) display's top edge with the left display.
            // Keep the X positions unchanged so the displays remain adjacent.
            expected_y[1] = expected_y[0];
            monitor_manager.virtual_monitors[1].set_position (expected_x[1], expected_y[1]);

            try {
                monitor_manager.set_monitor_config ();
                monitor_manager.get_monitor_config ();
            } catch (Error e) {
                stderr.printf ("Three-monitor changed-position Apply/read-back failed: %s\\n", e.message);
                application.quit ();
                return Source.REMOVE;
            }

            if (monitor_manager.virtual_monitors.size != 3) {
                stderr.printf (
                    "Functional assertions FAILED: expected 3 monitors after changed-position Apply/read-back, found %u\\n",
                    monitor_manager.virtual_monitors.size
                );
                application.quit ();
                return Source.REMOVE;
            }

            for (int i = 0; i < 3; i++) {
                var virtual_monitor = monitor_manager.virtual_monitors[i];
                if (virtual_monitor.x != expected_x[i] || virtual_monitor.y != expected_y[i]) {
                    stderr.printf (
                        "Functional assertions FAILED: monitor %d position after changed-position Apply/read-back: expected (%d,%d), got (%d,%d)\\n",
                        i,
                        expected_x[i],
                        expected_y[i],
                        virtual_monitor.x,
                        virtual_monitor.y
                    );
                    application.quit ();
                    return Source.REMOVE;
                }
            }

            stderr.printf (
                "Functional assertions passed: Mutter accepted the changed three-monitor layout and read back all 3 expected positions.\\n"
            );

            foreach (var virtual_monitor in monitor_manager.virtual_monitors) {
                int width, height;
                virtual_monitor.get_current_mode_size (out width, out height);
                stderr.printf (
                    "Monitor: name=%s active=%s physical-monitors=%u position=(%d,%d) size=%dx%d\n",
                    virtual_monitor.get_display_name (),
                    virtual_monitor.is_active.to_string (),
                    virtual_monitor.monitors.size,
                    virtual_monitor.x,
                    virtual_monitor.y,
                    width,
                    height
                );
            }

            return Source.REMOVE;
        });
    });

    return application.run (args);
}
