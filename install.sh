#!/usr/bin/env bash
# ==========================================================================
#  Sombrero File Search — instalador universal
#  Instala o app + TODAS as dependências, em qualquer distro:
#    - ripgrep, fd            (busca de conteúdo / nome)          [binário estático]
#    - poppler-utils          (pdftotext, p/ PDF no modo documentos)
#    - PySide6                (GUI; via sistema ou venv próprio)
#    - ripgrep-all (rga)      (busca dentro de PDF/docx/epub/zip)  [binário estático]
#    - pandoc                 (docx/epub/odt/html no rga)          [binário estático]
#  Não requer root para o app: instala em ~/.local. Espaço de usuário primeiro,
#  gerenciador de pacotes como alternativa — importa em distros imutáveis
#  (ostree/Bazzite/Silverblue), onde /usr é somente-leitura e pacotes de sistema
#  exigem rpm-ostree + reboot. Só usa sudo se você autorizar, e nunca em ostree.
# ==========================================================================
set -Eeuo pipefail   # -E: o trap ERR abaixo também vale dentro de função (ver on_err)

APP="sombrero-file-search"
OLD_APP="linux-file-search"                 # nome anterior (rebranding jul/2026)
PREFIX="${PREFIX:-$HOME/.local/share/$APP}"
OLD_PREFIX="$HOME/.local/share/$OLD_APP"
BIN="$HOME/.local/bin"
APPDIR="$HOME/.local/share/applications"
ICONS="$HOME/.local/share/icons/hicolor"
mkdir -p "$BIN"   # rga/pandoc/rg/fd (binário estático) symlinkam aqui já em [1/5]-[3/5],
                  # antes do install_app() em [5/5] — sem isto, ln -sf falha em HOME limpo

# Rebranding: reaproveita a instalação antiga (o venv de ~250 MB, sobretudo) em
# vez de recriá-la sob o nome novo. Só move se o destino NOVO ainda não existe.
if [ -d "$OLD_PREFIX" ] && [ ! -d "$PREFIX" ]; then
  mv "$OLD_PREFIX" "$PREFIX" 2>/dev/null || true
fi
SRC="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
ARCH="$(uname -m)"
ASSUME_YES=0
APP_ONLY=0   # --app-only: só o app, sem tocar em dependências — é o que o botão de
             # atualizar da GUI usa (lfs/updates.py): elas já estão aí, e sem
             # terminal um pedido de sudo travaria o upgrade no meio.
for a in "$@"; do case "$a" in -y|--yes) ASSUME_YES=1;; --app-only) APP_ONLY=1;; -h|--help)
  echo "uso: ./install.sh [-y|--yes] [--app-only]   (-y = não perguntar, instala tudo; --app-only = só o app)"; exit 0;; esac; done

STAGE="início"                       # última seção anunciada por c() — usado por on_err
c()  { STAGE="$*"; printf "\033[1;36m%s\033[0m\n" "$*"; }
ok() { printf "  \033[32m✓\033[0m %s\n" "$*"; }
wn() { printf "  \033[33m!\033[0m %s\n" "$*"; }
er() { printf "  \033[31m✗\033[0m %s\n" "$*"; }
has(){ type -P "$1" >/dev/null 2>&1; }   # só binário no PATH — imune a função/alias de shell

# Rede de segurança geral: qualquer falha NÃO tratada explicitamente (os pontos
# já protegidos por if/else/wn continuam só avisando e seguindo) cai aqui em vez
# de abortar em silêncio. Aponta a seção em que quebrou (STAGE, do último c()) e
# o comando exato — sem isso, "o instalador travou" vira depuração às cegas.
on_err() {
  local line="$1" cmd="$2"
  echo
  er "instalação interrompida em: $STAGE"
  er "comando que falhou (install.sh linha $line): $cmd"
  echo "  Isso não deveria derrubar o app inteiro — rode 'bash -x install.sh' pra ver"
  echo "  o passo a passo, ou abra um issue citando a linha e a mensagem acima."
  exit 1
}
trap 'on_err "$LINENO" "$BASH_COMMAND"' ERR
# pergunta S/n (default Sim); respeita -y e ambiente não-interativo.
# ask "pergunta" [padrao_sem_tty: y|n] — padrao_sem_tty só importa quando NÃO há
# TTY e ASSUME_YES=0: usar "n" nos pontos que escalam para instalação de
# sistema via sudo (tem alternativa segura em espaço de usuário); o gate geral
# de "seguir com as dependências" continua "y" (automação não deve travar).
ask(){
  [ "$ASSUME_YES" = 1 ] && return 0
  if [ -t 0 ]; then
    local r; printf "  \033[1;36m?\033[0m %s [S/n] " "$1"; read -r r
    case "$r" in [nN]|[nN][aãoOÃ]*) return 1;; *) return 0;; esac
  fi
  [ "${2:-y}" = "n" ] && return 1
  return 0
}

