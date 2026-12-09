# Sombrero File Search — Manual de uso

**Idioma:** **Português (BR)** · [English](MANUAL.md)

Buscador de arquivos **sem índice** e com resultados **ao vivo**, no espírito do
*Agent Ransack / FileLocator Pro* do Windows, mas nativo do Linux. O motor é o
**ripgrep** (`rg`) para conteúdo e o **fd** para nome, com fallback em Python puro
quando não há binários. Roda em qualquer distro.

> **O fallback é bem mais lento na busca por conteúdo.** Ele acha os mesmos arquivos, mas lê
> cada um em Python: uma busca por conteúdo em `/usr/share` (104 mil arquivos, 3,0 GB, cache
> quente, i7-7700HQ + NVMe) levou **≈1,6 s com o `rg` e ≈22 s com o fallback** (≈14×). Em disco
> mecânico frio a diferença cai, porque o gargalo passa a ser o disco. O fallback também não
> acha arquivos UTF-16/UTF-32 com BOM, que o `rg` acha. A CLI diz na primeira linha qual motor
> rodou (`# engine: rg=… fd=…`); se aparecer o fallback ali, instale `ripgrep` e `fd` (ou rode
> `./install.sh`). O `.deb` recomenda os dois e o AppImage já os traz embutidos.

Duas caras, o mesmo motor:

- **GUI** — `sombrero-file-search` (ou pelo menu, *Sombrero File Search*).
- **CLI** — `sfs`, feita para scripts e pipelines (`| xargs`, `| wc`, `| fzf`).

O que a GUI acha, a CLI acha igual: são a mesma engine.

**Idioma da interface.** O inglês é a língua-fonte e o fallback de todo locale que não
seja português, então a GUI sai em inglês a menos que o sistema esteja em português; a
CLI é só em inglês. Para forçar, independentemente do locale:
`SFS_LANG=en sombrero-file-search` ou `SFS_LANG=pt sombrero-file-search`.

---

## 1. Conceitos que valem para as duas interfaces

**Busca por NOME.** O termo é *contido* no nome: `rotina` acha `exames de rotina.txt`.
Se você usar curingas de glob (`*`, `?`, `[`), eles valem como digitados: `*.pdf`,
`IMG_????.jpg`, `[Rr]elatorio*`. Vários padrões separados por vírgula funcionam como
**OU**: `nota,*.txt` acha o que casa com qualquer um dos dois.

**Busca por CONTEÚDO.** Texto ou expressão regular que o arquivo precisa conter. O
resultado mostra a linha casada (a GUI destaca o trecho; a CLI imprime `arquivo:linha:texto`).

**Busca BOOLEANA de conteúdo.** `(A OR B) AND C NOT D`. Aceita as formas curtas
`|` `&` `!` e `"aspas"` para frases exatas. Precedência: `NOT` > `AND` > `OR`,
com parênteses para agrupar. Resolve por **conjuntos de arquivos** (usa `rg -l`
por termo e combina), então é rápida mesmo em acervos grandes.
Exemplo real: `(laudo OR relatório) AND paciente NOT rascunho`.

