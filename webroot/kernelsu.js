// Minimal KernelSU WebUI exec helper (API shape from tiann/KernelSU js library,
// Apache-2.0; see NOTICE). Loaded as a classic script before app.js.
(function () {
  let callbackCounter = 0;
  function uniqueName(prefix) {
    return prefix + "_callback_" + Date.now() + "_" + (callbackCounter++);
  }
  window.KSUHelper = {
    exec(command, options) {
      if (typeof options === "undefined") options = {};
      return new Promise((resolve, reject) => {
        const cb = uniqueName("exec");
        window[cb] = (errno, stdout, stderr) => {
          delete window[cb];
          resolve({ errno: errno, stdout: stdout || "", stderr: stderr || "" });
        };
        try {
          if (typeof ksu === "undefined" || typeof ksu.exec !== "function") {
            delete window[cb];
            reject(new Error("KernelSU WebUI bridge (ksu.exec) is unavailable"));
            return;
          }
          ksu.exec(command, JSON.stringify(options), cb);
        } catch (e) {
          delete window[cb];
          reject(e);
        }
      });
    },
    toast(message) {
      try { ksu.toast(String(message)); } catch (e) { /* fallback below */ }
    }
  };
})();