# -------------------------------------------------- gerenciador de pacotes
PM=""; INSTALL=""; IMMUTABLE=0; IMMUTABLE_KIND=""

# Sistema de imagem imutável (/ e /usr somente-leitura; estado gravável só sob
# /var): cobre as três famílias que existem hoje, não só o Bazzite.
#   - Fedora Atomic/uBlue (Bazzite, Silverblue, Kinoite, …): marcador /run/ostree-booted
#   - openSUSE MicroOS/Aeon: comando transactional-update no PATH
#   - fallback genérico: /usr montado "ro" em /proc/mounts (pega qualquer
#     imutável futura que não use nenhum dos dois marcadores acima)
# Preenche IMMUTABLE_KIND (ostree|transactional|generic) — o comando de sistema
# pra escapar do modo imutável difere por família; "rpm-ostree" não existe no
# MicroOS, "transactional-update" não existe no ostree.
detect_immutable() {
  [ -e /run/ostree-booted ] && { IMMUTABLE_KIND=ostree; return 0; }
  has transactional-update && { IMMUTABLE_KIND=transactional; return 0; }
  grep -qE '^\S+[[:space:]]+/usr[[:space:]]+\S+[[:space:]]+ro[,[:space:]]' /proc/mounts 2>/dev/null \
    && { IMMUTABLE_KIND=generic; return 0; }
  return 1
}

# comando de sistema equivalente a "instalar pacote" nesta família de imutável
# (usado só em mensagens — nunca executado por nós)
immutable_pkg_cmd() { # immutable_pkg_cmd <pacote>
  case "$IMMUTABLE_KIND" in
    ostree)        echo "rpm-ostree install $1";;
    transactional) echo "transactional-update pkg install $1";;
    *)             echo "o mecanismo de atualização atômica da sua distro";;
  esac
}

detect_pm() {
  if detect_immutable; then
    PM=""; IMMUTABLE=1
    wn "sistema imutável (imagem atômica) — pacotes de sistema exigiriam"
    wn "$(immutable_pkg_cmd '<pacote>') + REBOOT; usando binários estáticos"
    wn "e venv em ~/.local (nenhum root necessário)."
    return
  fi
  # timeout: cinto de segurança universal — nenhum gerenciador de pacotes deve
  # poder pendurar o instalador para sempre (ex.: um wrapper que abre browser
  # e trava esperando algo que nunca chega). Vale p/ toda distro, não só ostree.
  local T="timeout ${SFS_PM_TIMEOUT:-300}"
  if   has apt-get; then PM=apt;    INSTALL="$T sudo apt-get install -y"
  elif has dnf;     then PM=dnf;    INSTALL="$T sudo dnf install -y"
  elif has pacman;  then PM=pacman; INSTALL="$T sudo pacman -S --noconfirm"
  elif has zypper;  then PM=zypper; INSTALL="$T sudo zypper install -y"
  else PM=""; fi
}
# nome do pacote por distro (var indireta)
pkg() {
  local key="$1"
  case "$key:$PM" in
    fd:apt) echo fd-find;;  fd:*) echo fd;;
    poppler:apt|poppler:dnf) echo poppler-utils;;
    poppler:pacman) echo poppler;;  poppler:zypper) echo poppler-tools;;
    ripgrep:*) echo ripgrep;;
    pandoc:*) echo pandoc;;
    rga:pacman) echo ripgrep-all;;  rga:*) echo ripgrep-all;;
    pyside6:apt) echo python3-pyside6;;   pyside6:dnf) echo python3-pyside6;;
    pyside6:pacman) echo pyside6;;
    pyside6:zypper)
      # Tumbleweed nomeia com o prefixo de versão do python3 do sistema
      # (ex.: python313-pyside6) — "python3-PySide6" nunca existiu no repo.
      local pv; pv="$(python3 -c 'import sys; print("%d%d" % sys.version_info[:2])' 2>/dev/null)"
      if [ -n "$pv" ]; then echo "python${pv}-pyside6"; else echo "python3-pyside6"; fi
      ;;
    pyside6:*) echo python3-pyside6;;
    *) echo "$key";;
  esac
}

