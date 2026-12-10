#!/usr/bin/env bash
# Scrolling the wheel in an enabled hot edge runs its configured wheel action, ignores events outside the edge band,
# and is suppressed while a fullscreen window holds focus on that output (matching hot_corners).
set -euo pipefail
source "$UMBRIEL_HARNESS_LIB"

cat >> "$UMBRIEL_CONFIG" <<'EOF'
[animation]
enabled = false
[layout]
mode = "scrolling"
[layout.scrolling]
default_extent_fraction = 0.25
[appearance.title_bar]
mode = "off"
[input.focus]
follows_mouse = "off"
[hot_edges.top]
enabled = true
size = 8
wheel_up = "window-focus-left"
wheel_down = "window-focus-right"
[hot_edges.left]
enabled = true
size = 8
wheel_up = "window-focus-left"
wheel_down = "window-focus-right"
EOF
"$UMBRIEL" msg config-reload > /dev/null

wait_count() {
  for _ in $(seq 80); do
    [[ $("$UMBRIEL" windows --json | jq length) == "$1" ]] && return 0
    sleep 0.05
  done
  echo "expected $1 windows: $("$UMBRIEL" windows --json)"
  return 1
}

focused_title() {
  "$UMBRIEL" windows --json | jq -r '.[] | select(.focused) | .title'
}

wait_focus() {
  local expected=$1 actual=
  for _ in $(seq 80); do
    actual=$(focused_title)
    [[ $actual == "$expected" ]] && return 0
    sleep 0.05
  done
  echo "expected focus=$expected, got focus=$actual: $("$UMBRIEL" windows --json)"
  return 1
}

# Launch CSD windows (no SSD title bar) to verify hot edges work independently of window decorations.
count=0
for title in win-a win-b win-c; do
  "$UMBRIEL_FRACTIONAL_CLIENT" "$title" 300 300 \
    > "$UMBRIEL_RUNTIME_DIR/$title.log" 2>&1 &
  count=$((count + 1))
  wait_count "$count"
done
"$UMBRIEL" settle > /dev/null
wait_focus "win-c"

# Wheel up inside the top 8px edge focuses left (win-b -> win-a).
"$UMBRIEL_POINTER_CLIENT" 1280 720 move 640 2 notch -1
wait_focus "win-b"
"$UMBRIEL_POINTER_CLIENT" 1280 720 move 640 7 notch -1
wait_focus "win-a"

# Wheel down inside the top 8px edge focuses right (win-b -> win-c).
"$UMBRIEL_POINTER_CLIENT" 1280 720 move 640 0 notch 1
wait_focus "win-b"
"$UMBRIEL_POINTER_CLIENT" 1280 720 move 640 4 notch 1
wait_focus "win-c"

# Outside the top 8px edge, wheel events do not trigger the edge action.
"$UMBRIEL_POINTER_CLIENT" 1280 720 move 640 20 notch -1
"$UMBRIEL" settle > /dev/null
wait_focus "win-c"

# From a focused floating window, the wheel steps from the most recently focused tiled window (win-c -> win-b).
"$UMBRIEL_FRACTIONAL_CLIENT" win-float 200 200 > "$UMBRIEL_RUNTIME_DIR/win-float.log" 2>&1 &
float_pid=$!
wait_count 4
wait_focus "win-float"
"$UMBRIEL" msg window-toggle-floating > /dev/null
"$UMBRIEL" settle > /dev/null
[[ $("$UMBRIEL" windows --json | jq -r '.[] | select(.title == "win-float") | .floating') == "true" ]]
"$UMBRIEL_POINTER_CLIENT" 1280 720 move 640 2 notch -1
wait_focus "win-b"
"$UMBRIEL_POINTER_CLIENT" 1280 720 move 640 2 notch 1
wait_focus "win-c"
kill "$float_pid"
wait_count 3
"$UMBRIEL" settle > /dev/null
wait_focus "win-c"

# A focused fullscreen window suppresses hot edge wheel actions by default, matching hot_corners.
"$UMBRIEL" msg window-toggle-fullscreen > /dev/null
"$UMBRIEL" settle > /dev/null
"$UMBRIEL_POINTER_CLIENT" 1280 720 move 640 2 notch -1
"$UMBRIEL" settle > /dev/null
wait_focus "win-c"

# Matching allow_hot_edges_in_fullscreen = ["left"] keeps top suppressed while enabling the left edge.
cat >> "$UMBRIEL_CONFIG" <<'EOF'
[[window_rule]]
match.title = "^win-c$"
allow_hot_edges_in_fullscreen = ["left"]
EOF
"$UMBRIEL" msg config-reload > /dev/null
"$UMBRIEL" settle > /dev/null
"$UMBRIEL_POINTER_CLIENT" 1280 720 move 640 2 notch -1
"$UMBRIEL" settle > /dev/null
wait_focus "win-c"

"$UMBRIEL_POINTER_CLIENT" 1280 720 move 2 360 notch -1
wait_focus "win-b"

# Switch back to fullscreen win-c and verify ["top", "left"] allows the top edge too.
"$UMBRIEL_POINTER_CLIENT" 1280 720 move 640 2 notch 1
wait_focus "win-c"
cat >> "$UMBRIEL_CONFIG" <<'EOF'
[[window_rule]]
match.title = "^win-c$"
allow_hot_edges_in_fullscreen = ["top", "left"]
EOF
"$UMBRIEL" msg config-reload > /dev/null
"$UMBRIEL" settle > /dev/null
"$UMBRIEL_POINTER_CLIENT" 1280 720 move 640 2 notch -1
wait_focus "win-b"

echo "hot edge wheel actions switched focus, stepped from the tiled focus under a floating window, ignored outside edge band, and respected per-edge fullscreen rule"
