{
  description = "stget - a download-only Syncthing client";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/0bb8272318b4ca41bf0edc6224df3e3e3046b70d";

  outputs = { self, nixpkgs }:
    let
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
                (nixpkgs.lib.fileset.difference ./lib ./lib/test.rb)
              ];
            };
            buildInputs = [ pkgs.ruby_4_0 ];
            installPhase = ''
              mkdir -p "$out/bin" "$out/lib"
              cp lib/*.rb "$out/lib/"
              cp bin/stget "$out/bin/"
            '';
          };
        });

      devShells = eachSystem (system:
        let pkgs = nixpkgs.legacyPackages.${system};
        in {
          default = pkgs.mkShellNoCC {
            packages = [ pkgs.ruby_4_0 ];
            shellHook = ''
              unset GEM_PATH
              export PATH="$PWD/bin:$PATH"
            '';
          };
        });
    };
}
