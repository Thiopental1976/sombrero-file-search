#!/usr/bin/env bash
# Sombrero File Search — Copyright (C) 2026 Rodrigo Toledo
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Constrói o AppImage: um arquivo único que roda em qualquer distro x86_64 sem
# instalar nada. É o complemento do .deb, não um substituto:
#
#   .deb      -> magro, integra com o apt, GUI depende do PySide6 do usuário
#   AppImage  -> gordo (~200 MB), traz Python, PySide6, rg e fd dentro; não depende de nada
#                além da base gráfica que todo desktop X11/Wayland tem (libxcb, libX11,
#                libxkbcommon, libGL)
#
# rg e fd EMBUTIDOS (09/09/2026, decisão do Rodrigo): sem eles o motor cai no
# fallback Python, que é serial e não recebe nada do particionamento por disco —
# a otimização inteira sumia justamente no canal em que ninguém passa por
# instalador. São ~6 MB estáticos (musl) dentro de ~200; o "tamanho" não segurava.
# Mesmas versões que o install.sh baixa, das mesmas URLs de release.
#
# rga EMBUTIDO também (28/09/2026, decisão do Rodrigo): sem ele o modo
# documentos não existia no AppImage. docx/odt/epub o próprio SFS lê
# (lfs/docs_text.py); o pandoc (~160–200 MB, só formatos raros) NÃO entra —
# se o sistema tiver, o rga o usa.
#
# pdftotext EMBUTIDO (26/10/2026, decisão do Rodrigo): sem ele no sistema o
# modo documentos não lia PDF nenhum. O da distro não serve (52 bibliotecas e a
# glibc de quem empacota); este é estático (musl), compilado de uma poppler
# enxuta por build_pdftotext_static.sh, em container. O do sistema, se houver,
# continua na frente (o AppRun põe usr/bin no FIM do PATH).
#
# Por que AppImage e não Flatpak: o Flatpak roda em sandbox e este programa
# existe para varrer o disco INTEIRO. Concedê-lo `--filesystem=host` é anular a
# sandbox e ainda assim brigar com portais para abrir arquivo no aplicativo do
# usuário. Um buscador de arquivos é exatamente o tipo de programa para o qual a
# sandbox é o modelo errado.
#
# O Python vem do python-build-standalone (astral-sh): build relocável, com o
# ensurepip e as libs (ssl, sqlite) já dentro. Compilar Python aqui só criaria
# dependência de toolchain na máquina que empacota.
set -euo pipefail
umask 022

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:-$SRC/dist}"
CACHE="${LFS_APPIMAGE_CACHE:-$HOME/.cache/lfs-appimage}"
APP="sombrero-file-search"
PYVER="3.12.13"
PYTAG="20260718"
PYURL="https://github.com/astral-sh/python-build-standalone/releases/download/$PYTAG/cpython-$PYVER%2B$PYTAG-x86_64-unknown-linux-gnu-install_only.tar.gz"
AIURL="https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage"
RGV="15.2.0"     # manter em sincronia com install.sh (install_static_engines)
FDV="v10.4.2"
RGURL="https://github.com/BurntSushi/ripgrep/releases/download/$RGV/ripgrep-$RGV-x86_64-unknown-linux-musl.tar.gz"
FDURL="https://github.com/sharkdp/fd/releases/download/$FDV/fd-$FDV-x86_64-unknown-linux-musl.tar.gz"
RGAV="v0.10.10"  # manter em sincronia com install.sh e build_deb.sh
RGAURL="https://github.com/phiresky/ripgrep-all/releases/download/$RGAV/ripgrep_all-$RGAV-x86_64-unknown-linux-musl.tar.gz"
RGASHA="a969c25b182ac84aa672518313b5f741091decf7d93d03a020bcfe517b9ff4e8"
# Twemoji Mozilla (COLRv0, ~1,5 MB), 27/10/2026: o Qt 6.11 não desenha a Noto
# Color Emoji COLRv1 de distros novas, e só aceita fonte COLORIDA para emoji
# (a Noto Emoji monocromática dá 0 pixels) — o emoji do nome sumia na janela.
# Código Apache-2.0, desenhos CC-BY 4.0 (Twitter): a licença vai junto.
EMOJIV="v0.7.0"
EMOJIURL="https://github.com/mozilla/twemoji-colr/releases/download/$EMOJIV/Twemoji.Mozilla.ttf"
EMOJILIC="https://raw.githubusercontent.com/mozilla/twemoji-colr/$EMOJIV/LICENSE.md"
EMOJISHA="6d90152ee0d29e82fe2a87793af5aa4b7ad13e6538360889e141e81ed299ee8e"

