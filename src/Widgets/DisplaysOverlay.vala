/*-
 * Copyright (c) 2014-2019 elementary, Inc. (https://elementary.io)
 *
 * This software is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Library General Public
 * License as published by the Free Software Foundation; either
 * version 2 of the License, or (at your option) any later version.
 *
 * This software is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
 * Library General Public License for more details.
 *
 * You should have received a copy of the GNU Library General Public
 * License along with this software; if not, write to the
 * Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
 * Boston, MA 02110-1301, USA.
 *
 * Authored by: Corentin Noël <corentin@elementary.io>
 *              Felix Andreas <fandreas@physik.hu-berlin.de>
 */

public class Display.DisplaysOverlay : Gtk.Box {
    private const int SNAP_LIMIT = int.MAX - 1;

    public signal void configuration_changed (bool changed);

    private Gtk.Overlay overlay;
    private bool scanning = false;
    // The ratio between the real dimensions of the virtual monitor(s) and the
    // allocated size of the overlay (min). Used for scaling movement of the
    // display widgets to changes in real monitor position and ensuring display widgets
    // fit inside overlay after dragging.
    private double current_ratio = 1.0f;
    private int current_width = 0;
    private int current_height = 0;
    private int default_x_margin = 0;
    private int default_y_margin = 0;

    private unowned Display.MonitorManager monitor_manager;
    public int active_displays { get; set; default = 0; }
    /// Number of inactive displays. This should never be decreased. Always go up from 0
    private int inactive_displays = 0;

    private List<DisplayWidget> display_widgets;

    private DisplayWidget? dragging_display = null;
    public bool only_display {
        get {
            return active_displays <= 1;
        }
    }

    private static string[] colors = {
        "@BLUEBERRY_100",
        "@STRAWBERRY_100",
        "@ORANGE_100",
        "@BANANA_100",
        "@LIME_100",
        "@GRAPE_100",
        "@COCOA_100"
    };
    private static string[] text_colors = {
        "@BLUEBERRY_900",
        "@STRAWBERRY_900",
        "@ORANGE_900",
        "@BANANA_900",
        "@LIME_900",
        "@GRAPE_900",
        "@COCOA_900"
    };

    private Gtk.GestureDrag drag_gesture;
    private MonitorLabel[] monitor_labels = {};

    construct {
        add_css_class (Granite.STYLE_CLASS_VIEW);

        overlay = new Gtk.Overlay () {
            hexpand = true,
            vexpand = true
        };
        // GtkOverlay sizes itself from its main child; overlay children do not
        // contribute to its preferred size. Keep a minimal expanding base child
        // so the monitor cards receive the full available layout area.
        overlay.set_child (new Gtk.DrawingArea () {
            content_width = 1,
            content_height = 1,
            hexpand = true,
            vexpand = true
        });
        append (overlay);

        display_widgets = new List<DisplayWidget> ();

        drag_gesture = new Gtk.GestureDrag ();
        drag_gesture.drag_begin.connect (on_drag_begin);
        drag_gesture.drag_update.connect (on_drag_update);
        drag_gesture.drag_end.connect (on_drag_end);

        add_controller (drag_gesture);

        monitor_manager = Display.MonitorManager.get_default ();
        monitor_manager.notify["virtual-monitor-number"].connect (rescan_displays);
        monitor_manager.monitors_changed.connect (rescan_displays);
        rescan_displays ();

        overlay.get_child_position.connect (get_child_position);

        map.connect (show_windows);
        unmap.connect (hide_windows);
    }

    static construct {
        var display_provider = new Gtk.CssProvider ();
        display_provider.load_from_resource ("/io/elementary/settings/display/Display.css");

        Gtk.StyleContext.add_provider_for_display (
            Gdk.Display.get_default (),
            display_provider,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        );
    }

    private double prev_dx = 0;
    private double prev_dy = 0;
    private void on_drag_begin (double x, double y) {
        if (only_display) {
            return;
        }

        Gdk.Rectangle start_rect = {(int) x, (int) y, 1, 1};
        Gtk.Allocation alloc;
        prev_dx = 0;
        prev_dy = 0;
        foreach (unowned var display_widget in display_widgets) {
            get_child_position (display_widget, out alloc);
            if (start_rect.intersect (alloc, null)) {
                if (display_widget.virtual_monitor.is_active) {
                    dragging_display = display_widget;
                }
                break;
            }
        }
    }

