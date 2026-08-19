# Syncthing on Railway.
#
# A thin wrapper over the official image. It exists for one reason: Syncthing has
# no environment variable for its GUI credentials. The password is stored as a
# bcrypt hash in config.xml and is only settable through
# `syncthing generate --gui-user/--gui-password`, which is a boot-time step the
# published image does not provide — and the GUI ships with no authentication at
# all, so a public deployment without that step is an open admin panel.
#
# Everything else is upstream's: the binary, its entrypoint, the privilege drop.
#
# Pinned to the 2.x line rather than `latest`. Syncthing owns an on-disk index
# database (SQLite since 2.0) and the 1.x -> 2.x migration was one-way, so a major
# bump landing unattended would migrate a running deployer's data irreversibly.
# Minor and patch releases still arrive on this tag.
FROM syncthing/syncthing:2

COPY railway-entrypoint.sh /usr/local/bin/railway-entrypoint.sh
RUN chmod 755 /usr/local/bin/railway-entrypoint.sh

# The base image declares no USER, so it starts as root and drops to $PUID:$PGID
# inside its own entrypoint. We need that root window first, to chown the Railway
# volume before anything writes to it.
USER root

ENTRYPOINT ["/usr/local/bin/railway-entrypoint.sh"]
