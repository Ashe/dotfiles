# Ladybird built from the source of the ladybird flake input, adapted from nixpkgs' package for Linux
{
  lib,
  stdenv,
  stdenvNoCC,
  src,
  fetchurl,
  fetchFromGitHub,
  pdfjs,
  chromium-hsts-preload-list,
  cmake,
  gitMinimal,
  ninja,
  pkg-config,
  curlFull,
  libavif,
  angle,
  brotli,
  cpptrace,
  dbus,
  glib,
  glslang,
  harfbuzz,
  libdrm,
  libGL,
  libjpeg_turbo,
  libpsl,
  libedit,
  libgbm,
  libpulseaudio,
  libva,
  libwebp,
  libyuv,
  mimalloc,
  openssl,
  perl,
  pipewire,
  python3,
  qt6Packages,
  wayland,
  wayland-scanner,
  wuffs,
  cargo,
  fast-float,
  ffmpeg,
  fontconfig,
  rustPlatform,
  rustc,
  simdutf,
  skia,
  sdl3,
  icu78,
  simdjson,
  sqlite,
  vulkan-headers,
  vulkan-loader,
  vulkan-memory-allocator,
  xcbutilwm,
  zlib,
  zmij,
}:

let
  # Ladybird pins LLVM libc to a commit in its vcpkg port, so read it from there to follow the input
  llvmLibcPort = "${src}/Meta/CMake/vcpkg/overlay-ports/llvm-libc";
  llvmLibcRev = (lib.importJSON "${llvmLibcPort}/vcpkg.json").version-string;
  llvmLibcSha512 =
    let
      matches = lib.filter (match: match != null) (
        map (builtins.match " *SHA512 ([0-9a-f]+)") (
          lib.splitString "\n" (builtins.readFile "${llvmLibcPort}/portfile.cmake")
        )
      );
    in
    if lib.length matches == 1 then
      lib.head (lib.head matches)
    else
      throw "ladybird: expected one SHA512 in ${llvmLibcPort}/portfile.cmake";

  # Header-only math functions of LLVM libc, installed like Ladybird's vcpkg port does
  llvm-libc-headers = stdenvNoCC.mkDerivation {
    pname = "llvm-libc-headers";
    version = "0-unstable-${llvmLibcRev}";
    src = fetchurl {
      url = "https://github.com/llvm/llvm-project/archive/${llvmLibcRev}.tar.gz";
      sha512 = llvmLibcSha512;
    };
    dontUnpack = true;
    installPhase = ''
      runHook preInstall
      tar -xzf $src "llvm-project-${llvmLibcRev}/libc"
      cd "llvm-project-${llvmLibcRev}/libc"
      find hdr include shared src/__support src/string/memory_utils -name '*.h' \
        -exec install -Dm644 {} "$out/include/llvm-libc/{}" \;
      install -Dm644 LICENSE.TXT $out/share/licenses/llvm-libc/LICENSE.TXT
      runHook postInstall
    '';
  };

  # Ladybird pins the Noto Emoji font it embeds, so read the revision and hashes from its CMake script
  notoEmojiScript = builtins.readFile "${src}/Meta/CMake/noto_emoji.cmake";
  notoEmojiRev =
    let
      matches = lib.filter (match: match != null) (
        map (builtins.match " *set\\(noto_emoji_revision \"([0-9a-f]+)\"\\)") (
          lib.splitString "\n" notoEmojiScript
        )
      );
    in
    if lib.length matches == 1 then
      lib.head (lib.head matches)
    else
      throw "ladybird: expected one noto_emoji_revision in noto_emoji.cmake";
  notoEmojiFile =
    file:
    let
      matches = lib.filter (match: match != null) (
        map (builtins.match ".*/${file}\" \"[^\"]*\" SHA256 \"([0-9a-f]+)\"\\).*") (
          lib.splitString "\n" notoEmojiScript
        )
      );
    in
    if lib.length matches == 1 then
      fetchurl {
        url = "https://raw.githubusercontent.com/googlefonts/noto-emoji/${notoEmojiRev}/fonts/${file}";
        sha256 = lib.head (lib.head matches);
      }
    else
      throw "ladybird: expected one SHA256 for ${file} in noto_emoji.cmake";

  date = src.lastModifiedDate;
