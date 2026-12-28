STEP_DESC="opencode"
STEP_RUN_AS=user
STEP_OPTIONAL=1
STEP_REQUIRES="packages"

opencode_defaults="$DD_INSTALL_DIR/steps/ai/opencode.json"
opencode_config="${XDG_CONFIG_HOME:-$HOME/.config}/opencode/opencode.json"

step_version() { opencode --version 2>/dev/null | head -n1 | awk '{print $NF}'; }

opencode_current() {
    local target="$OPENCODE_VERSION" installed
    has opencode || return 1
    installed="$(step_version)"
    if is_latest "$target"; then
        target="$(fetch https://opencode.ai/update/api/latest/cli/npm |
            jq -er '.version | strings | select(length > 0)')" || return 1
        [ "${installed#v}" = "${target#v}" ]
    else
        version_matches "$target" "$installed"
    fi
}

step_check() {
    [ -f "$opencode_config" ] &&
        jq -e --slurpfile defaults "$opencode_defaults" \
            '.model and contains({providers: $defaults[0].providers})' "$opencode_config" >/dev/null &&
        opencode_current
}

step_install() {
    local args=(--no-modify-path) tmp
    if [ "$DD_FORCE" = 1 ] || ! opencode_current; then
        is_latest "$OPENCODE_VERSION" || args+=(--version "$OPENCODE_VERSION")
        write_env opencode <<'EOT'
dd_path_prepend "$HOME/.opencode/bin"
EOT
        run_installer https://opencode.ai/install "${args[@]}"
    fi

    mkdir -p "$(dirname "$opencode_config")"
    if [ -f "$opencode_config" ]; then
        # Keep the user's model and unrelated settings. Refresh the two vLLM providers.
        tmp="$(mktemp "$opencode_config.XXXXXX")"
        if ! jq -es --slurpfile defaults "$opencode_defaults" '
            if length != 1 or (.[0] | type) != "object" then error("Expected one config object") end
            | $defaults[0] * .[0]
            | .providers *= $defaults[0].providers
        ' "$opencode_config" > "$tmp"; then
            rm -f "$tmp"
            die "Could not merge $opencode_config"
        fi
        mv "$tmp" "$opencode_config"
    else
        install -m 600 "$opencode_defaults" "$opencode_config"
    fi
}