# Bibliotecas xcb-util EMBUTIDAS (09/12/2026, 1.5.1): desde o Qt 6.5 o plugin xcb
# exige a libxcb-cursor.so.0, que Mint/Ubuntu recém-instalados NÃO têm — o 1.5.0
# abria a CLI mas a GUI caía com core dump ("could not load the Qt platform
# plugin xcb"). O libQt6XcbQpa tem RUNPATH $ORIGIN e lista estas seis como NEEDED
# diretas, então basta pô-las ao lado dele em Qt/lib: nada de LD_LIBRARY_PATH,
# que vazaria para os programas que o SFS abre. Ficam DE FORA as da base do X
# (libxcb, -render, -shm, -randr..., libX11, libxkbcommon): todo desktop tem, e
# embutir uma libxcb diferente da do servidor só cria problema.
# Fonte: Ubuntu 22.04 (jammy). O Qt do wheel já exige glibc >= 2.34, então
# jammy (2.35) é o piso realista; libs de distro mais nova trairiam esse piso.
# sha256 conferidos contra o índice ASSINADO do jammy (InRelease → Packages).
XCBPOOL="http://archive.ubuntu.com/ubuntu/pool"
XCBDEBS=(
  "universe/x/xcb-util-cursor/libxcb-cursor0_0.1.1-4ubuntu1_amd64.deb c9b5d1ad4af57397b1bd77e0a92750e34419def134c0282a0836ae9efc07cf64"
  "main/x/xcb-util-image/libxcb-image0_0.4.0-2_amd64.deb b52babc3b4f2aa5241cac3a7888ce3b37d25a7f18867cae180e8cd11ec945cb9"
  "main/x/xcb-util-renderutil/libxcb-render-util0_0.3.9-1build3_amd64.deb f87659a2369430ed2acb1cdae54a06fa9d60727a6545594e213173ddb4377727"
  "main/x/xcb-util/libxcb-util1_0.4.0-1build2_amd64.deb 237d51a378b93c1669ff193084ebeb6422fe1e2ea96c2e9a0099eac40992a345"
  "main/x/xcb-util-wm/libxcb-icccm4_0.4.1-1.1build2_amd64.deb 4dfe14a0ce681b823b740dabb3de84b3ce0958c9a404af61823b11f64047b0ef"
  "main/x/xcb-util-keysyms/libxcb-keysyms1_0.4.0-1build3_amd64.deb 1d62f96a793cc1aa0df860de3f7d83edea2fa461d97e2b3d4d7f7e7a10e55f42"
)

say() { printf '\033[1;36m%s\033[0m\n' "$*"; }
ok()  { printf '  \033[32m✓\033[0m %s\n' "$*"; }
wn()  { printf '  \033[33m!\033[0m %s\n' "$*"; }

ver="$(cd "$SRC" && python3 -c 'import sys; sys.path.insert(0,"lfs"); import version; print(version.RELEASE)')"
build="$(cd "$SRC" && python3 -c 'import sys; sys.path.insert(0,"lfs"); import version; print(version.build_info())')"
say "== Empacotando $APP $ver (AppImage) =="

