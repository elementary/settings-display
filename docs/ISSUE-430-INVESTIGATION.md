# Phase 1 — Issue #430 investigation

## Target

- Upstream issue: https://github.com/elementary/settings-display/issues/430
- Upstream PR under comparison: https://github.com/elementary/settings-display/pull/431
- Source snapshot: upstream `main`, tree `95cd5599427eac4d484ee40be4f46c0a0fe5016c`
- Snapshot imported into this repository: commit `7e90baccb8f9f8df8f3765fc0b957c00a4b8885e`

## Issue evidence

Issue #430 describes:
- Three-monitor arrangements that the UI rejects/resets despite being valid.
- A reproducible class of arrangements involving monitors aligned on the same Y coordinate.
- A segmentation fault while moving a display.
- A separate report of a larger session crash when displays overlap.

The reporter's crash trace includes this call sequence:

```text
g_hash_table_lookup
g_signal_emit_valist
g_signal_emit
g_object_notify_by_pspec
display_display_widget_move_y
```

This is direct evidence that the crash occurs while GObject property notification is being emitted during a Y-coordinate movement. It does not, by itself, establish why the notification path becomes invalid or prove that all reset/overlap symptoms share the same cause.

## Current source path

### `src/Objects/VirtualMonitor.vala`
- `x` and `y` are independent public GObject properties with setters.
- Assigning them independently can emit separate property notifications.

### `src/Widgets/DisplayWidget.vala`
Current upstream implementation:
- `set_virtual_monitor_geometry()` assigns X, Y, width, and height unconditionally.
- `move_x()` updates X and queues a resize.
- `move_y()` updates Y and queues a resize.
- There is no combined `move_by()` method in the current upstream snapshot.

### `src/Widgets/DisplaysOverlay.vala`
The current upstream implementation calls X and Y movement separately in:
- Drag updates (`on_drag_update`).
- Edge alignment (`align_edges`).
- Overlap correction (`check_intersects`).

`verify_layout()` repeatedly calls overlap correction and edge alignment, then normalizes the origin and recalculates the preview ratio. The alignment and overlap helpers also recurse into further layout operations. This means one logical two-dimensional move can produce multiple sequential property notifications while the layout is being recomputed.

## PR #431 comparison

PR #431 is still open and unmerged at the time of this investigation. Its proposed code changes:
1. Avoid redundant property assignments in `set_virtual_monitor_geometry()`.
2. Return early from `move_x()` / `move_y()` when the requested delta is zero.
3. Add `move_by(dx, dy)`, freeze notifications on the virtual monitor, apply both coordinate changes, thaw notifications, and queue one resize.
4. Replace paired X/Y movement calls with `move_by()` in drag, alignment, and overlap paths.

These changes directly address the notification pattern visible in the issue's crash trace. They are a strong candidate direction and should be evaluated carefully rather than duplicated blindly.

### PR #431 test limitation

The PR adds a headless test executable, but `tests/test_layout.vala` defines its own `TestVM` type and reimplements simplified geometry helpers. It does not instantiate the production `DisplayWidget` or execute the production `DisplaysOverlay` movement/notification path.

Therefore, those tests can validate their own geometry model, but they do not prove that:
- GObject notifications are safely batched in the actual app.
- The production drag/alignment/overlap path no longer re-enters unexpectedly.
- The exact issue #430 crash is fixed.

Maintainer review feedback on PR #431 also requested implementation clarity/style adjustments. The PR remains open, so its proposed solution is not yet accepted upstream.

## Working hypothesis — not yet confirmed

A plausible cause of the reported crash is re-entrant GObject notification while one logical X/Y movement is performed as two independent property updates. The production layout code can trigger repeated movement calls during recursive alignment and overlap correction. The issue's stack trace and PR #431's targeted changes support this hypothesis.

However, the separate layout-reset behavior and Mutter/Gala crash on overlapping monitors still need independent examination. We must not label the whole issue fixed merely by applying notification batching or by passing tests that only duplicate the geometry algorithm.

## Regression coverage required

Before calling the fix complete, coverage should include:

1. A production-path test for a combined X/Y move that confirms observers see a consistent final coordinate pair, not an intermediate half-updated state.
2. A production-path test for zero-delta movement, ensuring it does not emit unnecessary notifications or cause redundant layout work.
3. Three-display layouts with same-Y alignment and mixed dimensions.
4. The reported vertical-offset arrangement where the Samsung display's top is aligned with the leftmost monitor's top.
5. Overlap correction followed by layout verification, with bounded recursion and stable final geometry.
6. Origin normalization after moving displays into negative coordinates.