    // dx & dy are screen offsets from the start of dragging
    private void on_drag_update (double dx, double dy) {
        if (!only_display && dragging_display != null) {
            var delta_x = (int) ((dx - prev_dx) / current_ratio);
            var delta_y = (int) ((dy - prev_dy) / current_ratio);
            dragging_display.move_by (delta_x, delta_y);
            prev_dx = dx;
            prev_dy = dy;
        }
    }

    private void on_drag_end () {
        if (dragging_display != null) {
            verify_layout (dragging_display);
            dragging_display = null;
        }
    }

    // Determine the position in the overlay of a display widget based on its
    // virtual monitor geometry and any offsets when dragging.
    private bool get_child_position (Gtk.Widget widget, out Gdk.Rectangle allocation) {
        allocation = Gdk.Rectangle ();
        if ((current_width != (get_width () - (inactive_displays > 0 ? 96 : 0))) ||
            (current_height != get_height ())) {

            calculate_ratio ();
        }

        if (!(widget is DisplayWidget) || !((DisplayWidget)widget).virtual_monitor.is_active) {
            int n_inactive = widget.get_data<int> ("n-inactive");
            allocation.x = 0;
            allocation.width = 96;
            allocation.height = 96;
            allocation.y = (n_inactive - 1) * allocation.height;
            return true;
        }


        int x, y, width, height;
        var display_widget = (DisplayWidget) widget;
        display_widget.get_virtual_monitor_geometry (out x, out y, out width, out height);
        var x_start = (int) Math.round (x * current_ratio);
        var y_start = (int) Math.round (y * current_ratio);
        var x_end = (int) Math.round ((x + width) * current_ratio);
        var y_end = (int) Math.round ((y + height) * current_ratio);
        allocation.x = default_x_margin + x_start;
        allocation.y = default_y_margin + y_start;
        allocation.width = x_end - x_start;
        allocation.height = y_end - y_start;

        return true;
    }

    public void rescan_displays () {
        scanning = true;
        display_widgets.@foreach ((display_widget) => {
            overlay.remove_overlay (display_widget);
            display_widget.destroy ();
            display_widgets.remove (display_widget);
        });

        active_displays = 0;
        inactive_displays = 0;

        foreach (var virtual_monitor in monitor_manager.virtual_monitors) {
            add_output (virtual_monitor);
        }

        show_windows ();
        change_active_displays_sensitivity ();
        calculate_ratio ();
        scanning = false;
    }

    public void show_windows () {
        hide_windows ();

        if (monitor_manager.is_mirrored) {
            return;
        }

        foreach (unowned var widget in display_widgets) {
            if (widget.virtual_monitor.is_active) {
                var monitor_label = new MonitorLabel (
                    monitor_labels.length, widget.virtual_monitor.get_display_name (),
                    widget.bg_color, widget.text_color
                );
                monitor_label.present ();
                monitor_labels += monitor_label;
            }
        }
    }

    public void hide_windows () {
        foreach (var monitor_label in monitor_labels) {
            monitor_label.destroy ();
        }
        monitor_labels = {};
    }

    private void change_active_displays_sensitivity () {

    }

    private void check_configuration_change () {
        // check if valid (connected)
        int active_display_count = 0;
        int inactive_displays = 0;
        foreach (unowned var dw in display_widgets) {
            if (dw.virtual_monitor.is_active) {
                active_display_count++;
            } else {
                inactive_displays++;
            }
        }

        if (active_display_count == 1) { // always valid if only one display
            configuration_changed (true);
            return;
        }

        var result = true;
        foreach (unowned var dw in display_widgets) {
            dw.connected = false;
        }

        foreach (unowned var dw1 in display_widgets) {
            foreach (unowned var dw2 in display_widgets) {
                if (dw2 == dw1) {
                    continue;
                } else if (dw1.connected) {
                    break;
                }

                dw1.connected = is_connected (dw1, dw2);
                if (dw1.connected) {
                    dw2.connected = true;
                }
            }
        }

        foreach (unowned var dw in display_widgets) {
            if (!dw.connected && dw.virtual_monitor.is_active) {
                result = false;
                break;
            }
        }

        configuration_changed (result);
    }

    // Determine whether two displays adjoin but do not overlap
    private bool is_connected (DisplayWidget dw1, DisplayWidget dw2) {
        int x1, y1, width1, height1;
        dw1.get_virtual_monitor_geometry (out x1, out y1, out width1, out height1);
        int x2, y2, width2, height2;
        dw2.get_virtual_monitor_geometry (out x2, out y2, out width2, out height2);
        Gdk.Rectangle rect1 = {x1, y1, width1, height1};
        Gdk.Rectangle rect2 = {x2 - 1, y2 - 1, width2 + 2, height2 + 2};
        Gdk.Rectangle intersection;
        return rect1.intersect (rect2, out intersection) &&
               (intersection.width == 1 || intersection.height == 1);
    }