sys_install() {   # sys_install <chave-logica> <binario-p/-checar> [nome amigável]
  local key="$1" probe="$2" p; p="$(pkg "$key")"
  if has "$probe"; then ok "$probe já instalado"; return; fi
  if [ -z "$PM" ]; then wn "sem gerenciador de pacotes conhecido — instale '$p' manualmente ($(sem_de "$key") sem ele)"; return; fi
  oferta "$key" "${3:-$p}" "$(via_pacote "$p")" n "${INSTALL#timeout * } $p" || return 0
  c "Instalando $p (via $PM)…"
  if $INSTALL "$p"; then ok "$p instalado"; else wn "falhou instalar $p — siga sem ele"; fi
}

# o repositório desta distro conhece o pacote? (evita tentar instalar em vão)
pkg_exists() {
  case "$PM" in
    apt)    apt-cache show "$1" >/dev/null 2>&1;;
    dnf)    dnf -q info "$1" >/dev/null 2>&1;;
    pacman) pacman -Si "$1" >/dev/null 2>&1;;
    zypper) zypper -q info "$1" >/dev/null 2>&1;;
    *)      return 1;;
  esac
}

# -------------------------------------------------- explicar antes de instalar
# 09/12/2026 (pedido do Rodrigo): "baixar as dependências faltantes caso o
# usuário precise e concorde, sempre explicando o motivo e a função". Cada item
# que FALTA é apresentado com: para que serve, o que acontece sem ele, e como
# entra (download sem senha em ~/.local, ou pacote do sistema com sudo). Só
# instala com o sim da pessoa; o que ela recusar sai no resumo final, com o
# efeito e o comando para instalar depois.
papel_de() {
  case "$1" in
    ripgrep) echo "lê o conteúdo dos arquivos em paralelo: é o motor da busca por texto";;
    fd)      echo "percorre as pastas em paralelo: é o motor da busca por nome";;
    poppler) echo "extrai o texto dos PDFs (pdftotext) para o modo documentos";;
    rga)     echo "procura dentro de documentos: PDF, docx, epub, odt, zip";;
    pandoc)  echo "converte docx, epub, odt e html em texto para o modo documentos";;
    pyside6) echo "biblioteca da janela (Qt); a linha de comando (sfs) funciona sem ela";;
    xcb)     echo "biblioteca do X11 que o Qt 6.5 ou mais novo exige para abrir a janela";;
    gl)      echo "biblioteca gráfica (OpenGL) que o PySide6 carrega ao abrir";;
    venv)    echo "ambiente Python isolado (ensurepip): instala o PySide6 sem mexer no Python do sistema";;
  esac
}
sem_de() {
  case "$1" in
    ripgrep) echo "a busca por conteúdo usa um substituto em Python: mesmo resultado, bem mais devagar";;
    fd)      echo "a busca por nome usa um substituto em Python: mesmo resultado, bem mais devagar";;
    poppler) echo "o modo documentos não lê PDF";;
    rga)     echo "o modo documentos (procurar dentro de PDF, docx, epub, zip) fica indisponível";;
    pandoc)  echo "docx, epub e odt ficam de fora do modo documentos; PDF e zip continuam";;
    pyside6) echo "a janela não abre; a busca continua pela linha de comando (sfs)";;
    xcb)     echo "numa sessão X11 a janela não abre (\"could not load the Qt platform plugin xcb\"); no Wayland não faz falta";;
    gl)      echo "o PySide6 não carrega e a janela não abre";;
    venv)    echo "não dá para criar o ambiente do PySide6, e a janela não abre";;
  esac
}
# como o item entra, dito em português claro (o sudo sempre com o porquê)
via_pacote() { # via_pacote <pacote>
  echo "pacote '$1' do sistema ($PM): pede a sua senha de administrador (sudo), porque instala fora da sua pasta pessoal"
}
via_download() { # via_download <tamanho aproximado>
  echo "download do binário oficial (~$1) para ~/.local, sem senha e sem tocar no sistema"
}

RECUSADOS=()   # "nome|efeito|como instalar depois"
# oferta <chave> <nome> <como> [padrao_sem_tty: y|n]  → 0 = instalar
oferta() {
  local key="$1" nome="$2" como="$3"
  echo
  printf "  \033[1m%s\033[0m não está instalado\n" "$nome"
  printf "    para que serve: %s\n" "$(papel_de "$key")"
  printf "    sem ele:        %s\n" "$(sem_de "$key")"
  printf "    como entra:     %s\n" "$como"
  if ask "Instalar $nome?" "${4:-y}"; then return 0; fi
  RECUSADOS+=("$nome|$(sem_de "$key")|${5:-rode o instalador de novo e responda sim}")
  wn "$nome: não instalado, a seu pedido"
  return 1
}

