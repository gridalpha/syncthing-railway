#!/bin/sh
# Boot-time setup for Syncthing on Railway, then hand over to the image's own
# entrypoint unchanged. POSIX sh: the base image is Alpine and ships no bash.
set -eu

CONF_DIR="${STHOMEDIR:-/var/syncthing/config}"
DATA_ROOT="${HOME:-/var/syncthing}"
PUID="${PUID:-1000}"
PGID="${PGID:-1000}"

log() { echo "railway-entrypoint: $*"; }

# --- GUI listen address -----------------------------------------------------
# The image bakes STGUIADDRESS=0.0.0.0:8384. Railway's health check probes $PORT,
# so let PORT be authoritative and keep the two from ever disagreeing.
# Binding a non-loopback address also disables Syncthing's Host-header check,
# which would otherwise 403 every request arriving through Railway's edge.
if [ -n "${PORT:-}" ]; then
    STGUIADDRESS="0.0.0.0:${PORT}"
    export STGUIADDRESS
fi
log "GUI will listen on ${STGUIADDRESS:-<image default>}"

# --- volume ownership -------------------------------------------------------
# A fresh Railway volume mounts root-owned. Upstream's entrypoint chowns the mount
# root, but it runs after us, and `syncthing generate` below has to write as the
# unprivileged user or the config it creates is unreadable afterwards. Chown the
# two directories rather than recursing: everything under them is created by
# Syncthing itself as $PUID:$PGID, and a synced folder can hold a lot of files.
mkdir -p "$CONF_DIR"
chown "${PUID}:${PGID}" "$DATA_ROOT" "$CONF_DIR" 2>/dev/null \
    || log "WARNING: chown of $DATA_ROOT / $CONF_DIR failed; continuing"

# --- GUI credentials --------------------------------------------------------
GUI_USER="${SYNCTHING_GUI_USER:-admin}"
GUI_PASSWORD="${SYNCTHING_GUI_PASSWORD:-}"

if [ -z "$GUI_PASSWORD" ]; then
    log "FATAL: SYNCTHING_GUI_PASSWORD is empty."
    log "Syncthing's GUI has no authentication of its own, so starting now would"
    log "publish an unauthenticated admin panel. Set the variable and redeploy."
    exit 1
fi

# `generate` is idempotent for the keypair — it logs "Key exists; will not
# overwrite" — so the device ID survives every redeploy. It is *not* idempotent
# for the password: it compares the plaintext against the stored bcrypt hash,
# never matches, and rewrites it. Left unguarded that silently reverts a password
# the operator changed in the GUI on the next deploy, so only run it when the
# variable pair has actually changed since it was last applied.
STAMP="${CONF_DIR}/.railway-gui-credentials"
want="$(printf '%s\n%s' "$GUI_USER" "$GUI_PASSWORD" | sha256sum | cut -d' ' -f1)"
have="$(cat "$STAMP" 2>/dev/null || true)"

first_run=0
[ -f "${CONF_DIR}/config.xml" ] || first_run=1

if [ "$want" != "$have" ]; then
    log "applying GUI credentials for user '${GUI_USER}'"
    # Pass the password on stdin, not in argv, so it stays out of /proc/*/cmdline.
    printf '%s\n' "$GUI_PASSWORD" | su-exec "${PUID}:${PGID}" \
        env HOME="$DATA_ROOT" /bin/syncthing generate \
            --gui-user="$GUI_USER" --gui-password=-
    printf '%s' "$want" > "$STAMP"
    chown "${PUID}:${PGID}" "$STAMP"
    chmod 600 "$STAMP"
else
    log "GUI credentials unchanged; leaving config.xml alone"
fi

# --- first-boot defaults ----------------------------------------------------
# Applied once, on the boot that creates config.xml, so that anything the operator
# later changes in the GUI is never clobbered by a redeploy.
if [ "$first_run" = "1" ] && [ -f "${CONF_DIR}/config.xml" ]; then
    log "first boot: applying Railway-appropriate defaults"
    # natEnabled:          Railway has no UPnP/NAT-PMP gateway to map a port on.
    # localAnnounceEnabled: there is no LAN here to broadcast to.
    # urAccepted:          -1 declines anonymous usage reporting, which is both the
    #                      privacy-preserving default and what stops a modal
    #                      blocking the GUI on first load. Opt in from
    #                      Actions > Settings if you want to support the project.
    sed -i \
        -e 's|<natEnabled>[^<]*</natEnabled>|<natEnabled>false</natEnabled>|' \
        -e 's|<localAnnounceEnabled>[^<]*</localAnnounceEnabled>|<localAnnounceEnabled>false</localAnnounceEnabled>|' \
        -e 's|<urAccepted>[^<]*</urAccepted>|<urAccepted>-1</urAccepted>|' \
        "${CONF_DIR}/config.xml"
    # Echo what actually landed — a silently-missed sed is otherwise invisible.
    grep -oE '<(natEnabled|localAnnounceEnabled|urAccepted)>[^<]*</[a-zA-Z]+>' \
        "${CONF_DIR}/config.xml" | sed 's/^/railway-entrypoint:   /' || true
fi

log "handing over to the image entrypoint"
exec /bin/entrypoint.sh /bin/syncthing
