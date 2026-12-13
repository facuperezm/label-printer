#!/bin/bash
set -euo pipefail
export LC_ALL=C

usage() {
    cat <<'EOF'
Uso: ./scripts/check-release.sh [opciones] RUTA.app|RUTA.zip
  --arch universal|native|arm64|x86_64   Exigí exactamente esas arquitecturas.
  --notarized                            Exigí Developer ID, ticket y control de Gatekeeper.
  --help                                 Mostrá esta ayuda.
Para un ZIP se necesita el archivo RUTA.zip.sha256 en la misma carpeta.
EOF
}

fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }

architecture=
notarized=false
while (( $# )); do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        --arch)
            [[ -n "${2:-}" ]] || fail "Falta la arquitectura."
            architecture="$2"
            [[ "$architecture" != native ]] || architecture="$(uname -m)"
            shift 2 ;;
        --notarized) notarized=true; shift ;;
        *) break ;;
    esac
done
[[ $# == 1 ]] || { usage >&2; exit 2; }
input="${1%/}"
[[ -e "$input" && ! -L "$input" ]] || fail "La ruta no existe o es un enlace."
input="$(cd "$(dirname "$input")" && pwd -P)/$(basename "$input")"
work="$(mktemp -d "${TMPDIR:-/tmp}/label-check.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT

# La misma lista se aplica antes de extraer y sobre el paquete resultante.
check_inventory() {
    local entry
    [[ -z "$(sort "$work/files" | uniq -d)" ]] || fail "Hay entradas duplicadas."
    while IFS= read -r entry; do
        case "$entry" in
            "Label Studio.app"|"Label Studio.app/Contents") ;;
            "Label Studio.app/Contents/"*)
                case "${entry#*/Contents/}" in
                    Info.plist|MacOS|MacOS/LabelStudio|Resources|Resources/AppIcon.icns|Resources/LICENSE.txt) ;;
                    _CodeSignature|_CodeSignature/CodeResources|CodeResources) ;;
                    *) fail "Hay archivos o carpetas ajenos a la distribución." ;;
                esac ;;
            *) fail "La distribución sólo puede contener Label Studio.app." ;;
        esac
    done < "$work/files"
}

case "$input" in
    *.zip)
        [[ -f "$input" && -f "$input.sha256" && ! -L "$input.sha256" ]] || fail "Falta el ZIP o su .sha256."
        # Comparar sólo este archivo, sin interpretar otras rutas del comprobante.
        (cd "$(dirname "$input")" && shasum -a 256 -- "$(basename "$input")") |
            cmp -s - "$input.sha256" || fail "El SHA-256 o el nombre del ZIP no coincide."
        zipinfo -1 "$input" | sed 's:/$::' > "$work/files"
        check_inventory
        zipinfo -l "$input" | awk '/^l/ {bad=1} END {exit bad}' || fail "El ZIP contiene enlaces."
        ditto -x -k "$input" "$work/unpacked"
        app="$work/unpacked/Label Studio.app" ;;
    *.app) app="$input" ;;
    *) usage >&2; exit 2 ;;
esac

[[ -d "$app" && ! -L "$app" ]] || fail "Falta la app."
[[ -z "$(find "$app" ! -type f ! -type d -print)" ]] || fail "Hay enlaces o archivos especiales."
(cd "$app" && find . -print) | sed 's/^\./Label Studio.app/' > "$work/files"
check_inventory
contents="$app/Contents"
executable="$contents/MacOS/LabelStudio"
info="$contents/Info.plist"
icon="$contents/Resources/AppIcon.icns"
[[ -f "$executable" && -x "$executable" && -f "$icon" && -s "$icon" && -s "$contents/_CodeSignature/CodeResources" ]] ||
    fail "El paquete está incompleto."
[[ -f "$contents/Resources/LICENSE.txt" && -s "$contents/Resources/LICENSE.txt" ]] ||
    fail "Falta la licencia de distribución."

value() { plutil -extract "$1" raw -expect string "$info"; }
plutil -lint -s "$info"
[[ "$(value LabelStudioBuildConfiguration)" == release ]] || fail "Se requiere una compilación release."
[[ "$(value CFBundleExecutable)" == LabelStudio && "$(value CFBundlePackageType)" == APPL ]] ||
    fail "Revisá el tipo o el ejecutable de la app."
[[ "$(value CFBundleIdentifier)" =~ ^[A-Za-z0-9.-]+$ ]] || fail "Revisá el identificador de la app."
for permission in NSBluetoothAlwaysUsageDescription NSLocalNetworkUsageDescription; do
    [[ "$(value "$permission")" =~ [^[:space:]] ]] || fail "Falta la descripción del permiso $permission."
