// Exercise the production Display.VirtualMonitor.move_by implementation.
void test_move_notifies_after_both_coordinates_change () {
    var monitor = new Display.VirtualMonitor () { x = 100, y = 200 };
    uint notifications = 0;
    bool observed_complete_position = true;

    monitor.notify["x"].connect (() => {
        notifications++;
        observed_complete_position &= monitor.x == 125 && monitor.y == 240;
    });
    monitor.notify["y"].connect (() => {
        notifications++;
        observed_complete_position &= monitor.x == 125 && monitor.y == 240;
    });

    monitor.move_by (25, 40);

    assert (monitor.x == 125);
    assert (monitor.y == 240);
    assert (notifications == 2);
    assert (observed_complete_position);
}

void test_set_position_notifies_after_both_coordinates_change () {
    var monitor = new Display.VirtualMonitor () { x = 30, y = 40 };
    uint notifications = 0;
    bool observed_complete_position = true;

    monitor.notify["x"].connect (() => {
        notifications++;
        observed_complete_position &= monitor.x == 80 && monitor.y == 95;
    });
    monitor.notify["y"].connect (() => {
        notifications++;
        observed_complete_position &= monitor.x == 80 && monitor.y == 95;
    });

    monitor.set_position (80, 95);

    assert (monitor.x == 80);
    assert (monitor.y == 95);
    assert (notifications == 2);
    assert (observed_complete_position);
}

void test_set_position_same_coordinates_does_not_notify () {
    var monitor = new Display.VirtualMonitor () { x = 30, y = 40 };
    uint notifications = 0;
    monitor.notify.connect (() => notifications++);

    monitor.set_position (30, 40);

    assert (monitor.x == 30);
    assert (monitor.y == 40);
    assert (notifications == 0);
}

void test_zero_delta_does_not_notify () {
    var monitor = new Display.VirtualMonitor () { x = 10, y = 20 };
    uint notifications = 0;
    monitor.notify.connect (() => notifications++);

    monitor.move_by (0, 0);

    assert (monitor.x == 10);
    assert (monitor.y == 20);
    assert (notifications == 0);
}

void test_single_axis_move_notifies_only_changed_coordinate () {
    var monitor = new Display.VirtualMonitor () { x = 10, y = 20 };
    uint x_notifications = 0;
    uint y_notifications = 0;

    monitor.notify["x"].connect (() => x_notifications++);
    monitor.notify["y"].connect (() => y_notifications++);

    monitor.move_by (5, 0);

    assert (monitor.x == 15);
    assert (monitor.y == 20);
    assert (x_notifications == 1);
    assert (y_notifications == 0);
}


private class TestLayoutItem : GLib.Object, Display.MonitorLayoutItem {
    public int x;
    public int y;
    public int width;
    public int height;
    public bool active = true;

    public TestLayoutItem (int x, int y, int width, int height) {
        this.x = x;
        this.y = y;
        this.width = width;
        this.height = height;
    }

    public bool is_active () {
        return active;
    }

    public void get_virtual_monitor_geometry (out int x, out int y, out int width, out int height) {
        x = this.x;
        y = this.y;
        width = this.width;
        height = this.height;
    }

    public void set_virtual_monitor_geometry (int x, int y, int width, int height) {
        this.x = x;
        this.y = y;
        this.width = width;
        this.height = height;
    }

    public void move_by (int dx, int dy) {
        this.x += dx;
        this.y += dy;
    }
}

void test_three_monitor_same_y_layout_is_stable () {
    var left = new TestLayoutItem (0, 0, 1920, 1080);
    var center = new TestLayoutItem (1920, 0, 2560, 1440);
    var right = new TestLayoutItem (4480, 0, 1080, 1920);
    var items = new Gee.ArrayList<Display.MonitorLayoutItem> ();
    items.add (left);
    items.add (center);
    items.add (right);

    var layout = new Display.MonitorLayout (items);
    layout.verify_layout (center);

    assert (left.x == 0 && left.y == 0);
    assert (center.x == 1920 && center.y == 0);
    assert (right.x == 4480 && right.y == 0);
}