Where the GTK/compositor environment prevents a full UI test, isolate production geometry/movement logic into a testable unit and make the boundary explicit. Do not substitute a wholly separate test-only implementation.

## CI status

A dedicated workflow was added at `.github/workflows/issue-430-ci.yml`. It configures and builds the imported source and runs any Meson tests available.

Initial run:
- The latest baseline matrix run (commit `7a02af2`) completed: `unstable` and `development-target` passed build/tests; `stable` failed during compilation because `MonitorLabel.vala` calls `make_monitor_label`, which is unavailable in that stable image's Pantheon Wayland API.
- The stable-only failure is an environment/API compatibility issue in the imported baseline and is not evidence that the issue #430 change caused it.
- A new run for the fix branch has not yet appeared; no result for the new code is claimed.

The imported working copy excludes the upstream translation catalogs; `po/LINGUAS` and `po/extra/LINGUAS` are empty to avoid importing hundreds of unrelated translation files. This does not alter application source, but means this repository is a focused build/test working copy rather than a byte-for-byte mirror of the upstream repository.

## Phase 1 conclusion

The notification/re-entrancy hypothesis is strongly supported by the crash trace and the current movement call graph. PR #431 already proposes a focused mitigation, but its test suite does not exercise the production movement path. The next step is to inspect every production signal/notification connection and the full recursive geometry helpers, then design tests around the actual implementation before deciding whether to adapt PR #431's approach or make a narrower correction.


## Phase 2 — initial implementation (in progress)

Branch: `fix/issue-430-coalesced-monitor-movement`

Commit: `a3cf48029bb0ee8004109240ed3748f9084137a0` (implementation), followed by CI branch-filter commit `393abd603fd816ce6e80906e80fa8b332c1b7978`.

Changes made:
1. Added `DisplayWidget.move_by(dx, dy)`, which freezes notifications on the VirtualMonitor, applies both coordinate changes, thaws notifications, and queues one resize.
2. Replaced paired X/Y updates with `move_by()` in drag updates, edge alignment, and overlap correction.
3. Added a small GLib/GObject test executable covering the notification-batching contract and zero-delta behavior.
4. Enabled CI workflow push triggers for `fix/**` branches.

Test limitation: the new test uses a small test GObject with the same freeze/apply/thaw contract; it does not instantiate the production GTK DisplayWidget. It is a contract test, not proof that issue #430 is fixed. The next development step must improve coverage around production movement/layout behavior and validate the complete three-monitor scenarios.

Verification status: no CI run for this branch has been observed yet. No successful build/test claim is made for this implementation.


## Phase 2 — follow-up hardening

Commit: a6adbe3e447b1aa7415cfde780ceb561dad01c3e

- `set_virtual_monitor_geometry()` now assigns X/Y and dimensions only when values actually change, and queues a resize only when geometry changes.
- Legacy single-axis `move_x()` and `move_y()` now return immediately for zero deltas.
- These guards prevent redundant property notifications and layout work in the same monitor-geometry path addressed by issue #430.
- The dedicated CI run for the current implementation completed successfully on the `unstable` and `development-target` images, including the notification contract test (1/1). The `stable` image still fails at the pre-existing `MonitorLabel.make_monitor_label` API mismatch before tests can run.
- The notification test remains a contract test using a test GObject; production GTK widget and full three-monitor layout behavior still require stronger regression coverage.


## Phase 2 — production movement test

Commits: `7ba0626`, `259267b`, `a7f2ebf`, `1342435`

- Moved the batched X/Y notification operation onto the production `Display.VirtualMonitor` model. `DisplayWidget.move_by()` now delegates to that method and still queues one resize.
- Replaced the stand-in `TestMonitor` with tests that instantiate the actual production `Display.VirtualMonitor` class.
- The tests verify that observers of either coordinate see the final X/Y pair, zero movement emits no notifications, and a single-axis move only notifies the changed coordinate.
- The test target compiles the same production `VirtualMonitor.vala`, `Monitor.vala`, `MonitorMode.vala`, `MutterDisplayConfig.vala`, and `Utils.vala` sources used by the application.
- This is now production-model coverage for movement notifications. It still does not instantiate the GTK `DisplayWidget` or exercise the full `DisplaysOverlay` three-monitor geometry and recursive alignment paths.
- CI run `50446634143` was triggered for this test change; result pending at the time of this documentation update.


## Phase 3 — verification review (2026-12-19)

### Latest CI run

Run: https://github.com/digitalwork797/settings-display-issue-430/actions/runs/50447148725  
Tested commit: `003d37dbcfd0af86ce8fea144a3d558fd29c1db4`

