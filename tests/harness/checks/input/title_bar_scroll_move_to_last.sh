#!/usr/bin/env bash
# In scrolling layout, clicking a tiled window's minimize button or middle-clicking its title bar
# moves its column to the rightmost position on the workspace while keeping the scroll position
# and handing focus to the column that took its place.
set -euo pipefail
source "$UMBRIEL_HARNESS_LIB"

cat >> "$UMBRIEL_CONFIG" <<'EOF'
[animation]
enabled = false
[layout]
mode = "scrolling"
[layout.scrolling]
default_extent_fraction = 0.25
[appearance]
border_width = 0
outer_border_width = 0
corner_radius = 0
[appearance.shadow]
enabled = false
[appearance.title_bar]
mode = "on"
height = 28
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

ordered_titles() {
  "$UMBRIEL" windows --json | jq -r 'sort_by(.x) | map(.title) | join(",")'
}

focused_title() {
  "$UMBRIEL" windows --json | jq -r '.[] | select(.focused) | .title'
}

wait_state() {
  local expected_order=$1 expected_focus=$2 actual_order= actual_focus=
  for _ in $(seq 80); do
    actual_order=$(ordered_titles)
    actual_focus=$(focused_title)
    [[ $actual_order == "$expected_order" && $actual_focus == "$expected_focus" ]] && return 0
    sleep 0.05
  done
  echo "expected order=$expected_order focus=$expected_focus, got order=$actual_order focus=$actual_focus: $("$UMBRIEL" windows --json)"
  return 1
}

for title in win-a win-b win-c win-d; do
  env XDG_DECORATION=server "$UMBRIEL_FRACTIONAL_CLIENT" "$title" 300 300 \
    > "$UMBRIEL_RUNTIME_DIR/$title.log" 2>&1 &
done
wait_count 4
"$UMBRIEL" settle > /dev/null
wait_state "win-a,win-b,win-c,win-d" "win-d"

# Focus win-a so the viewport rests at the start, then verify win-b's minimize button moves it to the end
# while keeping win-a at the same x and focusing win-c.
win_a_id=$("$UMBRIEL" windows --json | jq -r '.[] | select(.title == "win-a") | .id')
"$UMBRIEL" msg window-focus "$win_a_id" > /dev/null
"$UMBRIEL" settle > /dev/null
initial_ax=$("$UMBRIEL" windows --json | jq -r '.[] | select(.title == "win-a") | .x')

read -r bx by bw < <("$UMBRIEL" windows --json | jq -r '.[] | select(.title == "win-b") | "\(.x) \(.y) \(.w)"')
"$UMBRIEL_POINTER_CLIENT" 1280 720 move "$((bx + bw - 58))" "$((by - 14))" click 272
wait_state "win-a,win-c,win-d,win-b" "win-c"
after_ax=$("$UMBRIEL" windows --json | jq -r '.[] | select(.title == "win-a") | .x')
[[ $after_ax == "$initial_ax" ]] || { echo "viewport scrolled: win-a x changed from $initial_ax to $after_ax"; exit 1; }

# Middle-click win-c's title bar (away from buttons) to move it to the rightmost position,
# keeping the viewport position and handing focus to win-d.
read -r cx cy < <("$UMBRIEL" windows --json | jq -r '.[] | select(.title == "win-c") | "\(.x) \(.y)"')
"$UMBRIEL_POINTER_CLIENT" 1280 720 move "$((cx + 40))" "$((cy - 14))" click 274
wait_state "win-a,win-d,win-b,win-c" "win-d"
after2_ax=$("$UMBRIEL" windows --json | jq -r '.[] | select(.title == "win-a") | .x')
[[ $after2_ax == "$initial_ax" ]] || { echo "viewport scrolled: win-a x changed from $initial_ax to $after2_ax"; exit 1; }

echo "scrolling minimize button and title bar middle-click moved columns to the end without scrolling"