    // Calculate the required scaling required to fit the current monitor
    // configuration into the overlay
    private void calculate_ratio () {
        int added_width = 0;
        int added_height = 0;
        int max_width = int.MIN;
        int max_height = int.MIN;
        int min_x = int.MAX;
        int min_y = int.MAX;

        foreach (unowned var display_widget in display_widgets) {
            if (!display_widget.virtual_monitor.is_active) {
                continue;
            }

            int x, y, width, height;
            display_widget.get_virtual_monitor_geometry (out x, out y, out width, out height);

            added_width += width;
            added_height += height;
            max_width = int.max (max_width, x + width);
            max_height = int.max (max_height, y + height);
            min_x = int.min (min_x, x);
            min_y = int.min (min_y, y);
        }

        // Origin may not be at (0, 0) while a monitor is marked inactive but not yet applied
        max_width -= min_x;
        max_height -= min_y;

        current_width = get_width ();
        current_width -= inactive_displays > 0 ? 96 : 0;
        current_height = get_height ();
        current_ratio = double.min (
            (double) (current_width - 24) / (double) added_width,
            (double) (current_height - 24) / (double) added_height
        );


        default_x_margin = (int) (current_width - (max_width * current_ratio)) / 2;
        default_x_margin += inactive_displays > 0 ? 96 : 0; // Allow for width of inactive widgets
        default_x_margin -= (int) (min_x * current_ratio); // Allow for origin not being at 0, 0
        default_y_margin = (int) ((current_height - (max_height * current_ratio)) / 2);
        default_y_margin -= (int) (min_y * current_ratio); // Allow for origin not being at 0, 0
    }

    private void refresh_inactive_display_indexes () {
        inactive_displays = 0;

        foreach (unowned var display_widget in display_widgets) {
            if (!display_widget.virtual_monitor.is_active) {
                inactive_displays++;
                display_widget.set_data<int> ("n-inactive", inactive_displays);
            }
        }
    }

    private void add_output (Display.VirtualMonitor virtual_monitor) {
        current_width = 0;
        current_height = 0;

        var color_number = (display_widgets.length () - 1) % 7;
        var display_widget = new DisplayWidget (virtual_monitor, colors[color_number], text_colors[color_number]);
        display_widget.add_css_class ("color-%u".printf (color_number));

        overlay.add_overlay (display_widget);
        display_widgets.append (display_widget);

        if (virtual_monitor.is_active) {
            active_displays++;
        } else {
            inactive_displays++;
            display_widget.set_data<int> ("n-inactive", inactive_displays);
        }

        display_widget.set_as_primary.connect (() => set_as_primary (display_widget.virtual_monitor));

        display_widget.check_position.connect (() => {
            verify_layout (display_widget);
        });

        display_widget.configuration_changed.connect (check_configuration_change);

        display_widget.active_changed.connect (() => {
            if (virtual_monitor.is_active) {
                refresh_inactive_display_indexes ();
                display_widget.steal_data<int> ("n-inactive");
                active_displays++;
            } else {
                inactive_displays++;
                display_widget.set_data<int> ("n-inactive", inactive_displays);
                active_displays--;
            }

            monitor_manager.on_virtual_monitor_active_changed (display_widget.virtual_monitor);
            configuration_changed (true);
        });
    }

    private void set_as_primary (Display.VirtualMonitor new_primary) {
        foreach (unowned var display_widget in display_widgets) {
            if (!display_widget.virtual_monitor.is_active) {
                continue;
            }

            var virtual_monitor = display_widget.virtual_monitor;
            var is_primary = virtual_monitor == new_primary;
            display_widget.set_primary (is_primary);
            virtual_monitor.primary = is_primary;
        }

        foreach (var virtual_monitor in monitor_manager.virtual_monitors) {
            virtual_monitor.primary = virtual_monitor == new_primary;
        }

        check_configuration_change ();
    }

    private void verify_layout (DisplayWidget changed_widget) {
        var layout_items = new Gee.ArrayList<Display.MonitorLayoutItem> ();
        foreach (unowned var display_widget in display_widgets) {
            layout_items.add (display_widget);
        }

        var layout = new Display.MonitorLayout (layout_items);
        layout.verify_layout (changed_widget);
        calculate_ratio ();
        check_configuration_change ();
    }

}