# diagnóstico: o que já existe e o que falta, antes de qualquer pergunta
diagnostico() {
  c "O que o Sombrero File Search usa, nesta máquina:"
  linha() { # linha <presente 0|1> <nome> <chave>
    if [ "$1" = 1 ]; then printf "  \033[32m✓\033[0m %-14s %s\n" "$2" "$(papel_de "$3")"
    else printf "  \033[33m·\033[0m %-14s %s  \033[33m(falta)\033[0m\n" "$2" "$(papel_de "$3")"; fi
  }
  local t
  engine_present rg && t=1 || t=0; linha $t "ripgrep" ripgrep
  { engine_present fd || has fdfind; } && t=1 || t=0; linha $t "fd" fd
  has pdftotext && t=1 || t=0; linha $t "pdftotext" poppler
  engine_present rga && t=1 || t=0; linha $t "ripgrep-all" rga
  engine_present pandoc && t=1 || t=0; linha $t "pandoc" pandoc
  { python3 -c "import PySide6" >/dev/null 2>&1 \
    || { [ -x "$PREFIX/venv/bin/python" ] && "$PREFIX/venv/bin/python" -c "import PySide6" >/dev/null 2>&1; }; } \
    && t=1 || t=0; linha $t "PySide6" pyside6
  echo "  Para cada item que falta eu explico para que serve e pergunto antes de instalar."
  echo "  O app em si vai para ~/.local, sem senha."
}

# -------------------------------------------------- binário estático (rga/pandoc)
dl() { # dl <url> <destino>
  if has curl; then curl -fsSL --retry 3 "$1" -o "$2"
  elif has wget; then wget -qO "$2" "$1"
  else er "preciso de curl ou wget"; return 1; fi
}

# true se o binário já está no PATH OU já foi instalado por nós em $PREFIX/bin.
# Reexecutar o instalador não deve rebaixar ~150 MB de binários estáticos só
# porque $PREFIX/bin ainda não entrou no PATH desta sessão (aviso do próprio
# script, no fim da instalação).
engine_present() { has "$1" || [ -x "$PREFIX/bin/$1" ]; }

# baixa um .tar.gz e instala UM binário (nome = $2) em $PREFIX/bin + symlink em $BIN
dl_tar() { # dl_tar <url> <binario>
  local url="$1" bin="$2" tmp f
  tmp="$(mktemp -d)"
  if dl "$url" "$tmp/a.tgz" && tar xzf "$tmp/a.tgz" -C "$tmp" --no-same-owner; then
    f="$(find "$tmp" -type f -name "$bin" | head -1)"
    if [ -n "$f" ]; then
      install -m755 "$f" "$PREFIX/bin/$bin"
      ln -sf "$PREFIX/bin/$bin" "$BIN/$bin"
      rm -rf "$tmp"; return 0
    fi
  fi
  rm -rf "$tmp"; return 1
}

# rg/fd como binário estático — mesmo padrão de install_rga/install_pandoc.
# "espaço de usuário primeiro": roda em QUALQUER distro sem pedir root, e é o
# que evita cair no gerenciador de pacotes (o ponto que travava no Bazzite).
install_static_engines() {
  mkdir -p "$PREFIX/bin"
  local rgv="15.2.0" fdv="v10.4.2"
  if [ "$ARCH" != "x86_64" ]; then
    wn "rg/fd: binário pronto só p/ x86_64 (seu: $ARCH) — usando o gerenciador de pacotes."
    sys_install ripgrep rg "ripgrep (rg)"
    sys_install fd "$(has fdfind && echo fdfind || echo fd)" "fd"
    return
  fi
  if engine_present rg; then ok "rg já presente"
  elif oferta ripgrep "ripgrep (rg)" "$(via_download "2 MB")"; then
    c "Baixando rg $rgv (binário estático, sem root)…"
    dl_tar "https://github.com/BurntSushi/ripgrep/releases/download/$rgv/ripgrep-$rgv-x86_64-unknown-linux-musl.tar.gz" rg \
      && ok "rg instalado" || wn "download do rg falhou — busca de conteúdo cai no fallback Python"
  fi
  if engine_present fd; then ok "fd já presente"
  elif oferta fd "fd" "$(via_download "1 MB")"; then
    c "Baixando fd $fdv (binário estático, sem root)…"
    dl_tar "https://github.com/sharkdp/fd/releases/download/$fdv/fd-$fdv-x86_64-unknown-linux-musl.tar.gz" fd \
      && ok "fd instalado" || wn "download do fd falhou — busca por nome cai no fallback Python"
  fi
  if [ "$IMMUTABLE" = 1 ]; then wn "alternativa via sistema (exige reboot): $(immutable_pkg_cmd 'ripgrep fd')"; fi
}