void test_three_monitor_negative_origin_is_normalized () {
    var left = new TestLayoutItem (-1920, -200, 1920, 1080);
    var center = new TestLayoutItem (0, -200, 2560, 1440);
    var right = new TestLayoutItem (2560, 300, 1080, 1920);
    var items = new Gee.ArrayList<Display.MonitorLayoutItem> ();
    items.add (left);
    items.add (center);
    items.add (right);

    var layout = new Display.MonitorLayout (items);
    layout.set_origin_zero ();

    assert (left.x == 0 && left.y == 0);
    assert (center.x == 1920 && center.y == 0);
    assert (right.x == 4480 && right.y == 500);
}


void test_three_monitor_move_realigns_both_neighbors () {
    var left = new TestLayoutItem (0, 0, 100, 100);
    var center = new TestLayoutItem (100, 5, 100, 100);
    var right = new TestLayoutItem (200, 0, 100, 100);
    var items = new Gee.ArrayList<Display.MonitorLayoutItem> ();
    items.add (left);
    items.add (center);
    items.add (right);

    // Simulate dragging the middle display five logical pixels downward.
    var layout = new Display.MonitorLayout (items);
    layout.verify_layout (center);

    assert (left.x == 0 && left.y == 0);
    assert (center.x == 100 && center.y == 0);
    assert (right.x == 200 && right.y == 0);
    assert (left.x + 100 == center.x);
    assert (center.x + 100 == right.x);
}

void test_layout_overlap_is_corrected_without_intersection () {
    var left = new TestLayoutItem (0, 0, 100, 100);
    var right = new TestLayoutItem (90, 0, 100, 100);
    var items = new Gee.ArrayList<Display.MonitorLayoutItem> ();
    items.add (left);
    items.add (right);

    var layout = new Display.MonitorLayout (items);
    bool moved = layout.check_intersects (left);

    assert (moved);
    assert (right.x == 100);
    assert (right.y == 0);
    assert (!(left.x < right.x + right.width &&
              left.x + left.width > right.x &&
              left.y < right.y + right.height &&
              left.y + left.height > right.y));
}

void test_layout_edges_align_for_offset_monitors () {
    var left = new TestLayoutItem (0, 0, 100, 100);
    var right = new TestLayoutItem (110, 5, 100, 100);
    var items = new Gee.ArrayList<Display.MonitorLayoutItem> ();
    items.add (left);
    items.add (right);

    var layout = new Display.MonitorLayout (items);
    bool moved = layout.align_edges (left);

    assert (moved);
    assert (right.x == 100);
    assert (right.y == 0);
    assert (left.x + 100 == right.x);
}


int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/issue-430/move-notify-batch", test_move_notifies_after_both_coordinates_change);
    Test.add_func ("/issue-430/set-position-notify-batch", test_set_position_notifies_after_both_coordinates_change);
    Test.add_func ("/issue-430/set-position-no-op", test_set_position_same_coordinates_does_not_notify);
    Test.add_func ("/issue-430/zero-delta", test_zero_delta_does_not_notify);
    Test.add_func ("/issue-430/single-axis", test_single_axis_move_notifies_only_changed_coordinate);
    Test.add_func ("/issue-430/layout-three-monitor-same-y", test_three_monitor_same_y_layout_is_stable);
    Test.add_func ("/issue-430/layout-negative-origin", test_three_monitor_negative_origin_is_normalized);
    Test.add_func ("/issue-430/layout-three-monitor-move-realigns-neighbors", test_three_monitor_move_realigns_both_neighbors);
    Test.add_func ("/issue-430/layout-overlap-correction", test_layout_overlap_is_corrected_without_intersection);
    Test.add_func ("/issue-430/layout-edge-alignment", test_layout_edges_align_for_offset_monitors);
    return Test.run ();
}
