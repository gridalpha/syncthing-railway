# syncthing-railway

Deploys [Syncthing](https://syncthing.net) on [Railway](https://railway.com).

## Why this wrapper exists

Syncthing has **no environment variable for its GUI credentials**. The password is
stored as a bcrypt hash inside `config.xml` and can only be set through
`syncthing generate --gui-user/--gui-password`, which is a boot-time step the
published image does not perform. Since the GUI ships with authentication *off*,
deploying the stock image behind a public domain would publish an open admin panel.

`railway-entrypoint.sh` runs that step, then `exec`s the image's own entrypoint
unchanged. It also:

- points the GUI at `$PORT`, so Railway's health check and the GUI cannot disagree;
- chowns the Railway volume before Syncthing's first write;
- applies three first-boot defaults that only make sense here — UPnP off (no
  gateway to map), LAN discovery off (no LAN), usage reporting declined.

Everything after first boot is owned by the operator: the entrypoint re-applies the
password only when the Railway variable actually changes, so a password changed in
the GUI survives a redeploy.

## Variables

| Variable | Required | Notes |
|---|---|---|
| `SYNCTHING_GUI_USER` | no | GUI username. Defaults to `admin`. |
| `SYNCTHING_GUI_PASSWORD` | **yes** | GUI password. The container refuses to start without it. |
| `PORT` | no | GUI listen port. Defaults to the image's `8384`. |
| `STGUIAPIKEY` | no | Pins the REST API key so it is stable across deploys. |
| `STNOUPGRADE` | no | `1` disables Syncthing's self-upgrade; the image tag owns the version. |
| `STNOPORTPROBING` | no | `1` stops first-boot port probing picking a random sync port. |

## Volume

Mount one volume at `/var/syncthing`. It holds the config, the TLS keypair that
*is* the device identity, the index database, and the default `Sync` folder.

## Reaching it from other devices

Syncthing cannot announce a Railway TCP-proxy address to global discovery, so on
each of your own devices add this one as a remote device with an explicit address:

```
tcp://<RAILWAY_TCP_PROXY_DOMAIN>:<RAILWAY_TCP_PROXY_PORT>
```

Leaving the address as `dynamic` also works — the connection then goes through
Syncthing's public relay pool, which is slower but needs no TCP proxy at all.

## Licence

Syncthing is MPL-2.0. This wrapper adds no code of its own beyond the entrypoint.