sha256_ok() { # sha256_ok <arquivo> <sha256 esperado>
  local h
  if has sha256sum; then h="$(sha256sum "$1" | cut -d' ' -f1)"
  else h="$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$1")"; fi
  [ "$h" = "$2" ] || { er "sha256 não confere: $(basename "$1")"; return 1; }
}

install_rga() {
  mkdir -p "$PREFIX/bin"
  if engine_present rga; then ok "rga já presente"; return; fi
  if [ "$ARCH" != "x86_64" ]; then
    wn "rga: binário pronto só p/ x86_64 (seu: $ARCH). Instale 'ripgrep-all' pelo gerenciador."
    sys_install rga rga "ripgrep-all (rga)"; return
  fi
  oferta rga "ripgrep-all (rga)" "$(via_download "10 MB"), conferido por sha256" || return 0
  local v="v0.10.10"   # manter em sincronia com packaging/build_deb.sh e build_appimage.sh
  local url="https://github.com/phiresky/ripgrep-all/releases/download/$v/ripgrep_all-$v-x86_64-unknown-linux-musl.tar.gz"
  # sha256 fixado (28/09/2026): o mesmo que os pacotes conferem — um tarball
  # trocado na origem não vira binário no PATH de ninguém
  local sha="a969c25b182ac84aa672518313b5f741091decf7d93d03a020bcfe517b9ff4e8"
  c "Baixando ripgrep-all $v (estático)…"
  local tmp d; tmp="$(mktemp -d)"
  # cadeia inteira na condição do if (como dl_tar): sob `set -e`, um tar/find/install
  # solto no corpo do then aborta o instalador inteiro num download truncado — aqui
  # uma falha em qualquer etapa só cai no wn de aviso, sem derrubar o script.
  if dl "$url" "$tmp/rga.tgz" \
    && sha256_ok "$tmp/rga.tgz" "$sha" \
    && tar xzf "$tmp/rga.tgz" -C "$tmp" --no-same-owner \
    && d="$(find "$tmp" -maxdepth 1 -type d -name 'ripgrep_all-*')" \
    && [ -n "$d" ] \
    && install -m755 "$d/rga" "$d/rga-preproc" "$PREFIX/bin/"; then
    ln -sf "$PREFIX/bin/rga" "$BIN/rga"; ln -sf "$PREFIX/bin/rga-preproc" "$BIN/rga-preproc"
    ok "rga instalado em $PREFIX/bin (+ symlink em $BIN)"
  else
    wn "download/extração do rga falhou — modo documentos ficará indisponível"
  fi
  rm -rf "$tmp"
}

install_pandoc() {
  if engine_present pandoc; then ok "pandoc já presente"; return; fi
  local amd; case "$ARCH" in x86_64) amd=amd64;; aarch64|arm64) amd=arm64;; *) amd="";; esac
  if [ -z "$amd" ]; then wn "pandoc: arquitetura $ARCH sem binário pronto — docx/epub ficam de fora"; return; fi
  oferta pandoc "pandoc" "$(via_download "35 MB")" || return 0
  local v="3.10"
  local url="https://github.com/jgm/pandoc/releases/download/$v/pandoc-$v-linux-$amd.tar.gz"
  c "Baixando pandoc $v (estático, p/ docx/epub/odt)…"
  local tmp f; tmp="$(mktemp -d)"
  if dl "$url" "$tmp/p.tgz" \
    && tar xzf "$tmp/p.tgz" -C "$tmp" --no-same-owner \
    && f="$(find "$tmp" -type f -name pandoc)" \
    && [ -n "$f" ] \
    && install -m755 "$f" "$PREFIX/bin/pandoc"; then
    ln -sf "$PREFIX/bin/pandoc" "$BIN/pandoc"
    ok "pandoc instalado (docx/epub/odt/html cobertos)"
  else
    wn "download/extração do pandoc falhou — só PDF/zip no modo documentos"
  fi
  rm -rf "$tmp"
}

# -------------------------------------------------- Python + PySide6
PYBIN=""