# ------------------------------------------------------------------ insumos
mkdir -p "$CACHE"
fetch() {   # url destino
  [ -s "$2" ] && { ok "cache: $(basename "$2")"; return; }
  echo "  baixando $(basename "$2")…"
  curl -fL --retry 3 -o "$2.parcial" "$1"
  mv "$2.parcial" "$2"                 # nunca deixa download interrompido no cache
}
fetch "$AIURL" "$CACHE/appimagetool.AppImage"; chmod +x "$CACHE/appimagetool.AppImage"
fetch "$PYURL" "$CACHE/python-standalone.tar.gz"
fetch "$RGURL" "$CACHE/ripgrep-$RGV.tar.gz"
fetch "$FDURL" "$CACHE/fd-$FDV.tar.gz"
fetch "$RGAURL" "$CACHE/rga-$RGAV-x86_64-unknown-linux-musl.tar.gz"
fetch "$EMOJIURL" "$CACHE/TwemojiMozilla-$EMOJIV.ttf"
fetch "$EMOJILIC" "$CACHE/TwemojiMozilla-$EMOJIV-LICENSE.md"
for ent in "${XCBDEBS[@]}"; do
  rel="${ent% *}"; sha="${ent#* }"; deb="$CACHE/$(basename "$rel")"
  fetch "$XCBPOOL/$rel" "$deb"
  # O pool é http: quem garante o conteúdo é o sha256, não o transporte.
  echo "$sha  $deb" | sha256sum -c --quiet - \
    || { rm -f "$deb"; echo "sha256 de $(basename "$deb") não confere" >&2; exit 1; }
done
# pdftotext estático: compilado uma vez por versão da poppler e guardado no cache
POPPLER_V="$(sed -n 's/^POPPLER_V="\(.*\)"$/\1/p' "$SRC/packaging/build_pdftotext_static.sh")"
PDFT="$CACHE/pdftotext-poppler-$POPPLER_V"
if [ -x "$PDFT/pdftotext" ]; then
  ok "cache: pdftotext (poppler $POPPLER_V)"
else
  echo "  compilando pdftotext estático (poppler $POPPLER_V, alguns minutos)…"
  bash "$SRC/packaging/build_pdftotext_static.sh" "$PDFT.parcial"
  rm -rf "$PDFT"; mv "$PDFT.parcial" "$PDFT"
fi
echo "$RGASHA  $CACHE/rga-$RGAV-x86_64-unknown-linux-musl.tar.gz" | sha256sum -c --quiet - \
  || { rm -f "$CACHE/rga-$RGAV-x86_64-unknown-linux-musl.tar.gz"; echo "sha256 do rga não confere" >&2; exit 1; }
echo "$EMOJISHA  $CACHE/TwemojiMozilla-$EMOJIV.ttf" | sha256sum -c --quiet - \
  || { rm -f "$CACHE/TwemojiMozilla-$EMOJIV.ttf"; echo "sha256 da Twemoji Mozilla não confere" >&2; exit 1; }

# --------------------------------------------------------------- AppDir
appdir="$(mktemp -d)/$APP.AppDir"
trap 'rm -rf "$(dirname "$appdir")"' EXIT
mkdir -p "$appdir/usr/bin" "$appdir/usr/lib" "$appdir/usr/share/applications" \
         "$appdir/usr/share/icons/hicolor/256x256/apps" "$appdir/usr/share/metainfo"

say "[1/5] Python embutido"
tar -xzf "$CACHE/python-standalone.tar.gz" -C "$appdir/usr/lib"   # cria python/
PY="$appdir/usr/lib/python/bin/python3"
"$PY" -V

say "[2/5] PySide6 (Essentials — sem QtWebEngine, que dobraria o tamanho)"
"$PY" -m pip install --no-cache-dir --upgrade pip >/dev/null
"$PY" -m pip install --no-cache-dir PySide6-Essentials >/dev/null
"$PY" -c 'import PySide6; from PySide6.QtWidgets import QApplication; print("  PySide6", PySide6.__version__)'

