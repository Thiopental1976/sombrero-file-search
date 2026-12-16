#!/usr/bin/env python3
"""Números e asterisco sumiam da janela em distro sem Ubuntu/Noto Sans (16/12/2026).

O AppImage traz a Twemoji Mozilla, que tem 0-9, * e # em branco (base das teclas
de emoji). Ela vinha na lista de fontes antes da do sistema: numa máquina só com
a DejaVu, "v1.5.0" aparecia como "v . .". Aqui o fontconfig só enxerga a DejaVu,
a Twemoji entra como no AppImage, e cada caractere é desenhado de verdade.

Precisa do PySide6, da DejaVu Sans e da Twemoji (a do sistema de build, em
~/.cache/lfs-appimage, ou SFS_TWEMOJI=/caminho). Sem elas o teste avisa e pula.
    ~/.local/share/sombrero-file-search/venv/bin/python tests/test_numeros_sem_fonte_2026_12_16.py
"""
from __future__ import annotations
import glob, os, sys, tempfile

if sys.platform == "win32":
    print("pulado: no Windows não há fonte de emoji nossa"); sys.exit(0)
DEJAVU = next((d for d in ("/usr/share/fonts/truetype/dejavu", "/usr/share/fonts/TTF",
                           "/usr/share/fonts/dejavu-sans-fonts")
               if os.path.exists(os.path.join(d, "DejaVuSans.ttf"))), None)
TWEMOJI = os.environ.get("SFS_TWEMOJI") or next(iter(sorted(glob.glob(
    os.path.expanduser("~/.cache/lfs-appimage/TwemojiMozilla-*.ttf")))), None)
if not DEJAVU or not TWEMOJI:
    print("pulado: falta a DejaVu Sans ou a Twemoji Mozilla"); sys.exit(0)

tmp = tempfile.mkdtemp(prefix="sfs-test-fonte-")
conf = os.path.join(tmp, "fonts.conf")
with open(conf, "w") as f:
    f.write('<?xml version="1.0"?><!DOCTYPE fontconfig SYSTEM "fonts.dtd"><fontconfig>'
            f"<dir>{DEJAVU}</dir><cachedir>{tmp}/cache</cachedir></fontconfig>")
os.environ.update(FONTCONFIG_FILE=conf, XDG_CONFIG_HOME=os.path.join(tmp, "config"),
                  QT_QPA_PLATFORM="offscreen")
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "lfs"))

from PySide6.QtGui import QFontDatabase
from PySide6.QtWidgets import QApplication, QLabel
import app as A

falhas = []
def ok(cond, msg):
    print(("ok  " if cond else "FALHOU: ") + "  " + msg)
    if not cond:
        falhas.append(msg)

qa = QApplication.instance() or QApplication([])
ok(QFontDatabase.addApplicationFont(TWEMOJI) >= 0, "Twemoji registrada como no AppImage")
fams = QFontDatabase.families()
ok(not {"Inter", "Segoe UI", "Ubuntu", "Noto Sans"} & set(fams),
   f"cenário: nenhuma das fontes preferidas existe ({', '.join(fams)})")

def tinta(texto, fonte=None, folha=None) -> int:
    """Pixels que diferem do fundo no rótulo desenhado."""
    r = QLabel(texto)
    r.setStyleSheet(folha or "")
    if fonte is not None:
        r.setFont(fonte)
    r.resize(60, 40)
    img = r.grab().toImage()
    fundo = img.pixel(0, 0)
    return sum(img.pixel(x, y) != fundo for x in range(img.width()) for y in range(img.height()))

folha = A.build_style(A.THEMES["dark"])
for nome, kw in (("folha de estilo", dict(folha=folha)), ("monoespaçada", dict(fonte=A._mono()))):
    ok(tinta(" ", **kw) == 0, f"{nome}: espaço não tem tinta (a medida vale)")
    vazios = [c for c in "0123456789*#aZ" if tinta(c, **kw) == 0]
    ok(not vazios, f"{nome}: todo número, * e # aparecem; em branco: {' '.join(vazios) or 'nenhum'}")
    ok(tinta("🎉", **kw) > 0, f"{nome}: emoji em nome de arquivo continua aparecendo")

print("\ntudo ok" if not falhas else f"\n{len(falhas)} FALHA(S)")
sys.exit(1 if falhas else 0)