# Qt >= 6.5 (o PySide6 do pip) exige a libxcb-cursor do SISTEMA p/ abrir em X11 —
# o pip não empacota libs de sistema. Sem ela a GUI aborta no arranque com
# "Could not load the Qt platform plugin xcb". Pacotes da distro (python3-pyside6
# etc.) puxam-na por dependência; o caminho do venv precisa garantir na mão.
ensure_qt_xcb() {
  # grep SEM -q: com pipefail, o -q sai no 1º match e o SIGPIPE no ldconfig
  # derruba o pipeline — a lib presente pareceria ausente
  ldconfig -p 2>/dev/null | grep 'libxcb-cursor\.so\.0' >/dev/null && return 0
  if [ -z "$PM" ]; then
    if [ "$IMMUTABLE" = 1 ]; then
      wn "libxcb-cursor ausente — só falta se você abrir em X11 (Wayland não precisa dela)."
      wn "em sistema imutável só entra via '$(immutable_pkg_cmd xcb-util-cursor)' + REBOOT — não faço isso por você."
    else
      wn "libxcb-cursor ausente — sem ela a GUI não abre em X11; instale pela sua distro"
    fi
    return 1
  fi
  local p; case "$PM" in
    dnf|pacman) p=xcb-util-cursor;;
    *)          p=libxcb-cursor0;;      # apt/zypper
  esac
  if [ -n "${WAYLAND_DISPLAY:-}" ] && [ -z "${DISPLAY:-}" ]; then
    wn "libxcb-cursor ausente — sessão Wayland pura não precisa dela; se um dia usar X11, instale '$p'"
    return 0
  fi
  oferta xcb "libxcb-cursor" "$(via_pacote "$p")" n "${INSTALL#timeout * } $p" || return 1
  c "Instalando $p (plugin xcb do Qt p/ a GUI)…"
  if $INSTALL "$p"; then ok "$p instalado"; else wn "falhou instalar $p — a GUI pode não abrir em X11"; fi
}

# O PySide6 carrega a libGL.so.1 já no `import`, mesmo sem abrir janela: imagem
# mínima (cloud, contêiner) não a tem e a GUI morre com ImportError — visto em
# Debian 12 e Ubuntu 20.04 cloud na matriz de VMs (09/09/2026). Mesma política
# do xcb: garantir pela distro quando dá, avisar quando não dá.
ensure_qt_gl() {
  ldconfig -p 2>/dev/null | grep 'libGL\.so\.1' >/dev/null && return 0
  if [ -z "$PM" ]; then
    wn "libGL.so.1 ausente — sem ela o PySide6 não importa e a GUI não abre; instale pela sua distro"
    return 1
  fi
  local p; case "$PM" in
    dnf)    p=mesa-libGL;;
    pacman) p=libglvnd;;
    zypper) p=Mesa-libGL1;;
    *)      p=libgl1;;               # apt
  esac
  oferta gl "libGL" "$(via_pacote "$p")" n "${INSTALL#timeout * } $p" || return 1
  c "Instalando $p (libGL p/ o PySide6 da GUI)…"
  if $INSTALL "$p"; then ok "$p instalado"; else wn "falhou instalar $p — a GUI pode não abrir"; fi
}

# venv de verdade exige o ensurepip, que em Debian/Mint vem em pacote SEPARADO
# (python3.X-venv). Atenção: `python3 -m venv --help` funciona mesmo SEM ele, e o
# binário `python3` sempre existe — nenhum dos dois serve de teste. Quem falta é o
# ensurepip, então é ele que checamos.
ensure_venv_pkg() {
  python3 -c "import ensurepip" >/dev/null 2>&1 && return 0
  if [ -z "$PM" ]; then
    wn "ensurepip ausente e sem gerenciador de pacotes — instale o venv da sua distro"; return 1
  fi
  local pv; pv="$(python3 -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null || true)"
  oferta venv "python${pv}-venv" "$(via_pacote "python${pv:-3}-venv")" n "${INSTALL#timeout * } python${pv:-3}-venv" || return 1
  c "Instalando suporte a venv (ensurepip ausente)…"
  local p                                  # $pv já vem como "3.12" -> python3.12-venv
  for p in ${pv:+"python$pv-venv"} python3-venv; do
    pkg_exists "$p" || continue
    $INSTALL "$p" || continue
    if python3 -c "import ensurepip" >/dev/null 2>&1; then ok "$p instalado"; return 0; fi
  done
  wn "não consegui habilitar o venv — instale manualmente (ex.: python$pv-venv)"; return 1
}