- `unstable`: build passed; `issue-430-notify-batching` passed (1/1).
- `development-target`: build passed; `issue-430-notify-batching` passed (1/1).
- `stable`: build stopped before tests at the same unrelated baseline API error: `MonitorLabel.vala:70`, `make_monitor_label` does not exist in the stable image's `Display.MonitorLabel.on_realize` context.
- The earlier `libm` linker failure is resolved in both successful matrix jobs.

### Production layout-test feasibility review

The current notification test does instantiate the production `Display.VirtualMonitor`, so it is no longer a stand-in model test. However, it does not exercise `DisplayWidget` or `DisplaysOverlay`.

The production overlay is not currently straightforward to instantiate in a headless test:
- `DisplaysOverlay` constructs and uses `MonitorManager.get_default()` internally.
- The singleton's construction immediately connects to Mutter's session D-Bus and reads the live monitor configuration.
- The geometry operations (`verify_layout`, `align_edges`, `check_intersects`, and origin normalization) are private methods coupled to GTK display widgets.

Therefore, a copied test-only geometry algorithm would repeat the weakness identified in PR #431 and would not be accepted as production-path verification. The next test-enabling change should create a narrow seam around the production layout logic (or inject a monitor manager into the overlay) so the exact production algorithm can be exercised with three synthetic monitor geometries. That refactor must preserve the existing behavior and be followed by tests for same-Y arrangements, mixed dimensions/orientations, overlap correction, negative-coordinate origin normalization, and saved-layout restoration.

### Verification conclusion

The current branch has successful production-model notification tests on two CI images, but issue #430 is **not yet fully verified**. No claim is made that the reported three-monitor reset/crash or the overlapping-layout crash is fixed. The stable CI failure remains isolated to the imported baseline API mismatch.


## Phase 3 — production layout extraction and regression coverage

The layout operations used by the GTK overlay have been moved into
`Display.MonitorLayout`. `DisplayWidget` implements the narrow
`MonitorLayoutItem` interface, and `DisplaysOverlay.verify_layout()`
delegates to this production implementation. Headless tests use synthetic
items implementing the same interface, so they exercise the same
intersection, edge-alignment, and origin-normalization methods rather than
a copied test-only algorithm.

Added regression cases:
- Three monitors with different dimensions arranged horizontally on the same Y coordinate remain stable.
- Three-monitor geometry with negative X/Y coordinates is normalized to a zero origin while preserving relative offsets.

These tests do not simulate Mutter, real monitor hotplug, saved-layout persistence, or a live GTK drag session. Those scenarios remain integration/manual verification items. CI results are pending for this extraction.


## Additional layout regression tests

Added two tests against the extracted production `Display.MonitorLayout` implementation:

- `/issue-430/layout-overlap-correction`: starts two monitors with a 10-pixel overlap, runs the production intersection correction, and asserts the final rectangles do not intersect.
- `/issue-430/layout-edge-alignment`: starts adjacent monitors with a small horizontal and vertical offset, runs production edge alignment, and asserts their edges align without overlap.

Saved-layout restoration remains a separate boundary: `MonitorLayoutManager` reads persisted GSettings variants and applies the restored coordinates through the production `VirtualMonitor.set_position()` method. The batching behavior of that method is covered by the existing production-model test, but this headless test target does not currently create a real GSettings backend or exercise a persisted layout round-trip. We are not claiming that persistence round-trip has been integration-tested.

The new overlap and edge-alignment cases must pass on the supported CI images before this stage can be considered verified.


## Three-monitor GTK visual smoke test

The opt-in visual smoke test (`-Dvisual-smoke=true`) builds a small host around
the production source files and opens the real `Display.DisplaysView`. It does
not draw a substitute monitor diagram or use synthetic monitor objects.

In CI, the runner starts:
- A headless Mutter process exposing three virtual monitor outputs through
  `org.gnome.Mutter.DisplayConfig`.
- Xvfb as the GTK rendering/display target, so the test can capture a PNG
  without physical display hardware.
- The production `DisplaysView`, whose `MonitorManager` reads its monitor
  topology from Mutter over the session bus.

The host refuses to open the view unless Mutter reports exactly three virtual
monitors. The workflow captures the Xvfb root window and uploads the image and
Mutter log as the `issue-430-visual-smoke` artifact.

This is a GTK rendering smoke test using real production widgets and Mutter
monitor metadata. It is **not** a full hardware test: it does not validate
physical connectors, actual monitor modes, compositor-level drag behavior,
applying/persisting a configuration, or real-session stability. Those still
require testing on a real desktop with multiple displays.
