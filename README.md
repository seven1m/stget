# stget

A download-only Ruby client for Syncthing's [Block Exchange Protocol](https://docs.syncthing.net/specs/bep-v1.html). It connects directly over TCP/TLS and verifies the remote certificate against the configured device ID. The remote machine runs Syncthing. Install the SQLite dependency with `bundle install` and run `bundle exec bin/stget`, or use the Nix environment.

## Setup

For a new profile, run `stget id` to create a device identity. Add that ID on the remote peer and share a folder with it. Use the remote machine's Syncthing ID from Actions → Show ID when adding it.

```sh
stget device add NAME HOST DEVICE-ID
```

The first device added becomes the default.

## Usage

```sh
stget folders                                           # list folders
stget ls etbra-puoqt                                    # list files in the folder
stget ls hwvix-3ppnt Documents                          # list files in the subfolder
stget get hwvix-3ppnt Documents/report.pdf ./Documents  # copy a file from the device to a local folder
stget get etbra-puoqt Documents ./Documents             # copy a folder from the device to a local folder
```

## Tab completion

Add the line for your shell to its startup file, using the full path to
`bin/stget` if it is outside your PATH.

```sh
# ~/.bashrc
eval "$(stget completion bash)"

# ~/.zshrc, after compinit
source <(stget completion zsh)
```