setup_python() {
  if python3 -c "import PySide6" >/dev/null 2>&1; then
    PYBIN="$(command -v python3)"; ok "PySide6 do sistema OK"; return
  fi
  # tenta o pacote PySide6 da distro (traz QtMultimedia p/ o player).
  # Nem toda distro tem: Ubuntu noble/Mint 22.x só empacotam PySide2 (Qt5) — aí
  # nem tentamos, pra não poluir a saída com um erro esperado, e vamos de venv.
  # (recusa no prompt ≠ pacote inexistente: cada caso tem sua mensagem)
  if [ -n "$PM" ] && ! pkg_exists "$(pkg pyside6)"; then
    wn "$(pkg pyside6) não existe no repositório desta distro — usando venv."
  elif [ -n "$PM" ]; then
    if oferta pyside6 "PySide6 (pela distro)" \
         "$(via_pacote "$(pkg pyside6)"); se recusar, ofereço o download em ambiente próprio, sem senha" n; then
      $INSTALL "$(pkg pyside6)" || true
      if python3 -c "import PySide6" >/dev/null 2>&1; then
        PYBIN="$(command -v python3)"; ok "PySide6 do sistema OK"; return
      fi
      wn "PySide6 do sistema não ficou disponível — caindo para venv."
    else
      unset 'RECUSADOS[${#RECUSADOS[@]}-1]'   # ainda há a oferta do venv logo abaixo
    fi
  fi
  # venv anterior que já funciona: reaproveita (re-rodar o instalador não deve
  # rebaixar ~250 MB de PySide6 à toa)
  if [ -x "$PREFIX/venv/bin/python" ] && "$PREFIX/venv/bin/python" -c "import PySide6" >/dev/null 2>&1; then
    ensure_qt_xcb || true; ensure_qt_gl || true
    PYBIN="$PREFIX/venv/bin/python"; ok "venv com PySide6 já existe — reaproveitado"; return
  fi
  if ! oferta pyside6 "PySide6" "download pelo pip (~100 MB) para um ambiente Python próprio em $PREFIX/venv, sem senha e sem tocar no Python do sistema" y; then
    PYBIN="$(command -v python3)"; return 0
  fi
  ensure_qt_xcb || true            # PySide6 do pip: garante o xcb do sistema (GUI)
  ensure_qt_gl || true             # ... e a libGL, que o import do PySide6 exige
  c "Criando ambiente próprio (venv) com PySide6…"
  ensure_venv_pkg || true
  if ! python3 -c "import ensurepip" >/dev/null 2>&1; then
    wn "sem o suporte a venv não dá para instalar o PySide6: a janela fica indisponível, a linha de comando (sfs) funciona"
    PYBIN="$(command -v python3)"; return 0
  fi
  rm -rf "$PREFIX/venv"            # só aqui: venv ausente ou quebrado (ex.: sem ensurepip)
  python3 -m venv "$PREFIX/venv"
  "$PREFIX/venv/bin/pip" install --upgrade pip >/dev/null
  c "Instalando PySide6 no venv (pode baixar ~100 MB)…"
  "$PREFIX/venv/bin/pip" install PySide6
  PYBIN="$PREFIX/venv/bin/python"; ok "PySide6 instalado no venv"
}

