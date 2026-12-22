{ stdenv }:

# See main.m. Written in Objective-C, so that Nix builds it with its own
# compiler and SDK, without Xcode.
stdenv.mkDerivation {
  pname = "omniwm-companion";
  version = "1";
  src = ./main.m;
  dontUnpack = true;

  buildPhase = ''
    $CC -fobjc-arc -O2 -Wall -Wextra -Werror \
      -framework AppKit -framework QuartzCore -framework IOKit \
      $src -o omniwm-companion
  '';

  installPhase = ''
    install -Dm755 omniwm-companion $out/bin/omniwm-companion
  '';

  meta.mainProgram = "omniwm-companion";
}