done
[[ "$(value CFBundleIconFile)" =~ ^AppIcon(\.icns)?$ ]] || fail "Revisá la referencia al ícono."
iconutil -c iconset "$icon" -o "$work/AppIcon.iconset"
version="$(value CFBundleShortVersionString)"
[[ "$version" =~ ^[0-9]+(\.[0-9]+){0,2}$ && "$(value CFBundleVersion)" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] ||
    fail "Las versiones del paquete deben ser numéricas."
minimum="$(value LSMinimumSystemVersion)"
[[ "$minimum" == 14.0 ]] || fail "La versión mínima esperada es macOS 14.0."

actual="$(xcrun lipo -archs "$executable")"
case "$actual" in
    "x86_64 arm64"|"arm64 x86_64") kind=universal ;;
    arm64|x86_64) kind="$actual" ;;
    *) fail "El binario tiene arquitecturas inesperadas." ;;
esac
[[ -z "$architecture" || "$kind" == "$architecture" ]] || fail "Se esperaba $architecture y se encontró $kind."
for target in $actual; do
    xcrun otool -arch "$target" -l "$executable" > "$work/commands"
    [[ "$(awk '$1 == "minos" {print $2}' "$work/commands")" == "$minimum" ]] ||
        fail "La versión mínima del binario $target difiere del Info.plist."
    awk '
        $1 == "name" && $2 !~ /^(\/usr\/lib\/|\/System\/Library\/|@rpath\/libswift)/ {bad=1}
        $1 == "path" && $2 !~ /^(\/usr\/lib\/swift|@(loader|executable)_path(\/\.\.\/Frameworks)?)$/ {bad=1}
        /(__DWARF|__debug_|__swift_ast|XCTest\.framework|Testing\.framework)/ {bad=1}
        END {exit bad}
    ' "$work/commands" || fail "El binario contiene datos de depuración o dependencias ajenas al sistema."
    xcrun nm -ap -arch "$target" "$executable" > "$work/symbols"
    if grep -Eq ' - [[:xdigit:]]+ [[:xdigit:]]+ +(OSO|SO|FUN) ' "$work/symbols"; then
        fail "Se encontraron símbolos de depuración."
    fi
done

# Informar la categoría sin imprimir el dato encontrado.
reject_content() {
    if grep -aEirq -- "$1" "$contents"; then
        fail "$2"
    else
        [[ $? == 1 ]] || fail "No se pudo leer todo el contenido de la app."
    fi
}
reject_content '/(Users|Volumes|home|tmp|var/folders|private/var|Library/Developer|Applications/Xcode[^/]*)/|\.build/' \
    "Hay indicios de rutas locales en el paquete."
# Swift también genera nombres privados con un prefijo P y un hash hexadecimal.
reject_content 'P[0-9]+_[0-9]{4,}([^[:xdigit:]]|$)' "Revisá los identificadores de equipos en la app."
credentials='-----BEGIN ([A-Z0-9]+ )*PRIVATE KEY-----|github_pat_[A-Za-z0-9_]{20,}|gh[pousr]_[A-Za-z0-9]{30,}|AKIA[A-Z0-9]{16}|[Bb]earer [A-Za-z0-9._-]{16,}'
assignments='(api[_-]?key|client[_-]?secret|access[_-]?token|password)(</key>|["[:space:]]*[:=])'
reject_content "$credentials|$assignments|com\.apple\.security\.get-task-allow" \
    "Hay indicios de credenciales o permisos de depuración en la app."

codesign --verify --strict --all-architectures "$app"
signature="$(codesign --display --verbose=4 "$app" 2>&1)"
if [[ "$signature" == *"Signature=adhoc"* ]]; then
    [[ "$notarized" == false && ! -e "$contents/CodeResources" ]] || fail "La firma ad hoc no admite notarización."
    signing="ad hoc"
else
    # Apple TN3127, certificado Developer ID Application y su autoridad emisora.
    requirement='anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
    codesign --verify --strict --all-architectures -R "=$requirement" "$app"
    [[ "$signature" == *"runtime)"* && "$signature" == *"Timestamp="* ]] ||
        fail "Falta Hardened Runtime o el sello de tiempo."
    signing="Developer ID"
    if [[ "$notarized" == true || -e "$contents/CodeResources" ]]; then
        xcrun stapler validate "$app"
        syspolicy_check distribution "$app"
        signing="Developer ID con notarización"
    fi
fi
printf 'Verificación correcta. Label Studio %s · %s · %s\n' "$version" "$kind" "$signing"
