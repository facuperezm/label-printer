#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# -gt 1 || ( $# -eq 1 && "${1:-}" != --update-brand ) ]]; then
    echo "Uso: $0 [--update-brand]" >&2
    exit 64
fi

mkdir -p .build/icon-design
work="$(mktemp -d .build/icon-design/icon.XXXXXXXX)"
trap 'rm -rf "$work"' EXIT
iconset="$work/AppIcon.iconset"
mkdir "$iconset"

# sips puede omitir una entrada ausente sin devolver un error.
render_source() {
    local source="$1" output="$work/$2.png"
    sips -s format png "$source" --out "$output" >/dev/null
    if [[ ! -s "$output" ]]; then
        echo "No se pudo convertir $source a PNG." >&2
        exit 1
    fi
}

# Reducir desde 1024 px conserva las sombras. El dibujo de 16 px tiene
# su propia separación entre trazos para que se distingan a esa escala.
render_source assets/AppIcon.svg 1024
render_source assets/brand/AppIcon16.svg 16
for pixels in 32 64 128 256 512; do
    sips -z "$pixels" "$pixels" "$work/1024.png" --out "$work/$pixels.png" >/dev/null
done

for size in 16 32 128 256 512; do
    for scale in 1 2; do
        pixels=$((size * scale))
        suffix=""
        if [[ $scale == 2 ]]; then suffix="@2x"; fi
        cp "$work/$pixels.png" "$iconset/icon_${size}x${size}${suffix}.png"
    done
done

# Verificamos las diez variantes antes de reemplazar el ícono que usa la app.
iconutil -c icns "$iconset" -o "$work/AppIcon.icns"
iconutil -c iconset "$work/AppIcon.icns" -o "$work/Check.iconset"
for png in "$iconset"/*.png; do
    if [[ ! -s "$work/Check.iconset/${png##*/}" ]]; then
        echo "Falta ${png##*/} en el ícono generado." >&2
        exit 1
    fi
done

mkdir -p .build/AppIcon.iconset
cp "$iconset"/*.png .build/AppIcon.iconset/
mv "$work/AppIcon.icns" .build/AppIcon.icns

# La compilación normal deja intactos los archivos del repositorio.
if [[ "${1:-}" == --update-brand ]]; then
    cp "$work/1024.png" assets/brand/AppIcon.png
fi
