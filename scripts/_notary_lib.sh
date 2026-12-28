# shellcheck shell=bash
# Shared notarization helpers, sourced by notarize.sh and create-dmg.sh.
# Resolves notary credentials once, then notarizes+staples any artifact.
#
# Credential resolution (in priority order):
#   1. A stored notarytool keychain profile named by $NOTARY_PROFILE
#      (default "wheelcmd-notary"). Create once with:
#        xcrun notarytool store-credentials wheelcmd-notary \
#          --apple-id you@example.com --team-id FAW27YD6TQ --password <app-specific-pw>
#   2. APPLE_ID + APPLE_APP_PASSWORD + TEAM_ID environment variables.

NOTARY_PROFILE="${NOTARY_PROFILE:-wheelcmd-notary}"

# Populates NOTARY_ARGS (array) with the right auth flags, or exits with guidance.
resolve_notary_creds() {
    NOTARY_ARGS=()
    if xcrun notarytool history --keychain-profile "${NOTARY_PROFILE}" >/dev/null 2>&1; then
        NOTARY_ARGS=(--keychain-profile "${NOTARY_PROFILE}")
        echo "  Using stored notary profile '${NOTARY_PROFILE}'."
        return 0
    fi
    if [ -n "${APPLE_ID}" ] && [ -n "${APPLE_APP_PASSWORD}" ] && [ -n "${TEAM_ID}" ]; then
        NOTARY_ARGS=(--apple-id "${APPLE_ID}" --password "${APPLE_APP_PASSWORD}" --team-id "${TEAM_ID}")
        echo "  Using APPLE_ID / APPLE_APP_PASSWORD / TEAM_ID from environment."
        return 0
    fi
    echo "Error: no notary credentials found." >&2
    echo "Either store a profile once:" >&2
    echo "  xcrun notarytool store-credentials ${NOTARY_PROFILE} \\" >&2
    echo "    --apple-id you@example.com --team-id FAW27YD6TQ --password <app-specific-pw>" >&2
    echo "or export APPLE_ID / APPLE_APP_PASSWORD / TEAM_ID." >&2
    echo "(App-specific password: https://appleid.apple.com/account/manage → App-Specific Passwords)" >&2
    return 1
}

# notarize_artifact <path-to-.zip-or-.dmg>
# Submits once with --wait, then staples the ticket to the original artifact
# (for a .zip we staple the .app it wraps — pass the .app path as $2).
notarize_artifact() {
    local artifact="$1"
    local staple_target="${2:-$1}"

    echo "  Submitting ${artifact##*/} to Apple (this can take a few minutes)…"
    xcrun notarytool submit "${artifact}" "${NOTARY_ARGS[@]}" --wait

    echo "  Stapling ticket to ${staple_target##*/}…"
    xcrun stapler staple "${staple_target}"
    xcrun stapler validate "${staple_target}"
}
