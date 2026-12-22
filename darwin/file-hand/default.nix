{ stdenv }:

# See main.m. Built as omniwm-companion is, without Xcode.
stdenv.mkDerivation {
  pname = "file-hand";
  version = "1";
  src = ./main.m;
  dontUnpack = true;

  buildPhase = ''
    $CC -fobjc-arc -O2 -Wall -Wextra -Werror -framework AppKit $src -o file-hand
  '';

  installPhase = ''
    install -Dm755 file-hand $out/bin/file-hand
  '';

  meta.mainProgram = "file-hand";
}
