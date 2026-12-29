# stget

A download-only Ruby client for Syncthing's [Block Exchange Protocol](https://docs.syncthing.net/specs/bep-v1.html). It connects directly over TCP/TLS and verifies the remote certificate against the configured device ID. The remote machine runs Syncthing. Install the SQLite dependency with `bundle install` and run `bundle exec bin/stget`, or use the Nix environment.

```sh
stget folders
stget ls etbra-puoqt
stget ls hwvix-3ppnt 2026
stget get hwvix-3ppnt 2026 ./photos
stget get etbra-puoqt Documents/report.pdf .
stget id
```

Run `stget folders` to list IDs and labels the peer shares with this device without fetching file indexes.
Use the folder ID after `ls`, `get`, `cache status` or `cache clear`. Share each
folder with the same device ID. The destination directory is required and
created if missing. The example above copies the tree into `./photos/2026`.
**Existing files with different contents are replaced**, including local edits.
Unrelated files are retained. Each copy verifies existing blocks directly.
Only the remote index is cached per share. No copy history is saved.

## Index cache

Each share has one SQLite database at `<device-id>/<folder-id>.sqlite3`
inside the profile. Listings
and completion query directory names and types directly. File metadata and
block hashes are compressed and read when copying. Each batch commits its
changes and sync checkpoint together. Older flat indexes can be discarded
after the first successful SQLite sync.

Run `stget cache status FOLDER_ID` to see disk usage or
`stget cache clear FOLDER_ID` to reclaim that space. Both work offline.
Clearing affects only the selected share on the configured peer. The next
`ls` or `get` downloads its full index again. Copied files stay in place.

## Configuration

Device settings live in `~/.config/stget/config.json`. Keys and indexes live in `~/.local/state/stget`. Setting `STGET_HOME` puts `config.json`, keys and indexes together in that directory. Protect its private key and metadata. For a new profile, run `./bin/stget id` to create a device identity. Add that ID on the remote peer and share a folder with it. Use the remote machine's Syncthing ID from Actions → Show ID when adding it.

```sh
stget device ls
stget device add backup 192.168.1.61 SECOND-DEVICE-ID
stget --device backup folders
stget device remove backup
```

The first device added becomes the default. Existing profiles use the name
`default` for the original peer. The optional final port defaults to 22000.
Removal deletes only the named connection from the local configuration.
Clear any unwanted indexes before removal. The default device is protected.

The equivalent `config.json` configuration looks like this.

```json
{
  "default_device": "dale",
  "devices": [
    {
      "name": "dale",
      "host": "192.168.1.60",
      "port": 22000,
      "peer": "REMOTE-DEVICE-ID"
    },
    {
      "name": "backup",
      "host": "192.168.1.61",
      "port": 22000,
      "peer": "SECOND-DEVICE-ID"
    }
  ]
}
```

Run `stget device default backup` to switch the default and `stget device list` to verify it.

Give each device a unique name. Set `default_device` to the name to use when
`--device` is omitted. Pair each with the same local `stget id`. Indexes are separate
for each device ID and folder ID.

```sh
stget folders
stget --device backup folders
stget --device backup ls hwvix-3ppnt
stget --device backup get hwvix-3ppnt 2026 ./photos
stget --device backup cache status hwvix-3ppnt
```

Use the folder ID, not the display label. Update host if the peer's address changes. Only direct TCP connections to one peer per invocation and regular files and directories are supported. No discovery, relay, encrypted shares, or symlink transfers. Set SYNC_TIMEOUT in seconds (default 1800) or SYNC_DEBUG=1 for troubleshooting.

## Tab completion

Add the line for your shell to its startup file, using the full path to
`bin/stget` if it is outside your PATH.

```sh
# ~/.bashrc
eval "$(stget completion bash)"

# ~/.zshrc, after compinit
source <(stget completion zsh)
```

Tab completes commands, device names, share IDs, remote paths and local
destination directories. Share IDs come from the selected peer. Run
`stget ls FOLDER_ID` once to populate the index for offline path completion.
