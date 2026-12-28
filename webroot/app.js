(function () {
  "use strict";
  const MODDIR = "/data/adb/modules/sallyport";
  const CTL = "/system/bin/sh " + MODDIR + "/sallyportctl";
  const el = (id) => document.getElementById(id);
  const ids = ["refresh", "update-payload", "boot-once", "boot-switch", "decommission", "reboot"];
  let state = null;
  let busy = false;

  if (window.mdui && typeof window.mdui.setTheme === "function") {
    try { window.mdui.setTheme("dark"); } catch (e) { /* ignore */ }
  }

  function confirmMd(opts) {
    return new Promise((resolve) => {
      let settled = false;
      const done = (v) => { if (!settled) { settled = true; resolve(v); } };
      window.mdui.confirm(Object.assign({
        confirmText: "Continue",
        cancelText: "Cancel",
        closeOnEsc: true,
        closeOnOverlayClick: false,
        onConfirm: () => done(true),
        onCancel: () => done(false),
        onClose: () => done(false)
      }, opts));
    });
  }
  function snack(message) {
    if (window.mdui && typeof window.mdui.snackbar === "function") {
      window.mdui.snackbar({ message: message, placement: "bottom", closeable: true });
    } else {
      window.KSUHelper.toast(message);
    }
  }
  function setBanner(text, cls) {
    const b = el("banner");
    b.textContent = text;
    b.className = "banner" + (cls ? " " + cls : "");
  }
  function setOutput(text) { el("output").textContent = text || "(no output)"; }
  function setBusy(v) {
    busy = v;
    el("progress").style.display = v ? "block" : "none";
    for (const id of ids) el(id).disabled = v;
    if (!v) renderActions();
  }
  async function run(command, successLabel) {
    if (busy) return;
    setBusy(true);
    setOutput("$ " + command + "\nRunning…");
    try {
      const r = await window.KSUHelper.exec(CTL + " " + command);
      const out = (r.stdout || "") + (r.stderr ? "\n" + r.stderr : "");
      setOutput("$ " + command + "\nexit=" + r.errno + "\n" + out);
      snack(r.errno === 0 ? (successLabel || "Done") : "Sallyport: command failed");
    } catch (e) {
      setOutput("error: " + String(e));
      snack("Sallyport: WebUI bridge error");
    } finally {
      setBusy(false);
      await refresh();
    }
  }
  function item(list, label, value) {
    const node = document.createElement("mdui-list-item");
    node.setAttribute("headline", label);
    node.setAttribute("description", value === undefined || value === null || value === "" ? "-" : String(value));
    node.setAttribute("nonclickable", "");
    list.appendChild(node);
  }
  function renderActions() {
    if (!state) return;
    const outdated = state.payloadClass === "outdated";
    const missing = state.payloadClass !== "up-to-date" && state.payloadClass !== "outdated";
    el("update-payload").disabled = busy;
    el("boot-once").disabled = busy || missing;
    el("boot-switch").disabled = busy || missing;
    el("boot-once").textContent = outdated ? "Boot UEFI once (outdated)" : "Boot UEFI once";
    el("boot-switch").textContent = outdated ? "Switch to UEFI (outdated)" : "Switch to UEFI";
    el("update-payload").textContent = missing ? "Install UEFI payload" : "Update UEFI payload";
  }
  function render() {
    const list = el("status-list");
    list.innerHTML = "";
    if (!state) return;
    item(list, "Version", state.version);
    item(list, "Audit", state.auditResult + (state.blockedReason !== "none" ? " (" + state.blockedReason + ")" : ""));
    item(list, "Profile", (state.profileOk ? "match" : "MISMATCH") + " / " + state.profileId);
    item(list, "Current / active", state.currentSlot + " / " + state.activeSlot + (state.activeMatchesCurrent ? "" : " (pending)"));
    item(list, "Other slot", state.otherSlot);
    item(list, "boot-next", state.bootNext === "" ? "empty (no change)" : state.bootNext);
    item(list, "UEFI payload", state.payloadClass + " (installed " + state.payloadInstalledVersion + ", bundled " + state.payloadVersion + ")");
    item(list, "OTA", state.otaState);
    item(list, "Stock backups", "a=" + state.stockBackupA + ", b=" + state.stockBackupB);
    if (state.auditResult === "supported_ready") setBanner("Ready", "ok");
    else setBanner("Blocked: " + state.blockedReason, "err");
    if (state.payloadClass === "outdated") {
      setBanner("Ready; UEFI payload outdated (you can update or continue explicitly)", "warn");
    } else if (state.payloadClass === "stock-known" || state.payloadClass === "unknown") {
      setBanner("UEFI payload missing on other slot — install payload first", "warn");
    }
    renderActions();
  }
  async function refresh() {
    try {
      const r = await window.KSUHelper.exec(CTL + " status --json");
      if (r.errno !== 0) {
        setBanner("Status failed (exit " + r.errno + "): " + (r.stderr || r.stdout), "err");
        setOutput((r.stdout || "") + (r.stderr || ""));
        return;
      }
      state = JSON.parse(r.stdout.trim());
      render();
    } catch (e) {
      setBanner("Cannot read status: " + String(e), "err");
    }
  }
  async function confirmOutdated() {
    if (state && state.payloadClass === "outdated") {
      return confirmMd({
        headline: "UEFI payload is outdated",
        description: "The payload on the other slot is older than the bundled version. Continue switching to the old payload with --allow-outdated?",
        confirmText: "Continue anyway"
      });
    }
    return true;
  }
  el("refresh").addEventListener("click", refresh);
  el("update-payload").addEventListener("click", async () => {
    if (!await confirmMd({ headline: "Install / update UEFI payload", description: "Write the bundled Mu-Silicium image into the other boot slot, backing up stock first. The active slot is not changed." })) return;
    run("payload update --confirm", "Payload updated");
  });
  el("boot-once").addEventListener("click", async () => {
    if (!await confirmMd({ headline: "Boot UEFI once", description: "Stage a one-time boot to UEFI? A boot-next token will return to the current slot on the next boot." })) return;
    if (!await confirmOutdated()) return;
    run("boot one-time --confirm" + (state && state.payloadClass === "outdated" ? " --allow-outdated" : ""), "One-time boot staged");
  });
  el("boot-switch").addEventListener("click", async () => {
    if (!await confirmMd({ headline: "Switch to UEFI", description: "Persistently switch to UEFI? boot-next will be cleared and the other slot stays active." })) return;
    if (!await confirmOutdated()) return;
    run("boot switch --confirm" + (state && state.payloadClass === "outdated" ? " --allow-outdated" : ""), "Switch staged");
  });
  el("decommission").addEventListener("click", async () => {
    if (!await confirmMd({ headline: "Decommission UEFI slot", description: "Restore the stock boot image on the other slot, clear boot-next, and remove its payload descriptor? This is not a switch fallback." })) return;
    if (!await confirmMd({ headline: "Final confirmation", description: "Really decommission the UEFI payload slot?" })) return;
    run("decommission --confirm", "Decommissioned");
  });
  el("reboot").addEventListener("click", async () => {
    if (!await confirmMd({ headline: "Reboot", description: "Reboot the phone now?" })) return;
    setOutput("rebooting…");
    try { await window.KSUHelper.exec("reboot"); } catch (e) { setOutput(String(e)); }
  });
  refresh();
})();
