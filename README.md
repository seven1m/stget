# stget

A download-only Ruby client for Syncthing's [Block Exchange Protocol](https://docs.syncthing.net/specs/bep-v1.html). It connects directly over TCP/TLS and verifies the remote certificate against the configured device ID. The remote machine runs Syncthing. Locally it uses Ruby with OpenSSL and standard libraries only.

```sh
stget ls                             # list the remote share
stget ls Pictures/2026               # list a remote directory
stget get Pictures/2026/2026-12-27   # download one subtree
stget id                             # display the local device ID
stget --help
```

## Configuration

The profile is `~/.local/state/stget`, overridable with `STGET_HOME`. Protect its private key and metadata. For a new profile, run `./bin/stget id` to create a device identity. Add that ID on the remote peer and share a folder with it. Create `native.json` in the profile as follows, replacing the example values.

```json
{
  "host": "192.168.1.60",
  "port": 22000,
  "peer": "REMOTE-DEVICE-ID",
  "folder": "REMOTE-FOLDER-ID",
  "root": "/home/tim/OneDrive"
}
```

Use the folder ID, not the display label. Update host if the peer's address changes. Only direct TCP connections to one peer and regular files and directories are supported. No discovery, relay, encrypted shares, or symlink transfers. Set SYNC_TIMEOUT in seconds (default 1800) or SYNC_DEBUG=1 for troubleshooting.