**Dentro de documentos.** Com o modo *docs* liga o [ripgrep-all](https://github.com/phiresky/ripgrep-all)
(`rga`), que busca **dentro** de PDF, docx, epub, odt e zip. O `rga` vem embutido
em todos os canais (AppImage, .deb, `install.sh`). docx, odt e epub o próprio Sombrero lê,
sem programa extra; PDF precisa do `pdftotext` (pacote `poppler-utils`, que o .deb puxa);
o `pandoc`, se instalado, acrescenta os formatos raros (fb2, ipynb, html).

**Filtros** (valem para nome, conteúdo e booleano):

| filtro | o que faz |
|---|---|
| tamanho mínimo | só arquivos ≥ N (`10M`, `1G`, `500K`, ou bytes) |
| últimos N dias | modificados nos últimos N dias |
| sensível a caixa | por padrão a busca **ignora** a caixa; ligue para diferenciar |
| palavra inteira | `nota` não casa `anotação` |
| ocultos | inclui arquivos/pastas que começam com `.` |
| respeitar `.gitignore` | pula o que o `.gitignore` esconde |
| não cruzar montagens | não desce para dentro de outros discos montados |
| regex no nome | trata o termo de nome como regex, não glob |

**Não cruzar montagens** (`--one-file-system`) é útil para buscar só no disco atual
sem entrar em pendrives/HDs externos montados debaixo da pasta.

**Snapshots: árvore viva primeiro, snapshots só se faltar.** Timeshift, snapper, ZFS,
shadow copies do Samba e implantações ostree são cópias do sistema que podem multiplicar
a varredura por dez, então ficam podados enquanto a árvore viva é varrida. Se uma pasta
que você digitou voltar vazia, a busca se estende sozinha às árvores de snapshot
debaixo dela e avisa; os resultados de lá vêm marcados (tooltip na GUI, `snapshot` nas
exportações e no `--json`). Cópias idênticas — mesmo arquivo, ou mesmo caminho + tamanho
+ mtime entre a árvore viva e um snapshot — colapsam numa linha só, cópia viva na frente,
com "+N cópias". *Incluir snapshots* / `--snapshots` estende sem esperar o resultado
vazio. Estender por nome é barato; por conteúdo é ler cada snapshot inteiro.

---

## 2. A GUI

### O formulário
No topo você tem os campos **Nome** e **Conteúdo**, o campo **Em** (pastas onde
buscar, separadas por `;`) e os botões de filtro. **Buscar** dispara; **Cancelar**
interrompe (a busca é ao vivo — a tabela cresce enquanto roda).

### Resultados e preview
A tabela lista *Arquivo · Pasta · Tamanho · Modificado · Trechos*. Clique numa
coluna para ordenar. O painel de pré-visualização mostra:

- **Imagens** — miniatura, ajustada ao painel (retrato aproveita a altura).
- **Áudio/vídeo** — player com transporte (⏮ ▶/⏸ ⏭), barra de posição e navegação
  entre as mídias dos resultados.
- **Texto/código** — as linhas casadas, com o trecho **destacado**.

O painel fica à **direita** da lista, que assim tem a altura inteira da janela;
numa janela **em pé** (monitor em retrato, ou meia tela) ele vai para o rodapé
sozinho. Arraste a divisória para dimensioná-lo (num ultrawide pode tomar metade
da tela); a largura é lembrada separadamente para cada posição. O botão
**Pré-visualização** (ou `Alt+P`, ou o `×` do painel, ou arrastar a divisória
até fechar) desliga o painel para quem só quer a lista — desligado, nada é lido
do disco para ele. A lista de discos também tem divisória: puxe para ver mais
linhas de uma vez; o padrão é rolar em 7.

### Abas de busca *(F5)*
Cada aba é uma busca independente: seu próprio formulário e seus próprios resultados.
Trocar de aba devolve o formulário **daquela** busca — você nunca olha resultados de
uma busca com o formulário de outra na frente.

**Várias buscas ao mesmo tempo.** Dispare uma busca, abra uma aba nova (`Ctrl+N`) e dispare
outra. Cada disco atende uma busca por vez, na ordem em que foram disparadas, e passa para a
seguinte **assim que termina a anterior** — o disco rápido não espera o lento. Enquanto um
disco está ocupado, a linha dele na narrativa fica âmbar e diz por qual busca está esperando e
a posição na fila. Cancelar uma busca que espera tira ela da fila.

| atalho | ação |
|---|---|
| `Enter` | dispara a busca (de qualquer campo de busca) |
| `Esc` | cancela a busca em andamento; sem busca, limpa o filtro dos resultados |
| `↑` / `↓` | *(no campo de nome)* percorre para trás/frente o histórico de buscas |
| `Ctrl+F` | vai para a caixa de **filtro dos resultados** |
| `Ctrl+L` | vai para o campo de **pastas** (e o seleciona) |
| `F3` / `Shift+F3` | próximo / anterior match **dentro do preview** |
| `Alt+P` | liga / desliga o painel de pré-visualização |
| `Ctrl+R` | repete a busca da aba |
| `Ctrl+N` | nova aba |
| `Ctrl+W` | fecha a aba (a última não fecha o programa — ela se esvazia) |
| `Ctrl+Enter` | busca numa **nova** aba (preserva a atual) |
| `Ctrl+S` / `Ctrl+E` | salva a busca atual / exporta os resultados |
| `Ctrl+T` | alterna tema claro / escuro |
| `Ctrl+C` / `Ctrl+Shift+C` | copia arquivo(s) selecionado(s) / copia caminho(s) |
| `Alt+Enter` | propriedades do resultado selecionado |

### Buscas salvas + histórico *(F5)*
No menu **Buscas ▾** (ao lado de *Discos*):

- **Salvar busca atual** (`Ctrl+S`) — guarda o formulário **inteiro** (não só o
  termo: pastas, filtros, tudo). Reabrir reproduz o resultado. Salvar com um nome
  que já existe **sobrescreve** no lugar.
- **Recentes** — as últimas buscas, sem duplicata (repetir sobe ao topo).
- **Remover salva** / **Limpar histórico**.

Abrir uma busca salva **abre outra aba** — não substitui a que você está vendo.

Busca salva com *incluir snapshots* marcado se comporta de outro jeito desde
setembro de 2026: a caixa não quer mais dizer "uma varredura sem poda", quer
dizer "estender sempre às árvores de snapshot depois da viva". Os arquivos são
os mesmos, agora deduplicados, com as cópias de snapshot dobradas na linha viva.

### Exportar resultados *(F5)*
**Buscas ▾ → Exportar** (`Ctrl+E`) grava o que está na tela, **na ordem em que
está** (se você ordenou por tamanho, o arquivo sai por tamanho):

- **CSV** — uma linha por trecho casado, com cabeçalho e separador `;` (abre no
  LibreOffice pt-BR com dois cliques). Colunas:
  `path;folder;name;size;modified;matches;snapshot;copies;line;text` (`snapshot` = a
  árvore de snapshot de onde o arquivo veio, vazio para a árvore viva; `copies` = cópias
  idênticas colapsadas naquela linha).
- **JSON** — um objeto por **arquivo**, com os trechos aninhados (`jq -r '.[].path'`
  continua trivial) e os mesmos campos `snapshot` / `copies`.

> **Mudança de colunas (setembro de 2026).** `snapshot` e `copies` entraram
> **antes** de `line` e `text`. Script que lê o CSV por *posição* de coluna
> precisa de ajuste; quem lê pelo nome do cabeçalho, não.

O formato é escolhido pela extensão do arquivo que você nomear (`.json` → JSON,
qualquer outra → CSV).

### Copiar arquivos *(F7)*
Selecione resultados e:

- **Arraste** para outro aplicativo/gerenciador de arquivos, ou
- **Copie** para uma pasta de destino.

Antes de copiar, o SFS faz uma **pré-checagem do destino**: espaço livre, limite de
4 GiB do FAT32, nomes ilegais para o sistema de arquivos de destino, e se a montagem
está de fato montada. Em **pendrive/removível**, a escrita é feita **em ritmo**
(sincroniza a cada 16 MiB) para não sequestrar o cache do sistema e travar a máquina —
num disco interno isso não acontece, o kernel administra bem.

> **Quando dois arquivos colapsam num.** Dois resultados são tratados como o
> mesmo arquivo quando compartilham o inode (hard link, bind mount, `rsync`
> entre snapshots) ou quando o caminho vivo, o tamanho e o segundo inteiro do
> mtime coincidem. O lado ruim, declarado: dois arquivos realmente diferentes
> no mesmo caminho vivo, com o mesmo tamanho e o mesmo segundo, colapsariam
> numa linha. Na prática é o mesmo arquivo.

> **Nunca destrói a origem.** O SFS lê e copia; jamais move, renomeia ou apaga o
> arquivo de origem. Se a cópia for cancelada, o destino parcial é removido.

> **Dispositivos MTP (celular, media players).** A escrita via MTP montado (gvfs)
> tem limitações do próprio protocolo; para esses destinos, prefira o app do
> aparelho ou `gio copy`.

### Tema
`Ctrl+T` alterna claro/escuro; a preferência fica salva.

---

## 3. A CLI — `sfs`

```
sfs [opções] PASTA [PASTA ...]
```

Uma ou mais pastas como argumento posicional; as opções dizem **o que** procurar.
Sem nenhum critério, lista tudo sob a(s) pasta(s) (como um `ls -R` com filtros).

### Opções

| opção | forma longa | o que faz |
|---|---|---|
| `-n TERMO` | `--name` | nome CONTÉM o termo; globs (`* ? [`) valem como digitados; vários separados por vírgula = OU |
| `-c TEXTO` | `--content` | texto/regex que o arquivo deve conter |
| `-b EXPR` | `--bool` | busca booleana de conteúdo: `'(A OR B) AND C NOT D'` (`| & !` e aspas) |
| `-D` | `--docs` | busca DENTRO de documentos (PDF/docx/epub/zip…) via `rga` |
| | `--name-regex` | trata o termo de `-n` como **regex** (não glob) |
| | `--content-regex` | trata o termo de `-c` como regex |
| `-i` | `--ignore-case` | ignora a caixa (já é o padrão) |
| `-s` | `--case-sensitive` | diferencia maiúsculas/minúsculas |
| `-w` | `--word` | palavra inteira |
| | `--hidden` | inclui ocultos (`.`) |
| | `--gitignore` | respeita `.gitignore` |
| | `--one-fs` | não cruza pontos de montagem |
| | `--min-size N` | tamanho mínimo (`10M`, `1G`, ou bytes) |
| | `--days N` | modificado nos últimos N dias |
| | `--snapshots` | SEMPRE varre também as árvores de snapshot (por padrão só quando a árvore viva não dá nada para aquela pasta) |
| | `--json` | NDJSON para automação: um objeto por achado, avisos no mesmo fluxo |
| | `--nice-io` | baixa a prioridade de CPU + I/O (nice 19 + ionice idle) para buscas de cron/fundo |
| | `--index` | busca por nome pelo índice do `plocate`; recusa se o índice tem buracos, cada achado é conferido ao vivo |
| `-0` | `--print0` | separa caminhos por NUL (para `xargs -0`) |
| `-l` | `--files-only` | só o caminho (sem as linhas casadas) |
| `-V` | `--version` | versão + licença |
| `-h` | `--help` | ajuda |

### Saída e pipelines
- Os **caminhos vão para o `stdout`**; o cabeçalho `# engine: …` e o rodapé
  `# N files · Ns` vão para o `stderr`. Ou seja, `2>/dev/null` te dá uma lista
  limpa, pronta para pipe.
- Com `-l` sai só o caminho; sem `-l`, as buscas de conteúdo saem no formato
  `caminho:linha:texto`.
- Com `-0` os caminhos vêm separados por NUL — o jeito seguro de passar nomes com
  espaços/quebras de linha para o `xargs -0`.
- Com `--json` cada linha é um objeto: um achado (`path`, `size`, `mtime`, `is_dir`,
  `nmatch`, `lines[]`, `snapshot`, `copies[]`), um `{"copy","of","snapshot"}` para uma
  duplicata absorvida depois de o dono já ter saído, ou um aviso
  `{"warn"|"error": "incomplete", "reason", "where", "detail"}` — os identificadores de
  `reason` estão no README.
- Quando a busca não conseguiu olhar em algum lugar, o `stderr` recebe `# incomplete: …`;
  se o resultado pode estar *errado* (raiz inexistente, disco não montado, motor falhou),
  o código de saída é 2.

### Exemplos

```bash
# todos os PDFs sob ~/docs, só os caminhos
sfs ~/docs -n '*.pdf' -l 2>/dev/null

# arquivos que contêm "laudo" (mostra a linha)
sfs ~/docs -c laudo

# booleano dentro de documentos (PDF/docx…)
sfs ~/docs -D -b '(laudo OR relatório) AND paciente NOT rascunho' -l

# vídeos grandes modificados na última semana
sfs /mnt/DiscoL -n '*.mp4,*.mkv' --min-size 500M --days 7 -l 2>/dev/null

# alimentar outro comando com segurança (nomes com espaço)
sfs ~/fotos -n '*.jpg' -0 2>/dev/null | xargs -0 -n1 identify

# contar quantos arquivos batem
sfs ~/projetos -c 'TODO' -l 2>/dev/null | wc -l

# escolher interativamente
sfs ~ -n '*.md' -l 2>/dev/null | fzf
```

### Observações
- A busca é **insensível à caixa por padrão**; use `-s` quando a diferença importar.
- **Código de saída:** `0` achou algo, `1` não achou nada, `2` o resultado pode estar
  errado (raiz que não existe, disco que deveria estar montado e não está, motor falhou)
  — como o grep. Perdas que só deixam o resultado *incompleto* (uma pasta que negou
  leitura) não o mudam.
- `-n` usa glob por padrão; para expressão regular no nome, junte `--name-regex`
  (ex.: `--name-regex -n 'IMG_\d{4}\.jpg$'`).

---

## 4. Instalação (resumo)

| | quando usar | GUI |
|---|---|---|
| **AppImage** | qualquer distro desktop com glibc ≥ 2.34, nada a instalar (Python + PySide6 + `rg` + `fd` + `rga` + as bibliotecas xcb-util que o Qt exige, embutidos) | sim |
| **.deb** | Debian/Ubuntu/Mint, integrado ao apt | precisa de PySide6 (`--setup-gui`) e de `libgl1` em sistemas mínimos |
| **install.sh** | qualquer distro, instala no `~`, sem root | usa o do sistema ou cria um venv |

Detalhes de cada caminho e das dependências opcionais (`rg`, `fd`, `rga`) estão no
[`README.pt-BR.md`](README.pt-BR.md).

---

*Sombrero File Search — software livre sob GNU GPL v3 ou posterior. Sem índice, sem
serviço, sem nag: você busca, ele acha.*
