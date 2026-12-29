{
  description = "stget - a download-only Syncthing client";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/0bb8272318b4ca41bf0edc6224df3e3e3046b70d";

  outputs = { nixpkgs, ... }: {
    devShells = nixpkgs.lib.genAttrs [ "aarch64-darwin" "x86_64-linux" ] (system:
      let pkgs = nixpkgs.legacyPackages.${system};
      in {
        default = pkgs.mkShellNoCC {
          packages = with pkgs; [ coreutils curl gnumake gnutar gzip jq pkg-config ]
            ++ lib.optional stdenv.hostPlatform.isLinux stdenv.cc;
          shellHook = ''
            export SSL_CERT_FILE="${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
            export GEM_HOME="$PWD/.gem"
            export GEM_PATH="$GEM_HOME:$PWD/build/natalie/libexec/natalie/build/bundled-gems"
            export PATH="$PWD/build:$PWD/build/natalie/bin:$GEM_HOME/bin:$PATH"
          '' + pkgs.lib.optionalString pkgs.stdenv.hostPlatform.isDarwin ''
            # Let Apple's compiler target the host OS for the nightly libraries.
            unset MACOSX_DEPLOYMENT_TARGET
          '';
        };
      });
  };
}
