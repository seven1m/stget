# stget

A download-only Ruby client for Syncthing's [Block Exchange Protocol](https://docs.syncthing.net/specs/bep-v1.html). It connects directly over TCP/TLS and verifies the remote certificate against the configured device ID. The remote machine runs Syncthing. Locally it uses Ruby with OpenSSL and standard libraries only.

```sh
stget folders
stget etbra-puoqt ls
stget hwvix-3ppnt ls 2026
stget hwvix-3ppnt get 2026 ./photos
stget etbra-puoqt get Documents/report.pdf .
stget id
```

Run `stget folders` to list IDs and labels the peer shares with this device without fetching file indexes.
Specify the Syncthing folder ID first for every share operation. Share each
folder with the same device ID. The destination directory is required and
created if missing. The example above copies the tree into `./photos/2026`.
**Existing files with different contents are replaced**, including local edits.
Unrelated files are retained. Each copy verifies existing blocks directly.
Only the remote index is cached per share. No copy history is saved.

## Index cache

Run `stget FOLDER_ID cache status` to see disk usage or
`stget FOLDER_ID cache clear` to reclaim that space. Both work offline.
Clearing affects only the selected share on the configured peer. The next
`ls` or `get` downloads its full index again. Copied files stay in place.

## Configuration

The profile is `~/.local/state/stget`, overridable with `STGET_HOME`. Protect its private key and metadata. For a new profile, run `./bin/stget id` to create a device identity. Add that ID on the remote peer and share a folder with it. Create `native.json` in the profile as follows, replacing the example values.

```json
{
  "host": "192.168.1.60",
  "port": 22000,
  "peer": "REMOTE-DEVICE-ID"
}
```

Use the folder ID, not the display label. Update host if the peer's address changes. Only direct TCP connections to one peer and regular files and directories are supported. No discovery, relay, encrypted shares, or symlink transfers. Set SYNC_TIMEOUT in seconds (default 1800) or SYNC_DEBUG=1 for troubleshooting.
