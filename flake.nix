{
  description = "stget - a download-only Syncthing client";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/0bb8272318b4ca41bf0edc6224df3e3e3046b70d";

  outputs = { self, nixpkgs }:
    let
      ruby = pkgs: pkgs.ruby_4_0.withPackages (gems: [ gems.sqlite3 ]);
      eachSystem = nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
    in {
      packages = eachSystem (system:
        let pkgs = nixpkgs.legacyPackages.${system};
        in {
          default = pkgs.stdenvNoCC.mkDerivation {
            name = "stget";
            src = nixpkgs.lib.fileset.toSource {
              root = ./.;
              fileset = nixpkgs.lib.fileset.unions [
                ./bin/stget
                ./completions
                (nixpkgs.lib.fileset.difference ./lib ./lib/test.rb)
              ];
            };
            buildInputs = [ (ruby pkgs) ];
            installPhase = ''
              mkdir -p "$out/bin" "$out/lib"
              cp -r completions "$out/"
              cp lib/*.rb "$out/lib/"
              cp bin/stget "$out/bin/"
              substituteInPlace "$out/bin/stget" --replace-fail "#!/usr/bin/env ruby" "#!${ruby pkgs}/bin/ruby"
            '';
          };
        });

      devShells = eachSystem (system:
        let pkgs = nixpkgs.legacyPackages.${system};
        in {
          default = pkgs.mkShellNoCC {
            packages = [ (ruby pkgs) pkgs.pkg-config ];
            shellHook = ''
              unset GEM_PATH
              export PATH="$PWD/bin:$PATH"
            '';
          };
        });
    };
}