# -------------------------------------------------- copiar app + lançadores
install_app() {
  local gui=1
  "$PYBIN" -c "import PySide6" >/dev/null 2>&1 || gui=0
  mkdir -p "$PREFIX/lfs" "$PREFIX/assets" "$BIN" "$APPDIR"
  cp -f "$SRC/lfs/"*.py "$PREFIX/lfs/"
  cp -f "$SRC/assets/"* "$PREFIX/assets/" 2>/dev/null || true
  rm -rf "$PREFIX/lfs/__pycache__"     # .pyc velho de um módulo removido confunde

  # Carimbo da build. O app instalado é uma CÓPIA: sem isto, nada na tela
  # distingue a versão de hoje da de semana passada, e "isso não existe no
  # programa" vira uma sessão inteira de depuração de um recurso que já estava
  # pronto. O título da janela mostra o que este arquivo diz.
  ver=""
  if git -C "$SRC" rev-parse --short HEAD >/dev/null 2>&1; then
    ver="$(git -C "$SRC" rev-parse --short HEAD)"
    [ -n "$(git -C "$SRC" status --porcelain 2>/dev/null)" ] && ver="$ver+"
    ver="$ver ($(git -C "$SRC" log -1 --format=%cs 2>/dev/null))"
  elif [ -f "$SRC/VERSION" ] && ! grep -q '^\$Format' "$SRC/VERSION"; then
    ver="$(head -n1 "$SRC/VERSION")"   # tarball da release: o git archive já carimbou o commit
  else
    ver="$(date +%Y-%m-%d)"            # tarball sem git: ao menos a data
  fi
  printf '%s\n' "$ver" > "$PREFIX/VERSION"
  ok "build instalada: $ver"

  cat > "$BIN/$APP" <<EOF
#!/usr/bin/env bash
# Lançador do Sombrero File Search (gerado pelo install.sh)
export PATH="$PREFIX/bin:\$PATH"    # acha rga/pandoc empacotados
exec "$PYBIN" "$PREFIX/lfs/app.py" "\$@"
EOF
  chmod +x "$BIN/$APP"
  ln -sf "$PREFIX/lfs/cli.py" "$BIN/$APP-cli" 2>/dev/null || true

  # CLI standalone (com o python certo). Comando novo: 'sfs' (Sombrero File
  # Search). Mantemos 'lfs' como ALIAS — muda o nome, não a memória muscular de
  # quem já usa o comando em scripts e no dia a dia.
  cat > "$BIN/sfs" <<EOF
#!/usr/bin/env bash
export PATH="$PREFIX/bin:\$PATH"
exec "$PYBIN" "$PREFIX/lfs/cli.py" "\$@"
EOF
  chmod +x "$BIN/sfs"
  ln -sf "$BIN/sfs" "$BIN/lfs"          # alias de compatibilidade

  # limpa lançadores/atalho do nome antigo, pra não ficar entrada duplicada no
  # menu nem um binário obsoleto no PATH apontando para o PREFIX que já movemos.
  rm -f "$BIN/$OLD_APP" "$BIN/$OLD_APP-cli" "$APPDIR/$OLD_APP.desktop" 2>/dev/null || true
  for sz in 48 64 128 256; do rm -f "$ICONS/${sz}x${sz}/apps/$OLD_APP.png" 2>/dev/null || true; done
  rm -f "$ICONS/scalable/apps/$OLD_APP.svg" 2>/dev/null || true

  ok "app em $PREFIX  ·  lançadores: $BIN/$APP  ·  CLI: $BIN/sfs (alias: lfs)"

  # ícones no tema hicolor
  for sz in 48 64 128 256; do
    if [ -f "$SRC/assets/icon_$sz.png" ]; then
      mkdir -p "$ICONS/${sz}x${sz}/apps"
      cp -f "$SRC/assets/icon_$sz.png" "$ICONS/${sz}x${sz}/apps/$APP.png"
    fi
  done
  [ -f "$SRC/assets/icon.svg" ] && { mkdir -p "$ICONS/scalable/apps"; cp -f "$SRC/assets/icon.svg" "$ICONS/scalable/apps/$APP.svg"; }

  if [ "$gui" = 0 ]; then
    rm -f "$APPDIR/$APP.desktop" "$BIN/$APP"
    wn "sem PySide6: atalho de menu e lançador da janela NÃO criados (abririam e falhariam); a CLI 'sfs' está pronta"
    return 0
  fi
  cat > "$APPDIR/$APP.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Sombrero File Search
GenericName=Busca de arquivos
Comment=Busca ampla de arquivos: nome, conteúdo, booleano e dentro de documentos
Exec=$BIN/$APP %F
Icon=$APP
Terminal=false
Categories=Utility;System;FileTools;
Keywords=busca;search;grep;ripgrep;arquivos;conteudo;pdf;booleano;
StartupNotify=true
EOF
  has update-desktop-database && update-desktop-database "$APPDIR" >/dev/null 2>&1 || true
  has gtk-update-icon-cache && gtk-update-icon-cache -f -t "$ICONS" >/dev/null 2>&1 || true
  ok "atalho de menu instalado (Sombrero File Search)"
}

# ============================================================ fluxo
c "== Sombrero File Search — instalador =="
echo "  destino: $PREFIX"
echo "  arch:    $ARCH"
detect_pm; [ -n "$PM" ] && echo "  pacotes: $PM" || wn "gerenciador de pacotes não detectado"
echo

DEPS_OK=1
if [ "$APP_ONLY" = 1 ]; then DEPS_OK=0; ok "--app-only: dependências não são tocadas"
else diagnostico; fi
echo

if [ "$DEPS_OK" = 1 ]; then
c "[1/5] Motores de busca (ripgrep, fd) + poppler"
install_static_engines
sys_install poppler pdftotext
echo
c "[2/5] ripgrep-all (busca dentro de documentos)"
install_rga
echo
c "[3/5] pandoc (docx/epub/odt)"
install_pandoc
echo
fi   # fim do bloco de dependências (DEPS_OK)

c "[4/5] Python + PySide6 (GUI)"
setup_python
echo
c "[5/5] Instalando o aplicativo"
install_app
echo
if [ "${#RECUSADOS[@]}" -gt 0 ]; then
  c "Ficaram de fora, a seu pedido:"
  for r in "${RECUSADOS[@]}"; do
    IFS='|' read -r n e d <<<"$r"
    printf "  · %s — %s\n      para instalar depois: %s\n" "$n" "$e" "$d"
  done
  echo
fi
c "== Pronto! =="
[ -x "$BIN/$APP" ] && echo "  GUI : abra 'Sombrero File Search' no menu, ou rode:  $APP"
echo "  CLI : sfs ~/pasta -c \"texto\"   |   sfs ~/docs -n '*.pdf' -c laudo --docs   (alias: lfs)"
case ":$PATH:" in *":$BIN:"*) : ;; *) wn "adicione ao PATH:  export PATH=\"$BIN:\$PATH\"";; esac
