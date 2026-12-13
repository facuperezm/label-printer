#!/bin/bash
set -euo pipefail
umask 022

usage() {
    cat <<'EOF'
Uso: ./scripts/package-release.sh [opciones]
  --arch universal|native|arm64|x86_64   Por defecto, universal.
  --output-dir DIR                       Carpeta del ZIP y su SHA-256 (dist).
  --scratch-path DIR                     Caché de SwiftPM (.build/package-release).
  --notarize PERFIL                       Enviá la app a Apple con un perfil del llavero.
  --help                                 Mostrá esta ayuda.
Sin SIGN_IDENTITY se firma ad hoc. La notarización requiere Developer ID Application.
SOURCE_DATE_EPOCH fija las fechas del ZIP ad hoc en segundos desde la época Unix.
EOF
}

fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }

root="$(cd "$(dirname "$0")/.." && pwd -P)"
architecture=universal
output="$root/dist"
scratch="$root/.build/package-release"
profile=
while (( $# )); do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        --arch|--output-dir|--scratch-path|--notarize)
            [[ -n "${2:-}" && "$2" != -* ]] || fail "Falta un valor para $1."
            case "$1" in
                --arch) architecture="$2" ;;
                --output-dir) output="$2" ;;
                --scratch-path) scratch="$2" ;;
                --notarize) profile="$2" ;;
            esac
            shift 2 ;;
        *) usage >&2; exit 2 ;;
    esac
done
[[ "$architecture" != native ]] || architecture="$(uname -m)"
case "$architecture" in
    universal|arm64|x86_64) ;;
    *) fail "Arquitectura no admitida. Usá universal, native, arm64 o x86_64." ;;
esac
if [[ -n "$profile" ]]; then
    [[ "${SIGN_IDENTITY:--}" != - ]] || fail "Para notarizar, configurá SIGN_IDENTITY con Developer ID Application."
    xcrun --find notarytool >/dev/null
    xcrun --find stapler >/dev/null
    signature=notarized
elif [[ "${SIGN_IDENTITY:--}" != - ]]; then
    signature=developer-id
else
    signature=adhoc
fi
stamp=
if [[ "$signature" == adhoc && -n "${SOURCE_DATE_EPOCH:-}" ]]; then
    [[ "$SOURCE_DATE_EPOCH" =~ ^[1-9][0-9]{8,9}$ && "$SOURCE_DATE_EPOCH" -ge 315532800 &&
       "$SOURCE_DATE_EPOCH" -le 4354819199 ]] || fail "SOURCE_DATE_EPOCH debe corresponder a una fecha entre 1980 y 2107."
    stamp="$(date -u -r "$SOURCE_DATE_EPOCH" +%Y%m%d%H%M.%S)"
fi

[[ -s "$root/LICENSE" && ! -L "$root/LICENSE" ]] || fail "Falta el archivo LICENSE del repositorio."
mkdir -p "$output"
output="$(cd "$output" && pwd -P)"
work="$(mktemp -d "$output/.label-release.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
app="$work/Label Studio.app"
"$root/scripts/build-app.sh" release --arch "$architecture" --output-dir "$work" --scratch-path "$scratch" >/dev/null
check=("$root/scripts/check-release.sh" --arch "$architecture")
"${check[@]}" "$app"
cmp -s "$root/LICENSE" "$app/Contents/Resources/LICENSE.txt" || fail "La licencia del paquete cambió durante la compilación."
version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
name="LabelStudio-$version-macOS-$architecture-$signature.zip"

# El ZIP se arma sólo con la app nueva, sin atributos del Finder, ACL ni archivos vecinos.
archive() {
    if [[ -n "$stamp" ]]; then
        TZ=UTC find "$app" -exec touch -t "$stamp" {} +
    fi
    TZ=UTC ditto -c -k --norsrc --noextattr --noacl --keepParent "$app" "$1"
}
if [[ -n "$profile" ]]; then
    archive "$work/submission.zip"
    xcrun notarytool submit "$work/submission.zip" --keychain-profile "$profile" \
        --wait --output-format plist > "$work/response.plist"
    submission="$(plutil -extract id raw "$work/response.plist")"
    printf 'Solicitud de Apple: %s\n' "$submission"
    [[ "$(plutil -extract status raw "$work/response.plist")" == Accepted ]] ||
        fail "Apple no aceptó la app. Consultá el informe con xcrun notarytool log."
    xcrun stapler staple "$app"
    check+=(--notarized)
fi

# El ticket se adjunta a la app. El archivo enviado a Apple nunca se distribuye.
archive "$work/$name"
(cd "$work" && shasum -a 256 "$name" > "$name.sha256")
"${check[@]}" "$work/$name"
for file in "$name" "$name.sha256"; do
    [[ ! -d "$output/$file" && ! -L "$output/$file" ]] || fail "Revisá la carpeta de salida."
done
mv -f "$work/$name" "$work/$name.sha256" "$output/"
printf 'ZIP: %s\nSHA-256: %s\n' "$output/$name" "$output/$name.sha256"
if [[ "$signature" != notarized ]]; then
    printf 'Paquete de prueba sin notarizar. macOS puede bloquear la descarga al abrirla.\n' >&2
fi