in
stdenv.mkDerivation (finalAttrs: {
  pname = "ladybird";
  version = "0-unstable-${lib.substring 0 4 date}-${lib.substring 4 2 date}-${lib.substring 6 2 date}";

  inherit src;

  # Every crate comes from crates.io, so the lock file alone is enough and the input can move freely
  cargoDeps = rustPlatform.importCargoLock { lockFile = "${src}/Cargo.lock"; };

  postPatch = ''
    # New Rust releases can deprecate APIs used by this snapshot
    substituteInPlace Meta/CMake/rust_crate.cmake \
      --replace-fail 'set(RUSTC_TARGET_FLAGS -Dwarnings ' 'set(RUSTC_TARGET_FLAGS '

    # Upstream suffixes its reduced FFmpeg build to coexist with system FFmpeg
    substituteInPlace Meta/CMake/check_for_dependencies.cmake \
      --replace-fail libavcodec-ladybird libavcodec \
      --replace-fail libavutil-ladybird libavutil \
      --replace-fail libswresample-ladybird libswresample

    perl -0pi -e \
      's/find_package\(ICU 78\.[0-9]+ EXACT REQUIRED COMPONENTS data i18n uc\)/find_package(ICU ${icu78.version} EXACT REQUIRED COMPONENTS data i18n uc)/ or die "ICU dependency not found\n"' \
      Meta/CMake/check_for_dependencies.cmake

    # Non-release builds otherwise open a separate "developer" profile instead of the default one
    substituteInPlace Libraries/LibWebView/Profile.h \
      --replace-fail 'BROWSER_IS_RELEASE_BUILD ? "default"sv : "developer"sv' '"default"sv'

    # Upstream looks for dbus-1.pc beside libdbus, but Nix keeps it in the dev output
    # Waiting: 2027-02-01, then drop this if Ladybird finds dbus-1.pc by itself
    substituteInPlace Libraries/LibWebView/CMakeLists.txt \
      --replace-fail "\''${DBUS_LIBDIR}/pkgconfig" "${lib.getDev dbus}/lib/pkgconfig"

    # D-Bus needs an absolute path to activate the browser
    substituteInPlace Meta/CMake/freedesktop/org.ladybird.Ladybird.service \
      --replace-fail "Exec=ladybird" "Exec=$out/bin/ladybird"

    # Don't set absolute paths in RPATH
    substituteInPlace Meta/CMake/lagom_install_options.cmake \
      --replace-fail "\''${CMAKE_INSTALL_BINDIR}" "bin" \
      --replace-fail "\''${CMAKE_INSTALL_LIBDIR}" "lib"
  '';

  preConfigure = ''
    # HSTS preload data is a downloaded cache the build can't skip
    mkdir -p build/Caches/HSTSPreload
    cmakeFlagsArray+=("-DLADYBIRD_CACHE_DIR=$PWD/build/Caches")
    cp ${chromium-hsts-preload-list}/share/chromium-hsts-preload-list/transport_security_state_static.json build/Caches/HSTSPreload

    # The embedded emoji font is downloaded too unless it's already in the cache
    mkdir -p build/Caches/NotoEmoji/${notoEmojiRev}
    cp ${notoEmojiFile "Noto-COLRv1.ttf"} build/Caches/NotoEmoji/${notoEmojiRev}/Noto-COLRv1.ttf
    cp ${notoEmojiFile "LICENSE"} build/Caches/NotoEmoji/${notoEmojiRev}/LICENSE

    # The PDF viewer needs the same patch to PDF.js as the vcpkg build applies
    cp -r ${pdfjs}/share/pdf.js pdfjs
    chmod -R u+w pdfjs
    patch -d pdfjs -p1 < Meta/CMake/vcpkg/overlay-ports/pdfjs/0001-ladybird-embed.patch
    cmakeFlagsArray+=("-DPDFJS_DIR=$PWD/pdfjs")
  '';

  nativeBuildInputs = [
    brotli
    cargo
    cmake
    gitMinimal
    glslang
    ninja
    perl
    pkg-config
    python3
    rustPlatform.cargoSetupHook
    rustc
    qt6Packages.wrapQtAppsHook
    wayland-scanner
  ];

  buildInputs = [
    curlFull
    brotli
    cpptrace
    dbus
    fast-float
    ffmpeg
    fontconfig
    glib
    harfbuzz
    libavif
    angle
    libdrm
    libGL
    libjpeg_turbo
    libpsl
    libedit
    libpulseaudio.dev
    libva
    libwebp
    libyuv
    llvm-libc-headers
    # Same override as nixpkgs so the result comes from the binary cache
    (mimalloc.overrideAttrs {
      # Ladybird uses heap APIs removed in mimalloc 3
      version = "2.2.7";
      src = fetchFromGitHub {
        owner = "microsoft";
        repo = "mimalloc";
        tag = "v2.2.7";
        hash = "sha256-z9qMOTcGkURblZChXDGfQ58hrql52lG6EE1NQmxxuj0=";
      };
    })
    openssl
    pipewire
    qt6Packages.qtbase
    qt6Packages.qtpositioning
    qt6Packages.qtwayland
    sdl3
    simdutf
    # Same override as nixpkgs so the result comes from the binary cache
    (skia.overrideAttrs (prev: {
      # Ladybird also uses Skia's color management API directly
      gnFlags = prev.gnFlags ++ [
        "extra_cflags+=[\"-DSKCMS_DLL\"]"
      ];
      postInstall = prev.postInstall or "";
    }))
    wayland
    wuffs
    icu78
    simdjson
    sqlite
    vulkan-headers
    vulkan-loader
    vulkan-memory-allocator
    xcbutilwm
    zlib
    zmij
  ];

  cmakeFlags = [
    (lib.cmakeBool "LADYBIRD_ENABLE_LTO" false)
    # The recorded cargo builds run scripts through /usr/bin/env, which the sandbox lacks
    (lib.cmakeBool "LADYBIRD_CARGO_REPLAY" false)
    (lib.cmakeBool "ENABLE_NETWORK_DOWNLOADS" false)
    # Updates come from the flake input instead
    (lib.cmakeBool "LADYBIRD_ENABLE_UPDATE_CHECK" false)
    # Without this the default ICU from other dependencies gets picked up instead
    (lib.cmakeFeature "ICU_ROOT" (toString icu78.dev))
    # Upstream defaults to -Ctarget-cpu=native for Rust, which cc-wrapper can't strip
    (lib.cmakeBool "LADYBIRD_BASELINE_CPU_TARGET" true)
    (lib.cmakeFeature "CMAKE_INSTALL_LIBEXECDIR" "libexec")
  ];

  # libGL and fontconfig are used without being linked otherwise
  env.NIX_LDFLAGS = "-lGL -lfontconfig";

  # FFmpeg, libva and libgbm are loaded at runtime, so the fixup phase shrinks their directories out of RPATH
  postFixup = ''
    for file in $out/bin/* $out/libexec/* $out/lib/*.so*; do
      if [ -f "$file" ] && [ ! -L "$file" ] && isELF "$file"; then
        patchelf --add-rpath ${
          lib.makeLibraryPath [
            ffmpeg
            libva
            libgbm
          ]
        } "$file"
      fi
    done
  '';

  meta = {
    description = "Browser using the SerenityOS LibWeb engine with a Qt GUI";
    homepage = "https://ladybird.org";
    license = lib.licenses.bsd2;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    mainProgram = "ladybird";
  };
})
