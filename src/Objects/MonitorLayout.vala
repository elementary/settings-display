/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 *
 * Production monitor-layout operations shared by the GTK overlay and
 * headless regression tests. The overlay supplies DisplayWidget adapters;
 * tests supply synthetic items through the same interface.
 */

public interface Display.MonitorLayoutItem : GLib.Object {
    public abstract bool is_active ();
    public abstract void get_virtual_monitor_geometry (out int x, out int y, out int width, out int height);
    public abstract void set_virtual_monitor_geometry (int x, int y, int width, int height);
    public abstract void move_by (int dx, int dy);
}

public class Display.MonitorLayout : GLib.Object {
    private const int MINIMUM_WIDGET_OFFSET = 50;
    private Gee.List<MonitorLayoutItem> items;

    public MonitorLayout (Gee.List<MonitorLayoutItem> items) {
        this.items = items;
    }

    public void verify_layout (MonitorLayoutItem changed_item) {
        uint iteration = 0;
        while (iteration < 10 &&
              (check_intersects (changed_item) || align_edges (changed_item))) {
            iteration++;
        }

        set_origin_zero ();
    }

    public bool align_edges (MonitorLayoutItem changed_item, bool moved = false, uint level = 0) {
        if (!changed_item.is_active ()) {
            return moved;
        }
        if (level > 10) {
            warning ("Depth of edges alignment recursion exceeds limit (10)");
            return moved;
        }

        int x, y, width, height;
        Gdk.Rectangle overlap;
        foreach (var other in items) {
            if (!other.is_active () || other == changed_item) {
                continue;
            }

            changed_item.get_virtual_monitor_geometry (out x, out y, out width, out height);
            Gdk.Rectangle source_rect = {x, y, width, height};
            int dx = 0, dy = 0;
            int other_x, other_y, other_width, other_height;
            other.get_virtual_monitor_geometry (out other_x, out other_y, out other_width, out other_height);

            int dx_left = x - other_x;
            int dx_right = (x + width) - (other_x + other_width);
            int dy_top = y - other_y;
            int dy_bottom = (y + height) - (other_y + other_height);

            Gdk.Rectangle rect_top = {other_x, other_y - other_height, other_width, height};
            Gdk.Rectangle rect_bottom = {other_x, other_y + other_height, other_width, height};
            Gdk.Rectangle rect_left = {other_x - width, other_y, width, other_height};
            Gdk.Rectangle rect_right = {other_x + other_width, other_y, width, other_height};
            if (source_rect.intersect (rect_top, out overlap)) {
                dy = other_y - (y + height);
                if (dx_left.abs () < MINIMUM_WIDGET_OFFSET) {
                    dx = -dx_left;
                } else if (dx_right.abs () < MINIMUM_WIDGET_OFFSET) {
                    dx = -dx_right;
                }
            } else if (source_rect.intersect (rect_bottom, out overlap)) {
                dy = other_y + other_height - y;
                if (dx_left.abs () < MINIMUM_WIDGET_OFFSET) {
                    dx = -dx_left;
                } else if (dx_right.abs () < MINIMUM_WIDGET_OFFSET) {
                    dx = -dx_right;
                }
            } else if (source_rect.intersect (rect_left, out overlap)) {
                dx = other_x - (x + width);
                if (dy_top.abs () < MINIMUM_WIDGET_OFFSET) {
                    dy = -dy_top;
                } else if (dy_bottom.abs () < MINIMUM_WIDGET_OFFSET) {
                    dy = -dy_bottom;
                }
            } else if (source_rect.intersect (rect_right, out overlap)) {
                dx = (other_x + other_width) - x;
                if (dy_top.abs () < MINIMUM_WIDGET_OFFSET) {
                    dy = -dy_top;
                } else if (dy_bottom.abs () < MINIMUM_WIDGET_OFFSET) {
                    dy = -dy_bottom;
                }
            }

            other.move_by (-dx, -dy);
            moved = moved || dx != 0 || dy != 0;
            if (dx != 0 || dy != 0) {
                align_edges (other, moved, ++level);
            }
        }

        return moved;
    }

    public void set_origin_zero () {
        int min_x = int.MAX;
        int min_y = int.MAX;

        foreach (var item in items) {
            if (!item.is_active ()) {
                continue;
            }
            int x, y, width, height;
            item.get_virtual_monitor_geometry (out x, out y, out width, out height);
            min_x = int.min (min_x, x);
            min_y = int.min (min_y, y);
        }

        if (min_x == 0 && min_y == 0) {
            return;
        }

        foreach (var item in items) {
            if (!item.is_active ()) {
                continue;
            }
            int x, y, width, height;
            item.get_virtual_monitor_geometry (out x, out y, out width, out height);
            item.set_virtual_monitor_geometry (x - min_x, y - min_y, width, height);
        }
    }

    public bool check_intersects (MonitorLayoutItem changed_item, bool moved = false, uint level = 0) {
        uint active_count = 0;
        foreach (var item in items) {
            if (item.is_active ()) {
                active_count++;
            }
        }
        if (active_count <= 1 || !changed_item.is_active ()) {
            return false;
        }
        if (level > 10) {
            warning ("Depth of intersection checks recursion exceeds limit (10)");
            return moved;
        }

        int x, y, width, height;
        changed_item.get_virtual_monitor_geometry (out x, out y, out width, out height);
        Gdk.Rectangle src_rect = {x, y, width, height};

        foreach (var other in items) {
            if (!other.is_active () || other == changed_item) {
                continue;
            }

            int distance_x = 0;
            int distance_y = 0;
            int other_x, other_y, other_width, other_height;
            other.get_virtual_monitor_geometry (out other_x, out other_y, out other_width, out other_height);
            Gdk.Rectangle overlap;
            Gdk.Rectangle other_rect = {other_x, other_y, other_width, other_height};
            if (src_rect.intersect (other_rect, out overlap)) {
                int dx_left = ((x + width) - other_x).abs ();
                int dx_right = ((other_x + other_width) - x).abs ();
                int dy_top = ((y + height) - other_y).abs ();
                int dy_bottom = ((other_y + other_height) - y).abs ();
                if (x < other_x) {
                    if (y < other_y) {
                        distance_x = overlap.width > overlap.height ? 0 : dx_left;
                        distance_y = overlap.width > overlap.height ? dy_top : 0;
                    } else {
                        distance_x = overlap.width > overlap.height ? 0 : dx_left;
                        distance_y = overlap.width > overlap.height ? -dy_bottom : 0;
                    }
                } else {
                    if (y < other_y) {
                        distance_x = overlap.width > overlap.height ? 0 : -dx_right;
                        distance_y = overlap.width > overlap.height ? dy_top : 0;
                    } else {
                        distance_x = overlap.width > overlap.height ? 0 : -dx_right;
                        distance_y = overlap.width > overlap.height ? -dy_bottom : 0;
                    }
                }

                other.move_by (distance_x, distance_y);
                check_intersects (other, moved, ++level);
            }
            moved = moved || distance_x != 0 || distance_y != 0;
        }

        return moved;
    }
}
