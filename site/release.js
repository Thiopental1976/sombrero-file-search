// Points the download buttons straight at the files of the latest GitHub release,
// displays version + file size, reveals SHA256SUMS verification when published, shows
// immediate feedback when a download starts, and caches the API response in sessionStorage
// to avoid hitting GitHub's 60 req/h limit.
// Without JavaScript, or if the API is unreachable, the buttons keep linking to the
// release page, which always works.
(async () => {
  const CACHE_KEY = "sfs_latest_rel_v1";
  const CACHE_TTL_MS = 15 * 60 * 1000;
  const RELEASES_URL = "https://github.com/Thiopental1976/sombrero-file-search/releases/latest";
  const pt = document.documentElement.lang.toLowerCase().startsWith("pt");
  const txt = pt
    ? {
        started: "Download iniciado",
        opening: "Abrindo página de downloads no GitHub…",
        hint: "Confira os downloads do navegador. Não começou?",
        retry: "Tentar novamente",
        releases: "Página de releases",
        close: "Fechar aviso",
        copy: "Copiar",
        copied: "Copiado",
        failed: "Falhou",
        nextAppImage: "Próximo passo — torne executável e rode:",
        nextDeb: "Próximo passo — instale o pacote e prepare a interface (uma vez):",
        nextZip: "Próximo passo — descompacte o .zip e abra SombreroFileSearch.exe (sem precisar de administrador).",
        nextSha: "Próximo passo — na pasta do download, valide a integridade:",
      }
    : {
        started: "Download started",
        opening: "Opening GitHub releases page…",
        hint: "Check your browser’s downloads. Didn’t start?",
        retry: "Try again",
        releases: "Releases page",
        close: "Dismiss notice",
        copy: "Copy",
        copied: "Copied",
        failed: "Failed",
        nextAppImage: "Next step — make it executable and run:",
        nextDeb: "Next step — install the package and set up the GUI (once):",
        nextZip: "Next step — unzip the archive and run SombreroFileSearch.exe (no admin rights needed).",
        nextSha: "Next step — in your download folder, verify the file:",
      };

  // Subtle highlight on the Windows button when the visitor is on Windows.
  const plat = (navigator.userAgentData?.platform || navigator.platform || navigator.userAgent || "").toLowerCase();
  if (plat.includes("win")) {
    document.querySelectorAll(".btn-win").forEach(el => el.classList.add("is-win"));
  }

  const fmtSize = (bytes) => {
    if (!bytes || bytes <= 0) return "";
    const mb = bytes / (1024 * 1024);
    const val = mb >= 1 ? (mb >= 10 ? mb.toFixed(0) : mb.toFixed(1)) + " MB"
                        : Math.max(1, Math.round(bytes / 1024)) + " KB";
    return pt ? val.replace(".", ",") : val;
  };

  const safeAssetName = (name, fallback) =>
    (typeof name === "string" && /^[A-Za-z0-9._-]+$/.test(name)) ? name : fallback;

  const nextStepFor = (kind, asset) => {
    if (kind === "AppImage") {
      const f = safeAssetName(asset?.name, "Sombrero_File_Search-*.AppImage");
      return { label: txt.nextAppImage, cmd: `chmod +x ${f} && ./${f}` };
    }
    if (kind === "deb") {
      const f = safeAssetName(asset?.name, "sombrero-file-search_*_amd64.deb");
      return { label: txt.nextDeb, cmd: `sudo apt install ./${f} && sombrero-file-search --setup-gui` };
    }
    if (kind === "zip") {
      return { label: txt.nextZip, cmd: null };
    }
    if (kind === "sha256") {
      return { label: txt.nextSha, cmd: "sha256sum -c SHA256SUMS --ignore-missing" };
    }
    return null;
  };

  const copyText = async (text) => {
    try { await navigator.clipboard.writeText(text); return true; } catch (_) {}
    const ta = document.createElement("textarea");
    ta.value = text; ta.setAttribute("readonly", ""); ta.style.position = "fixed"; ta.style.opacity = "0";
    document.body.appendChild(ta); ta.select();
    let ok = false; try { ok = document.execCommand("copy"); } catch (_) {}
    ta.remove(); return ok;
  };

  const selectEl = (el) => {
    try {
      const r = document.createRange();
      r.selectNodeContents(el);
      const s = window.getSelection();
      s.removeAllRanges(); s.addRange(r);
    } catch (_) {}
  };

  const byKind = { AppImage: null, deb: null, zip: null, sha256: null };

  // Toast feedback on click: confirms download started and shows the exact next-step command
  // with a Copy button so visitors are never left at a dead end after downloading.
  let toastEl = null;
  let toastTimer = null;
  let toastDuration = 12000;
  const hideToast = () => {
    if (toastTimer) { clearTimeout(toastTimer); toastTimer = null; }
    if (toastEl) toastEl.hidden = true;
  };
  const armTimer = (ms) => {
    if (toastTimer) clearTimeout(toastTimer);
    toastTimer = setTimeout(hideToast, ms);
  };
  const showToast = (kind, asset, href) => {
    if (!toastEl) {
      toastEl = document.createElement("div");
      toastEl.className = "dl-toast";
      toastEl.setAttribute("role", "status");
      toastEl.setAttribute("aria-live", "polite");
      toastEl.addEventListener("mouseenter", () => { if (toastTimer) { clearTimeout(toastTimer); toastTimer = null; } });
      toastEl.addEventListener("mouseleave", () => { if (!toastEl.hidden) armTimer(toastDuration); });
      document.body.appendChild(toastEl);
    }
    toastEl.replaceChildren();

    const body = document.createElement("div");
    body.className = "dl-toast-body";

    const title = document.createElement("strong");
    title.className = "dl-toast-title";
    title.textContent = asset ? txt.started : txt.opening;
    body.appendChild(title);

    if (asset && asset.name) {
      const file = document.createElement("span");
      file.className = "dl-toast-file";
      const sizeStr = fmtSize(asset.size);
      file.textContent = sizeStr ? `${asset.name} (${sizeStr})` : asset.name;
      body.appendChild(file);

      const step = nextStepFor(kind, asset);
      if (step) {
        const nextWrap = document.createElement("div");
        nextWrap.className = "dl-toast-next";

        const nextLbl = document.createElement("span");
        nextLbl.className = "dl-toast-next-lbl";
        nextLbl.textContent = step.label;
        nextWrap.appendChild(nextLbl);

        if (step.cmd) {
          const cmdRow = document.createElement("div");
          cmdRow.className = "dl-toast-cmd";

          const code = document.createElement("code");
          code.textContent = step.cmd;

          const copyBtn = document.createElement("button");
          copyBtn.type = "button";
          copyBtn.className = "dl-toast-copy";
          copyBtn.textContent = txt.copy;
          copyBtn.addEventListener("click", async () => {
            copyBtn.classList.remove("ok", "err");
            const ok = await copyText(step.cmd);
            if (ok) {
              copyBtn.textContent = txt.copied;
              copyBtn.classList.add("ok");
            } else {
              selectEl(code);
              copyBtn.textContent = txt.failed;
              copyBtn.classList.add("err");
            }
            armTimer(12000);
            setTimeout(() => {
              copyBtn.textContent = txt.copy;
              copyBtn.classList.remove("ok", "err");
            }, 2000);
          });

          cmdRow.append(code, copyBtn);
          nextWrap.appendChild(cmdRow);
        }
        body.appendChild(nextWrap);
      }

      const help = document.createElement("span");
      help.className = "dl-toast-hint";
      help.append(document.createTextNode(txt.hint + " "));

      const retry = document.createElement("a");
      retry.href = href;
      retry.textContent = txt.retry;
      help.appendChild(retry);

      help.append(document.createTextNode(" · "));

      const relLink = document.createElement("a");
      relLink.href = RELEASES_URL;
      relLink.target = "_blank";
      relLink.rel = "noopener";
      relLink.textContent = txt.releases;
      help.appendChild(relLink);

      body.appendChild(help);
    }

    const close = document.createElement("button");
    close.type = "button";
    close.className = "dl-toast-close";
    close.setAttribute("aria-label", txt.close);
    close.textContent = "×";
    close.addEventListener("click", hideToast);

    toastEl.append(body, close);
    toastEl.hidden = false;

    toastDuration = (asset && nextStepFor(kind, asset)?.cmd) ? 24000 : 12000;
    armTimer(toastDuration);
  };

  for (const a of document.querySelectorAll("[data-dl]")) {
    a.addEventListener("click", (e) => {
      if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || e.button !== 0) return;
      const kind = a.dataset.dl;
      const asset = byKind[kind] || null;
      if (a.classList.contains("btn")) {
        a.classList.add("is-downloading");
        setTimeout(() => a.classList.remove("is-downloading"), 3500);
      }
      showToast(kind, asset, a.href);
    });
  }

  const loadCached = () => {
    try {
      const raw = sessionStorage.getItem(CACHE_KEY);
      if (!raw) return null;
      const parsed = JSON.parse(raw);
      if (parsed && parsed.ts && (Date.now() - parsed.ts) < CACHE_TTL_MS && parsed.rel) {
        return parsed.rel;
      }
    } catch (_) {}
    return null;
  };

  const saveCache = (rel) => {
    try {
      sessionStorage.setItem(CACHE_KEY, JSON.stringify({ ts: Date.now(), rel }));
    } catch (_) {}
  };

  try {
    let rel = loadCached();
    if (!rel) {
      const r = await fetch("https://api.github.com/repos/Thiopental1976/sombrero-file-search/releases/latest",
                            { headers: { Accept: "application/vnd.github+json" } });
      if (!r.ok) return;
      rel = await r.json();
      saveCache(rel);
    }

    const ver = (rel.tag_name || "").replace(/^v/, "");
    const assets = rel.assets || [];
    const findAsset = (kind) => {
      if (kind === "sha256") return assets.find(x => (x.name || "").toLowerCase() === "sha256sums");
      if (kind === "deb") {
        return assets.find(x => (x.name || "").endsWith("_amd64.deb"))
            || assets.find(x => (x.name || "").endsWith("_all.deb"));
      }
      if (kind === "zip") return assets.find(x => (x.name || "").endsWith("-windows-x64.zip"));
      return assets.find(x => (x.name || "").endsWith(".AppImage"));
    };

    byKind.AppImage = findAsset("AppImage") || null;
    byKind.deb = findAsset("deb") || null;
    byKind.zip = findAsset("zip") || null;
    byKind.sha256 = findAsset("sha256") || null;

    for (const a of document.querySelectorAll("[data-dl]")) {
      const asset = byKind[a.dataset.dl];
      if (asset && typeof asset.browser_download_url === "string"
          && asset.browser_download_url.startsWith("https://github.com/")) {
        a.href = asset.browser_download_url;
      }
    }

    for (const el of document.querySelectorAll("[data-ver], [data-size]")) {
      const wantVer = el.hasAttribute("data-ver");
      const kind = el.getAttribute("data-size");
      const parts = [];
      if (wantVer && ver) parts.push(ver);
      if (kind && byKind[kind] && byKind[kind].size) parts.push(fmtSize(byKind[kind].size));
      if (parts.length) el.textContent = parts.join(" · ");
    }

    if (byKind.sha256) {
      document.querySelectorAll("[data-sha256-box]").forEach(el => (el.hidden = false));
    }
  } catch (_) { /* keep the release page links */ }
})();
