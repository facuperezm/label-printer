#!/bin/bash
set -euo pipefail
umask 022

usage() {
    cat <<'EOF'
Uso: ./scripts/build-app.sh [release|debug] [opciones]
  --arch native|universal|arm64|x86_64   Por defecto, native.
  --output-dir DIR                       Carpeta de la app (dist).
  --scratch-path DIR                     Caché de SwiftPM (.build/build-app).
  --help                                 Mostrá esta ayuda.
SIGN_IDENTITY selecciona una identidad Developer ID Application del llavero.
Sin esa variable se firma ad hoc. La configuración predeterminada es release.
EOF
}

fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }

root="$(cd "$(dirname "$0")/.." && pwd -P)"
configuration=release
architecture=native
output="$root/dist"
scratch="$root/.build/build-app"
case "${1:-}" in
    release|debug) configuration="$1"; shift ;;
esac
while (( $# )); do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        --arch|--output-dir|--scratch-path)
            [[ -n "${2:-}" && "$2" != -* ]] || fail "Falta un valor para $1."
            case "$1" in
                --arch) architecture="$2" ;;
                --output-dir) output="$2" ;;
                --scratch-path) scratch="$2" ;;
            esac
            shift 2 ;;
        *) usage >&2; exit 2 ;;
    esac
done
[[ "$(uname -s)" == Darwin ]] || fail "Necesitás macOS y Swift 6."
[[ "$architecture" != native ]] || architecture="$(uname -m)"
case "$architecture" in
    arm64|x86_64) targets=("$architecture") ;;
    universal) targets=(arm64 x86_64) ;;
    *) fail "Arquitectura no admitida. Usá native, universal, arm64 o x86_64." ;;
esac

mkdir -p "$output" "$scratch"
output="$(cd "$output" && pwd -P)"
scratch="$(cd "$scratch" && pwd -P)"
cd "$root"
destination="$output/Label Studio.app"
work="$(mktemp -d "$output/.label-build.XXXXXXXX")"
cleanup() {
    if [[ -d "$work/previous.app" && ! -e "$destination" ]]; then
        mv "$work/previous.app" "$destination" || return 1
    fi
    rm -rf "$work"
}
trap cleanup EXIT

app="$work/Label Studio.app"
contents="$app/Contents"
executable="$contents/MacOS/LabelStudio"
mkdir -p "$contents/MacOS" "$contents/Resources"
plutil -lint -s App/Info.plist
install -m 644 App/Info.plist "$contents/Info.plist"
plutil -insert LabelStudioBuildConfiguration -string "$configuration" "$contents/Info.plist"
minimum="$(plutil -extract LSMinimumSystemVersion raw "$contents/Info.plist")"
[[ "$minimum" =~ ^[0-9]+\.[0-9]+$ ]] || fail "Revisá LSMinimumSystemVersion."
if [[ ! -s .build/AppIcon.icns || assets/AppIcon.svg -nt .build/AppIcon.icns ||
      assets/brand/AppIcon16.svg -nt .build/AppIcon.icns || scripts/build-icon.sh -nt .build/AppIcon.icns ]]; then
    ./scripts/build-icon.sh >&2
fi
install -m 644 .build/AppIcon.icns "$contents/Resources/AppIcon.icns"
if [[ -f LICENSE && ! -L LICENSE ]]; then
    install -m 644 LICENSE "$contents/Resources/LICENSE.txt"
fi

# SwiftPM puede elegir distintas carpetas de productos según la versión de Xcode.
slices=()
for target in "${targets[@]}"; do
    options=(--configuration "$configuration" --product LabelStudio
        --disable-netrc --disable-keychain --scratch-path "$scratch/$target"
        --triple "$target-apple-macosx$minimum")
    printf 'Compilando Label Studio (%s, %s)…\n' "$target" "$configuration" >&2
    swift build "${options[@]}" >&2
    bin="$(swift build "${options[@]}" --show-bin-path)"
    slice="$work/$target"
    install -m 755 "$bin/LabelStudio" "$slice"
    [[ "$(xcrun lipo -archs "$slice")" == "$target" ]] || fail "Falta el ejecutable para $target."
    if [[ "$configuration" == release ]]; then
        # El enlazador puede añadir rutas del toolchain. La app sólo usa bibliotecas del sistema.
        xcrun otool -l "$slice" | awk '$1 == "path" && $2 ~ /^\// && $2 !~ /^\/usr\/lib\// {
            sub(/^[[:space:]]*path /, ""); sub(/ \(offset [0-9]+\)$/, ""); print
        }' > "$work/rpaths"
        while IFS= read -r rpath; do
            xcrun install_name_tool -delete_rpath "$rpath" "$slice"
        done < "$work/rpaths"
        xcrun strip -S -x -no_code_signature_warning "$slice"
    fi
    slices+=("$slice")
done

if [[ "$architecture" == universal ]]; then
    xcrun lipo -create "${slices[@]}" -output "$executable"
else
    mv "${slices[0]}" "$executable"
fi
chmod 755 "$executable"
for target in "${targets[@]}"; do
    xcrun lipo "$executable" -verify_arch "$target"
done
if [[ "${SIGN_IDENTITY:--}" == - ]]; then
    codesign --force --sign - --timestamp=none "$app"
else
    codesign --force --sign "$SIGN_IDENTITY" --options runtime --timestamp "$app"
fi
codesign --verify --strict --all-architectures "$app"

# Nunca mezclar recursos nuevos y viejos ni retirar una app abierta.
[[ ! -L "$destination" ]] || fail "El destino es un enlace. Elegí otra carpeta con --output-dir."
if [[ -e "$destination" ]]; then
    previous="$destination/Contents/MacOS/LabelStudio"
    [[ -f "$previous" ]] || fail "El destino no es una compilación de Label Studio."
    if /usr/sbin/lsof -nP -t "$previous" >/dev/null; then
        fail "Cerrá Label Studio o elegí otra carpeta con --output-dir."
    fi
    mv "$destination" "$work/previous.app"
fi
mv "$app" "$destination"
printf '%s\n' "$destination"
