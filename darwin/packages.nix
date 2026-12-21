{ pkgs, ... }:

# macOS-specific packages
{
  home.packages = with pkgs; [
    # Flutter development (macOS-specific)
    cocoapods

    # Installed by pacman on Linux
    rustup # Toolchains stay with rustup: projects pin them in rust-toolchain.toml
    just
    cargo-nextest
    sccache
    go
    nodejs
    uv
    typst
    stylua
    yt-dlp
    cloc
    duf
    imagemagick
    android-tools
    stripe-cli

    # Moyo's builds (~/Development/moyo). The Android SDK itself is in
    # ~/Android/Sdk, installed by its own sdkmanager.
    jdk21 # javac for the Android build; ~/Android/jdk below is its JAVA_HOME
    flock # the lock of Moyo's suites and package builds
    cargo-zigbuild # the static Linux programs of moyo-server
    coreutils-prefixed # gdf, gdu, gstat: GNU forms that some recipes need
    ffmpeg # T3 Code's device panel encodes the Android emulator's screen with libx264
    qemu # the Windows 11 ARM machine that builds Moyo's Windows app, with no window
    llvm # llvm-ar, which NSH needs beside clang to build Rust for the web
    openssl # OpenSSL 3 for Moyo's release-publish-test, which checks Ed25519 signatures; macOS ships LibreSSL
  ];

  # Moyo's justfile reads JAVA_HOME from ~/Android/jdk when it is not set.
  home.file."Android/jdk".source = pkgs.jdk21;
}
