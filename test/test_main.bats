#!/usr/bin/env bats
# Unit tests for main.sh. Run with: bats test/
# ImageMagick (magick/convert/identify) is always stubbed; tests only touch $BATS_TEST_TMPDIR.

bats_require_minimum_version 1.5.0

MAIN_SH="$BATS_TEST_DIRNAME/../main.sh"

setup() {
    TMP="$BATS_TEST_TMPDIR"
    STUB_LOG="$TMP/calls.log"
    : > "$STUB_LOG"
    export STUB_LOG

    # Executable stubs for subprocess runs of main.sh.
    STUB_BIN="$TMP/bin"
    mkdir -p "$STUB_BIN"
    cat > "$STUB_BIN/magick" <<'STUB'
#!/bin/bash
echo "magick $*" >> "$STUB_LOG"
if [ "$1" = "-list" ]; then echo "Font: Stub"; exit 0; fi
# Pretend to write the output file (always the last argument).
for last in "$@"; do :; done
touch "$last"
STUB
    cat > "$STUB_BIN/identify" <<'STUB'
#!/bin/bash
echo "identify $*" >> "$STUB_LOG"
echo 100
STUB
    cp "$STUB_BIN/magick" "$STUB_BIN/convert"
    chmod +x "$STUB_BIN"/*

    # Load the functions only; the guarded main() must not run.
    source "$MAIN_SH"
}

# refute_grep <pattern> <file>: fail if the fixed string appears in file.
# (A bare `! grep` does not fail a bats test unless it is the last command.)
refute_grep() {
    if grep -qF -- "$1" "$2"; then
        echo "unexpected '$1' in $2:" >&2
        cat "$2" >&2
        return 1
    fi
}

# ---------------------------------------------------------------------------
# Sourcing
# ---------------------------------------------------------------------------

@test "sourcing main.sh defines functions without running main" {
    run --separate-stderr bash -c 'source "$1"; type -t list_contains; echo "roots=${ICON_ROOTS[*]-unset}"' _ "$MAIN_SH"
    [ "$status" -eq 0 ]
    [ "${lines[0]}" = "function" ]
    [ "${lines[1]}" = "roots=unset" ]
    [ -z "$stderr" ]
}

# ---------------------------------------------------------------------------
# resolve_font
# ---------------------------------------------------------------------------

@test "resolve_font: keeps ImageMagick default font when fonts are listed" {
    IM_CMD=fake_im
    fake_im() { echo "fake_im $*" >> "$STUB_LOG"; echo "  Font: Arial"; }
    FONT_CANDIDATES=("$TMP/font.ttf")
    touch "$TMP/font.ttf"

    resolve_font > "$TMP/out"

    [ "$(cat "$STUB_LOG")" = "fake_im -list font" ]
    [ ${#FONT_ARGS[@]} -eq 0 ]
    [ ! -s "$TMP/out" ]
}

@test "resolve_font: picks the first existing candidate font file" {
    IM_CMD=fake_im
    fake_im() { echo "fake_im $*" >> "$STUB_LOG"; }
    FONT_CANDIDATES=("$TMP/missing.ttf" "$TMP/second.ttf" "$TMP/third.ttf")
    touch "$TMP/second.ttf" "$TMP/third.ttf"

    resolve_font > "$TMP/out"

    [ "$(cat "$STUB_LOG")" = "fake_im -list font" ]
    [ "${FONT_ARGS[*]}" = "-font $TMP/second.ttf" ]
    [ "$(cat "$TMP/out")" = "Using font: $TMP/second.ttf" ]
}

@test "resolve_font: warns and leaves FONT_ARGS empty when no candidate exists" {
    IM_CMD=fake_im
    fake_im() { :; }
    FONT_CANDIDATES=("$TMP/missing.ttf")

    resolve_font > "$TMP/out"

    [ ${#FONT_ARGS[@]} -eq 0 ]
    [ "$(cat "$TMP/out")" = "Warning: no usable font file found; relying on ImageMagick default font." ]
}

@test "resolve_font: empty candidate list falls back to default font" {
    IM_CMD=fake_im
    fake_im() { :; }
    FONT_CANDIDATES=()

    resolve_font > "$TMP/out"

    [ ${#FONT_ARGS[@]} -eq 0 ]
    grep -q "no usable font file found" "$TMP/out"
}

@test "resolve_font: fails with a message when IM_CMD is not set" {
    unset IM_CMD
    run --separate-stderr resolve_font
    [ "$status" -eq 1 ]
    [ "$stderr" = "ERROR: resolve_font: IM_CMD is not set; cannot query ImageMagick fonts." ]
}

# ---------------------------------------------------------------------------
# processAdaptiveForeground
# ---------------------------------------------------------------------------

stub_adaptive_toolchain() {
    IM_CMD=fake_im
    fake_im() { echo "fake_im $*" >> "$STUB_LOG"; }
    processIcon() { echo "processIcon $*" >> "$STUB_LOG"; }
    identify() {
        echo "identify $*" >> "$STUB_LOG"
        case "$2" in
            %w) echo "${STUB_WIDTH}" ;;
            %h) echo "${STUB_HEIGHT}" ;;
        esac
    }
}

@test "processAdaptiveForeground: crops the 66/108 safe zone, badges it and composites it back" {
    stub_adaptive_toolchain
    STUB_WIDTH=108 STUB_HEIGHT=216
    mkdir -p "$TMP/res/mipmap-hdpi"
    fg="$TMP/res/mipmap-hdpi/ic_fg.png"
    touch "$fg"
    safe="$TMP/res/mipmap-hdpi/ac_tmp_safe_zone.png"

    run processAdaptiveForeground "$fg"
    [ "$status" -eq 0 ]

    expected="identify -format %w $fg
identify -format %h $fg
fake_im $fg -crop 66x132+21+42 +repage $safe
processIcon $safe false
fake_im $fg $safe -geometry +21+42 -composite $fg"
    [ "$(cat "$STUB_LOG")" = "$expected" ]
}

@test "processAdaptiveForeground: fails with a message on empty input" {
    stub_adaptive_toolchain
    run --separate-stderr processAdaptiveForeground ""
    [ "$status" -eq 1 ]
    [ "$stderr" = "ERROR: processAdaptiveForeground: foreground file '' does not exist." ]
    [ ! -s "$STUB_LOG" ]
}

@test "processAdaptiveForeground: fails with a message when the file is missing" {
    stub_adaptive_toolchain
    run --separate-stderr processAdaptiveForeground "$TMP/nope.png"
    [ "$status" -eq 1 ]
    [ "$stderr" = "ERROR: processAdaptiveForeground: foreground file '$TMP/nope.png' does not exist." ]
    [ ! -s "$STUB_LOG" ]
}

@test "processAdaptiveForeground: fails without touching the image when dimensions are unreadable" {
    stub_adaptive_toolchain
    STUB_WIDTH="" STUB_HEIGHT="abc"
    touch "$TMP/fg.png"

    run --separate-stderr processAdaptiveForeground "$TMP/fg.png"
    [ "$status" -eq 1 ]
    [ "$stderr" = "ERROR: processAdaptiveForeground: could not read dimensions of '$TMP/fg.png' (width='', height='abc')." ]
    refute_grep "fake_im" "$STUB_LOG"
    refute_grep "processIcon" "$STUB_LOG"
}

# ---------------------------------------------------------------------------
# get_adaptive_layer_refs
# ---------------------------------------------------------------------------

@test "get_adaptive_layer_refs: reads foreground and background drawable refs" {
    cat > "$TMP/ic_launcher.xml" <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background
        android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
XML
    run get_adaptive_layer_refs "$TMP/ic_launcher.xml" foreground
    [ "$status" -eq 0 ]
    [ "$output" = "mipmap/ic_launcher_foreground" ]

    run get_adaptive_layer_refs "$TMP/ic_launcher.xml" background
    [ "$status" -eq 0 ]
    [ "$output" = "color/ic_launcher_background" ]
}

@test "get_adaptive_layer_refs: reads the attribute form android:<layer>=" {
    cat > "$TMP/ic_launcher.xml" <<'XML'
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android"
    android:foreground="@drawable/fg_attr" />
XML
    run get_adaptive_layer_refs "$TMP/ic_launcher.xml" foreground
    [ "$status" -eq 0 ]
    [ "$output" = "drawable/fg_attr" ]
}

@test "get_adaptive_layer_refs: prints nothing when the layer is absent" {
    echo '<adaptive-icon><background android:drawable="@color/bg"/></adaptive-icon>' > "$TMP/ic_launcher.xml"
    run get_adaptive_layer_refs "$TMP/ic_launcher.xml" foreground
    [ "$status" -eq 0 ]
    [ -z "$output" ]
}

@test "get_adaptive_layer_refs: fails with a message when the XML is missing" {
    run --separate-stderr get_adaptive_layer_refs "$TMP/missing.xml" foreground
    [ "$status" -eq 1 ]
    [ "$stderr" = "ERROR: get_adaptive_layer_refs: adaptive icon XML '$TMP/missing.xml' does not exist." ]
}

@test "get_adaptive_layer_refs: fails with a message on empty input" {
    run --separate-stderr get_adaptive_layer_refs "" foreground
    [ "$status" -eq 1 ]
    [ "$stderr" = "ERROR: get_adaptive_layer_refs: adaptive icon XML '' does not exist." ]

    touch "$TMP/ic_launcher.xml"
    run --separate-stderr get_adaptive_layer_refs "$TMP/ic_launcher.xml" ""
    [ "$status" -eq 1 ]
    [ "$stderr" = "ERROR: get_adaptive_layer_refs: no layer name given for '$TMP/ic_launcher.xml'." ]
}

# ---------------------------------------------------------------------------
# resolve_layer_rasters / resolve_layer_vectors
# ---------------------------------------------------------------------------

make_res_tree() {
    RES="$TMP/res"
    mkdir -p "$RES/mipmap-hdpi" "$RES/mipmap-xhdpi" "$RES/mipmap-anydpi-v26" "$RES/mipmap" "$RES/drawable"
    touch "$RES/mipmap-hdpi/ic_fg.png" \
          "$RES/mipmap-xhdpi/ic_fg.webp" \
          "$RES/mipmap/ic_fg.png" \
          "$RES/mipmap-anydpi-v26/ic_fg.png" \
          "$RES/mipmap-hdpi/other.png" \
          "$RES/drawable/ic_fg.png" \
          "$RES/drawable/ic_vec.xml" \
          "$RES/mipmap-anydpi-v26/ic_vec.xml" \
          "$RES/drawable/ic_vec.png.bak"
}

@test "resolve_layer_rasters: finds png/webp of the ref type across density buckets" {
    make_res_tree
    run resolve_layer_rasters "$RES" mipmap/ic_fg
    [ "$status" -eq 0 ]
    expected="$RES/mipmap-hdpi/ic_fg.png
$RES/mipmap-xhdpi/ic_fg.webp
$RES/mipmap/ic_fg.png"
    [ "$output" = "$expected" ]
}

@test "resolve_layer_rasters: prints nothing when no raster matches" {
    make_res_tree
    run resolve_layer_rasters "$RES" drawable/ic_vec
    [ "$status" -eq 0 ]
    [ -z "$output" ]
}

@test "resolve_layer_rasters: fails with a message when the res dir is missing" {
    run --separate-stderr resolve_layer_rasters "$TMP/nope" mipmap/ic_fg
    [ "$status" -eq 1 ]
    [ "$stderr" = "ERROR: resolve_layer_rasters: res directory '$TMP/nope' does not exist." ]
}

@test "resolve_layer_rasters: fails with a message on an empty or malformed ref" {
    make_res_tree
    run --separate-stderr resolve_layer_rasters "$RES" ""
    [ "$status" -eq 1 ]
    [ "$stderr" = "ERROR: resolve_layer_rasters: invalid drawable reference '' (expected <type>/<name>)." ]

    run --separate-stderr resolve_layer_rasters "$RES" ic_fg
    [ "$status" -eq 1 ]
    [ "$stderr" = "ERROR: resolve_layer_rasters: invalid drawable reference 'ic_fg' (expected <type>/<name>)." ]
}

@test "resolve_layer_vectors: finds vector XML of the ref type, skipping anydpi" {
    make_res_tree
    run resolve_layer_vectors "$RES" drawable/ic_vec
    [ "$status" -eq 0 ]
    [ "$output" = "$RES/drawable/ic_vec.xml" ]
}

@test "resolve_layer_vectors: prints nothing when no vector matches" {
    make_res_tree
    run resolve_layer_vectors "$RES" mipmap/ic_fg
    [ "$status" -eq 0 ]
    [ -z "$output" ]
}

@test "resolve_layer_vectors: fails with a message when the res dir is missing or empty" {
    run --separate-stderr resolve_layer_vectors "" drawable/ic_vec
    [ "$status" -eq 1 ]
    [ "$stderr" = "ERROR: resolve_layer_vectors: res directory '' does not exist." ]
}

@test "resolve_layer_vectors: fails with a message on a malformed ref" {
    make_res_tree
    run --separate-stderr resolve_layer_vectors "$RES" ic_vec
    [ "$status" -eq 1 ]
    [ "$stderr" = "ERROR: resolve_layer_vectors: invalid drawable reference 'ic_vec' (expected <type>/<name>)." ]
}

# ---------------------------------------------------------------------------
# list_contains
# ---------------------------------------------------------------------------

@test "list_contains: matches a whole line in a newline-separated list" {
    list="
/res/a.png
/res/b dir/c.png"
    run list_contains "$list" "/res/b dir/c.png"
    [ "$status" -eq 0 ]
}

@test "list_contains: does not match partial lines or absent items" {
    list="/res/a.png"
    run list_contains "$list" "/res/a"
    [ "$status" -eq 1 ]
    run list_contains "$list" "/res/z.png"
    [ "$status" -eq 1 ]
}

@test "list_contains: empty list contains nothing" {
    run list_contains "" "/res/a.png"
    [ "$status" -eq 1 ]
}

@test "list_contains: fails with a message when no item is given" {
    run --separate-stderr list_contains "/res/a.png" ""
    [ "$status" -eq 2 ]
    [ "$stderr" = "ERROR: list_contains: no item given to look up." ]
}

# ---------------------------------------------------------------------------
# Environment variables (main.sh run as a subprocess, toolchain stubbed)
# ---------------------------------------------------------------------------

# run_main [VAR=value ...] [-u VAR ...]: run main.sh in a clean env with one icon to badge.
run_main() {
    local repo="$TMP/repo" unset_args=() set_args=()
    mkdir -p "$repo/icons"
    touch "$repo/icons/icon.png"
    local env_vars=("AC_REPOSITORY_DIR=$repo" "AC_ICONS_PATH=icons")
    while [ $# -gt 0 ]; do
        case "$1" in
            -u) unset_args+=("$2"); shift 2 ;;
            *) set_args+=("$1"); shift ;;
        esac
    done
    local final=() kv skip u
    for kv in "${env_vars[@]}"; do
        skip=
        for u in ${unset_args[@]+"${unset_args[@]}"}; do
            [ "${kv%%=*}" = "$u" ] && skip=1
        done
        [ -z "$skip" ] && final+=("$kv")
    done
    run --separate-stderr env -i PATH="$STUB_BIN:/usr/bin:/bin" STUB_LOG="$STUB_LOG" \
        ${final[@]+"${final[@]}"} ${set_args[@]+"${set_args[@]}"} bash "$MAIN_SH"
}

assert_required_env_error() {
    [ "$status" -eq 1 ]
    [ "$stderr" = "ERROR: Required environment variable '$1' is missing or empty." ]
    # Validation must fail before any ImageMagick call.
    [ ! -s "$STUB_LOG" ]
}

@test "env: baseline run with only required vars succeeds" {
    run_main
    [ "$status" -eq 0 ]
    [[ "$output" == *"Done. Badged 1 icon file(s)."* ]]
}

@test "env: AC_REPOSITORY_DIR missing" {
    run_main -u AC_REPOSITORY_DIR
    assert_required_env_error AC_REPOSITORY_DIR
}

@test "env: AC_REPOSITORY_DIR empty" {
    run_main AC_REPOSITORY_DIR=
    assert_required_env_error AC_REPOSITORY_DIR
}

@test "env: AC_ICONS_PATH missing" {
    run_main -u AC_ICONS_PATH
    assert_required_env_error AC_ICONS_PATH
}

@test "env: AC_ICONS_PATH empty" {
    run_main AC_ICONS_PATH=
    assert_required_env_error AC_ICONS_PATH
}

# Optional inputs (isRequired: false in component.yaml) must fall back to their
# documented default when missing or empty, not fail the step.

@test "env: AC_BADGE_TEXT missing or empty defaults to Beta" {
    for args in "" "AC_BADGE_TEXT="; do
        : > "$STUB_LOG"
        run_main $args
        [ "$status" -eq 0 ]
        [[ "$output" == *"AC_BADGE_TEXT: Beta"* ]]
        grep -q -- "label:Beta ac_tmp_badge_txt.png" "$STUB_LOG"
    done
}

@test "env: AC_BADGE_VERSION missing or empty defaults to 1.0" {
    for args in "" "AC_BADGE_VERSION="; do
        : > "$STUB_LOG"
        run_main $args
        [ "$status" -eq 0 ]
        [[ "$output" == *"AC_BADGE_VERSION: 1.0"* ]]
        grep -q -- "caption:1.0 ac_tmp_labels.png" "$STUB_LOG"
    done
}

@test "env: AC_BADGE_BGCOLOR missing or empty defaults to orange" {
    for args in "" "AC_BADGE_BGCOLOR="; do
        : > "$STUB_LOG"
        run_main $args
        [ "$status" -eq 0 ]
        [[ "$output" == *"AC_BADGE_BGCOLOR: orange"* ]]
        grep -q -- "xc:orange ac_tmp_badge_bg.png" "$STUB_LOG"
    done
}

@test "env: AC_BADGE_TEXTCOLOR missing or empty defaults to white" {
    for args in "" "AC_BADGE_TEXTCOLOR="; do
        : > "$STUB_LOG"
        run_main $args
        [ "$status" -eq 0 ]
        [[ "$output" == *"AC_BADGE_TEXTCOLOR: white"* ]]
        grep -q -- "-fill white -size" "$STUB_LOG"
    done
}

@test "env: AC_BADGE_CORNER_SHIFT missing or empty defaults to 5" {
    for args in "" "AC_BADGE_CORNER_SHIFT="; do
        : > "$STUB_LOG"
        run_main $args
        [ "$status" -eq 0 ]
        [[ "$output" == *"AC_BADGE_CORNER_SHIFT: 5"* ]]
        # identify stub reports 100px, so a 5% shift is 5px.
        grep -q -- "-geometry -5-5 -composite" "$STUB_LOG"
    done
}

@test "env: AC_BADGE_FORCE_LEGACY missing or empty defaults to true" {
    for args in "" "AC_BADGE_FORCE_LEGACY="; do
        run_main $args
        [ "$status" -eq 0 ]
        [[ "$output" == *"AC_BADGE_FORCE_LEGACY: true"* ]]
    done
}

# AC_TMP_* are internal temp-file names, not inputs: missing, empty or set in the
# environment, the built-in names are always used.

@test "env: AC_TMP_ALPHA missing, empty or set uses the built-in temp name" {
    for args in "" "AC_TMP_ALPHA=" "AC_TMP_ALPHA=/elsewhere/x.png"; do
        : > "$STUB_LOG"
        run_main $args
        [ "$status" -eq 0 ]
        grep -q -- "-alpha extract ac_tmp_alpha.png" "$STUB_LOG"
        refute_grep "/elsewhere" "$STUB_LOG"
    done
}

@test "env: AC_TMP_BLURRED missing, empty or set uses the built-in temp name" {
    for args in "" "AC_TMP_BLURRED=" "AC_TMP_BLURRED=/elsewhere/x.png"; do
        : > "$STUB_LOG"
        run_main $args
        [ "$status" -eq 0 ]
        grep -q -- "-blur 10x8 ac_tmp_blurred.png" "$STUB_LOG"
        refute_grep "/elsewhere" "$STUB_LOG"
    done
}