# Poda: o que não é usado só engorda o download de quem vai baixar.
pyside_dir="$(dirname "$("$PY" -c 'import PySide6, os; print(PySide6.__file__)')")"
for mod in Qt3D QtCharts QtDataVis QtQuick QtQml QtWebSockets QtWebChannel \
           QtSensors QtSerialPort QtSpatialAudio QtScxml QtStateMachine \
           QtRemoteObjects QtBluetooth QtNfc QtDesigner QtUiTools QtHelp \
           QtTest QtPositioning QtLocation QtTextToSpeech; do
  rm -rf "$pyside_dir"/${mod}* "$pyside_dir"/Qt/lib/libQt6${mod#Qt}* 2>/dev/null || true
done
# xcb-util ao lado do libQt6XcbQpa (ver XCBDEBS lá em cima).
mkdir -p "$appdir/usr/lib/$APP/licenses"
for ent in "${XCBDEBS[@]}"; do
  rel="${ent% *}"; tmp="$(mktemp -d)"
  dpkg-deb -x "$CACHE/$(basename "$rel")" "$tmp"
  for so in "$tmp"/usr/lib/x86_64-linux-gnu/libxcb-*.so.*; do
    [ -L "$so" ] && continue                      # o .so.N é symlink para o .so.N.M.K
    install -m 644 "$so" "$pyside_dir/Qt/lib/"
  done
  for ln in "$tmp"/usr/lib/x86_64-linux-gnu/libxcb-*.so.*; do
    [ -L "$ln" ] && ln -sf "$(readlink "$ln")" "$pyside_dir/Qt/lib/$(basename "$ln")"
  done
  pkg="$(basename "$rel" | cut -d_ -f1)"
  install -m 644 "$tmp/usr/share/doc/$pkg/copyright" "$appdir/usr/lib/$APP/licenses/$pkg-copyright"
  rm -rf "$tmp"
done
# Portão: o plugin xcb não pode ter dependência "not found" NESTA máquina, e a
# libxcb-cursor tem de resolver para a cópia EMBUTIDA (se resolvesse para a do
# sistema, o teste passaria por engano num host que a tem instalada).
qxcb="$pyside_dir/Qt/plugins/platforms/libqxcb.so"
if ldd "$qxcb" | grep -q 'not found'; then
  echo "plugin xcb com dependência faltando:" >&2; ldd "$qxcb" | grep 'not found' >&2; exit 1
fi
# (o ldd imprime o caminho via RUNPATH, ".../platforms/../../lib/", por isso
# o teste é "dentro do AppDir", não um caminho exato)
ldd "$qxcb" | grep 'libxcb-cursor.so.0 =>' | grep -qF "$appdir/" \
  || { echo "libxcb-cursor não resolve para a cópia embutida" >&2; ldd "$qxcb" | grep cursor >&2; exit 1; }
ok "xcb-util embutidas; plugin xcb sem dependência faltando"
find "$appdir/usr/lib/python" -name '__pycache__' -prune -exec rm -rf {} + 2>/dev/null || true
find "$appdir/usr/lib/python" -name 'tests' -path '*/lib/python3*' -prune -exec rm -rf {} + 2>/dev/null || true

say "[3/5] Aplicativo"
mkdir -p "$appdir/usr/lib/$APP/lfs" "$appdir/usr/lib/$APP/assets"
install -m 644 "$SRC/lfs/"*.py "$appdir/usr/lib/$APP/lfs/"
install -m 644 "$SRC/assets/"* "$appdir/usr/lib/$APP/assets/"
printf '%s\n' "$build" > "$appdir/usr/lib/$APP/VERSION"
install -m 644 "$SRC/assets/icon_256.png" "$appdir/usr/share/icons/hicolor/256x256/apps/$APP.png"
install -m 644 "$SRC/assets/icon_256.png" "$appdir/$APP.png"          # ícone do topo (exigido)
install -m 644 "$SRC/LICENSE" "$appdir/usr/lib/$APP/LICENSE"

cat > "$appdir/$APP.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Sombrero File Search
GenericName=Busca de arquivos
Comment=Busca ampla de arquivos: nome, conteúdo, booleano e dentro de documentos
Exec=$APP %F
Icon=$APP
Terminal=false
Categories=Utility;System;FileTools;
Keywords=busca;search;grep;ripgrep;arquivos;conteudo;pdf;booleano;
StartupNotify=true
EOF
cp "$appdir/$APP.desktop" "$appdir/usr/share/applications/"

say "[4/5] Motores rg, fd, rga e pdftotext (estáticos)"
# Um binário de cada tarball, e só ele: o tarball do rg traz manpage/completions
# que não fazem falta aqui. `find -name` em vez de caminho fixo porque a pasta
# de topo carrega a versão no nome.
embute_motor() {   # tarball nome
  local tmp; tmp="$(mktemp -d)"
  tar -xzf "$1" -C "$tmp" --no-same-owner
  local f; f="$(find "$tmp" -type f -name "$2" | head -1)"
  [ -n "$f" ] || { echo "$2 não veio no tarball $(basename "$1")" >&2; rm -rf "$tmp"; exit 1; }
  install -m 755 "$f" "$appdir/usr/bin/$2"
  rm -rf "$tmp"
  # Estático de verdade? Um binário que dependesse da glibc do host trairia a
  # promessa "roda em qualquer distro" no pior lugar: dentro do AppImage.
  if ldd "$appdir/usr/bin/$2" 2>&1 | grep -q '=>'; then
    echo "$2 não é estático (ldd lista dependências)" >&2; exit 1
  fi
  # rga-preproc não tem --version (reclama da falta de arquivo): a linha fica vazia
  ok "$2 $("$appdir/usr/bin/$2" --version 2>/dev/null | head -1 || true)"
}
embute_motor "$CACHE/ripgrep-$RGV.tar.gz" rg
embute_motor "$CACHE/fd-$FDV.tar.gz" fd
# rga e rga-preproc na MESMA pasta: medido, o rga acha o rga-preproc ao lado
# de si. O rga exige o rg no PATH — o AppRun já põe usr/bin no fim do PATH.
embute_motor "$CACHE/rga-$RGAV-x86_64-unknown-linux-musl.tar.gz" rga
embute_motor "$CACHE/rga-$RGAV-x86_64-unknown-linux-musl.tar.gz" rga-preproc
mkdir -p "$appdir/usr/lib/$APP/licenses"
tar -xzf "$CACHE/rga-$RGAV-x86_64-unknown-linux-musl.tar.gz" -O --wildcards '*/LICENSE.md' \
  > "$appdir/usr/lib/$APP/licenses/ripgrep-all-LICENSE.md"
install -m 755 "$PDFT/pdftotext" "$appdir/usr/bin/pdftotext"
if ldd "$appdir/usr/bin/pdftotext" 2>&1 | grep -q '=>'; then
  echo "pdftotext não é estático (ldd lista dependências)" >&2; exit 1
fi
ok "pdftotext $("$appdir/usr/bin/pdftotext" -v 2>&1 | head -1 | sed 's/pdftotext version //')"
install -m 644 "$PDFT/poppler-COPYING" "$appdir/usr/lib/$APP/licenses/poppler-COPYING"
install -m 644 "$CACHE/TwemojiMozilla-$EMOJIV.ttf" "$appdir/usr/lib/$APP/assets/TwemojiMozilla.ttf"
install -m 644 "$CACHE/TwemojiMozilla-$EMOJIV-LICENSE.md" "$appdir/usr/lib/$APP/licenses/TwemojiMozilla-LICENSE.md"
cat > "$appdir/usr/lib/$APP/licenses/README" <<EOF
The libxcb-cursor, -image, -render-util, -util, -icccm and -keysyms
libraries next to PySide6's Qt/lib are unmodified Ubuntu 22.04 (jammy)
binaries of the X.Org xcb-util packages (MIT/X11 license; the Debian
copyright files are alongside as <package>-copyright).

usr/bin/rga and usr/bin/rga-preproc are unmodified release binaries of
ripgrep-all $RGAV (AGPL-3.0-or-later, license text alongside).
Source code of this exact version:
https://github.com/phiresky/ripgrep-all/tree/$RGAV

usr/bin/pdftotext is built from unmodified Poppler $POPPLER_V
(GPL-2.0-or-later, license text in poppler-COPYING), statically linked with
musl, FreeType, fontconfig, expat, libpng, zlib, bzip2 and brotli (Alpine
3.20 packages). Build recipe: packaging/build_pdftotext_static.sh in the
Sombrero source. Poppler source of this exact version:
https://poppler.freedesktop.org/poppler-$POPPLER_V.tar.xz

assets/TwemojiMozilla.ttf is the unmodified Twemoji Mozilla $EMOJIV font
(https://github.com/mozilla/twemoji-colr). Font code: Apache-2.0, Mozilla
Foundation. Emoji graphics: Copyright Twitter, Inc and other contributors,
CC-BY 4.0 (https://creativecommons.org/licenses/by/4.0/). Full text in
TwemojiMozilla-LICENSE.md.
EOF

# AppRun: o ponto de entrada. Duas responsabilidades além de chamar o Python —
#   1) `--cli`, para que UM arquivo sirva a GUI e a linha de comando;
#   2) achar rg/fd: os do SISTEMA primeiro, se existirem; senão os embutidos em
#      usr/bin. O AppImage não sequestra as ferramentas da máquina, mas também
#      não deixa o usuário no fallback Python por falta delas.
cat > "$appdir/AppRun" <<'APPRUN'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
APPDIR_LIB="$HERE/usr/lib/sombrero-file-search"
PY="$HERE/usr/lib/python/bin/python3"
# PATH do sistema PRIMEIRO: se o usuário tem rg/fd instalados, são os dele que
# valem. Os embutidos ficam atrás, como rede de segurança.
export PATH="$PATH:$HERE/usr/bin"
case "${1:-}" in
  --cli|cli) shift; exec "$PY" "$APPDIR_LIB/lfs/cli.py" "$@" ;;
esac
# Pré-teste da GUI (1.5.1): se o plugin xcb tiver biblioteca faltando, explicar
# em vez de deixar o Qt cair com core dump. Só em X11 (em Wayland o Qt usa o
# plugin wayland) e só se houver ldd; qualquer dúvida segue em frente.
if [ -z "${WAYLAND_DISPLAY:-}" ] && [ -z "${QT_QPA_PLATFORM:-}" ] && command -v ldd >/dev/null 2>&1; then
  QXCB="$(ls "$HERE"/usr/lib/python/lib/python3*/site-packages/PySide6/Qt/plugins/platforms/libqxcb.so 2>/dev/null | head -1)"
  FALTA="$( [ -n "$QXCB" ] && ldd "$QXCB" 2>/dev/null | sed -n 's/^[[:space:]]*\([^ ]*\) => not found.*/\1/p' | sort -u | tr '\n' ' ')"
  if [ -n "$FALTA" ]; then
    MSG="Sombrero File Search: faltam bibliotecas do sistema para abrir a janela (X11): $FALTA
Instale-as pelo gerenciador de pacotes da sua distro. A linha de comando funciona sem elas: $(basename "${APPIMAGE:-$0}") --cli --help"
    printf '%s\n' "$MSG" >&2
    command -v notify-send >/dev/null 2>&1 && notify-send "Sombrero File Search" "$MSG" 2>/dev/null
    exit 1
  fi
fi
exec "$PY" "$APPDIR_LIB/lfs/app.py" "$@"
APPRUN
chmod 755 "$appdir/AppRun"

# AppStream: o que faz o app aparecer direito em loja/centro de software.
cat > "$appdir/usr/share/metainfo/$APP.appdata.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<component type="desktop-application">
  <id>$APP</id>
  <name>Sombrero File Search</name>
  <summary>Broad file search by name and content</summary>
  <metadata_license>CC0-1.0</metadata_license>
  <project_license>GPL-3.0-or-later</project_license>
  <description>
    <p>Searches a whole filesystem by file name, by content, by boolean
    expression and inside documents (PDF, docx, epub), over ripgrep and fd.</p>
    <p>It reads and exports; it never moves, renames or deletes anything.</p>
  </description>
  <launchable type="desktop-id">$APP.desktop</launchable>
  <url type="homepage">https://github.com/Thiopental1976/sombrero-file-search</url>
  <provides><binary>$APP</binary></provides>
  <releases><release version="$ver"/></releases>
</component>
EOF

say "[5/5] Montando"
mkdir -p "$OUT"
img="$OUT/Sombrero_File_Search-$ver-x86_64.AppImage"
# ARCH: o appimagetool não adivinha em build sem desktop integration.
ARCH=x86_64 "$CACHE/appimagetool.AppImage" --no-appstream "$appdir" "$img" 2>&1 \
  | grep -vi 'warning: no appstream' || true
[ -f "$img" ] || { echo "appimagetool não gerou o arquivo" >&2; exit 1; }
chmod +x "$img"
ok "$img  ($(du -h "$img" | cut -f1))"

say "== Conferindo =="
"$img" --cli --version
# Sem rg/fd no PATH o AppImage tem que achar os SEUS. O PATH mínimo abaixo só
# tem o que o AppRun precisa (sh, dirname, readlink) e o que o runtime do
# AppImage precisa para se montar (fusermount); num sistema com rg instalado o
# teste passaria por engano sem isto. A CLI imprime "# engine: rg=… fd=…" no
# stderr de toda busca — é a prova.
vazio="$(mktemp -d)"
for t in sh dirname readlink fusermount fusermount3; do
  p="$(command -v "$t" 2>/dev/null)" && ln -s "$p" "$vazio/$t"
done
: > "$vazio/sonda.txt"
motor="$(PATH="$vazio" "$img" --cli "$vazio" -n sonda 2>&1 >/dev/null || true)"
case "$motor" in
  *"rg=/"*"/usr/bin/rg "*"fd=/"*"/usr/bin/fd "*"rga=/"*"/usr/bin/rga"*) ok "motores embutidos encontrados sem nada no PATH" ;;
  *) echo "AppImage não achou os motores embutidos:" >&2; printf '%s\n' "$motor" >&2; rm -rf "$vazio"; exit 1 ;;
esac
# Modo documentos de ponta a ponta, ainda sem nada no PATH (sem pandoc, sem
# python do sistema): um .odt mínimo tem de ser achado pelo rga embutido +
# leitor do SFS (lfs/docs_text.py) rodando no Python do próprio AppImage.
python3 - "$vazio/sonda.odt" <<'PY'
import sys, zipfile
T = 'xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"'
with zipfile.ZipFile(sys.argv[1], "w") as z:
    z.writestr("mimetype", "application/vnd.oasis.opendocument.text")
    z.writestr("content.xml", f'<office:document-content {T}><office:body><office:text>'
                              '<text:p>sonda zebrafoca</text:p></office:text></office:body></office:document-content>')
PY
achou="$(PATH="$vazio" XDG_CACHE_HOME="$vazio/cache" "$img" --cli "$vazio" -D -c zebrafoca -l 2>/dev/null || true)"
rm -rf "$vazio"
case "$achou" in
  *sonda.odt*) ok "modo documentos: .odt achado sem pandoc e sem nada no PATH" ;;
  *) echo "modo documentos não achou o .odt de sonda" >&2; exit 1 ;;
esac
echo
echo "  GUI :  $img"
echo "  CLI :  $img --cli ~/pasta -n '*.pdf'"
