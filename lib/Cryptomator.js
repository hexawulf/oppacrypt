// Pure helper functions for Cryptomator integration in the Oppacrypt plugin.
// Dual-compatible with QML (import "lib/Cryptomator.js" as Cryptomator) and Node tests.

var APP_BINARY = "/usr/bin/cryptomator";
// Helpers by absolute path, never looked up in PATH (DEPS-001).
var SH_BIN = "/usr/bin/sh";
var TEST_BIN = "/usr/bin/test";
var XDG_OPEN_BIN = "/usr/bin/xdg-open";
var TRAY_ITEM_ID = "org.cryptomator.Cryptomator";
var MOUNT_FSTYPE = "fuse.fuse-nio-adapter";

var MAX_SETTINGS_BYTES = 262144; // 256 KiB
var MAX_VAULTS_COUNT = 64;
var MAX_LABELS_BYTES = 65536; // 64 KiB
var MAX_LABELS_COUNT = 64;
var MAX_LABEL_CHARS = 64;
var MAX_DISPLAY_NAME_CHARS = 255;
var MAX_PATH_BYTES = 4096;

var VALID_ID_RE = /^[A-Za-z0-9_-]{1,64}$/;
var KNOWN_LABELS_ROOT_KEYS = { "version": true, "labels": true };
var ERR_SETTINGS_TOO_BIG = "settings exceed 256 KiB limit";
var ERR_LABELS_TOO_BIG = "file exceeds 64 KiB limit";

function utf8ByteLength(str) {
  var s = String(str === undefined || str === null ? "" : str);
  var bytes = 0;
  for (var i = 0; i < s.length; i++) {
    var code = s.charCodeAt(i);
    if (code < 0x80) {
      bytes += 1;
    } else if (code < 0x800) {
      bytes += 2;
    } else if (code >= 0xd800 && code <= 0xdbff && i + 1 < s.length) {
      var next = s.charCodeAt(i + 1);
      if (next >= 0xdc00 && next <= 0xdfff) {
        bytes += 4;
        i += 1;
      } else {
        bytes += 3;
      }
    } else {
      bytes += 3;
    }
  }
  return bytes;
}

// Removes ASCII C0/C1 control characters and Unicode bidi control characters.
function sanitizeText(str) {
  if (str === undefined || str === null) return "";
  var s = String(str);
  s = s.replace(/[\u0000-\u001F\u007F-\u009F]/g, " ");
  s = s.replace(/[\u061C\u200E\u200F\u202A-\u202E\u2066-\u2069]/g, "");
  s = s.replace(/\s+/g, " ").trim();
  return s;
}

function shortenPathMiddle(path, maxChars) {
  var s = sanitizeText(path);
  var limit = typeof maxChars === "number" && maxChars >= 12 ? Math.floor(maxChars) : 40;
  if (s.length <= limit) return s;
  var ellipsis = "…";
  var keep = limit - ellipsis.length;
  var tail = Math.ceil(keep * 0.6);
  var head = keep - tail;
  return s.slice(0, head) + ellipsis + s.slice(s.length - tail);
}

function isValidAbsolutePath(p) {
  if (typeof p !== "string" || p.length < 2) return false;
  if (p.charAt(0) !== "/") return false;
  if (/[\u0000\r\n]/.test(p)) return false;
  if (utf8ByteLength(p) > MAX_PATH_BYTES) return false;
  return true;
}

// Strip trailing "/" in linear time. The regex /\/+$/ backtracks: on a
// long run of "/" that is not at the end it costs O(n^2) (INJECTION-002).
function trimTrailingSlashes(p) {
  var e = p.length;
  while (e > 0 && p.charCodeAt(e - 1) === 47) e--;
  return p.slice(0, e);
}

function normalizePath(p) {
  if (typeof p !== "string" || p.length === 0) return "";
  var trimmed = trimTrailingSlashes(p);
  return trimmed.length === 0 ? "/" : trimmed;
}

function hasTraversalSegment(p) {
  if (typeof p !== "string") return true;
  var parts = p.split("/");
  for (var i = 0; i < parts.length; i++) {
    if (parts[i] === "..") return true;
  }
  return false;
}

function isValidVaultId(id) {
  return typeof id === "string" && VALID_ID_RE.test(id);
}

function lastPathSegment(p) {
  if (typeof p !== "string" || p.length === 0) return "";
  var trimmed = trimTrailingSlashes(p);
  if (trimmed.length === 0) return "";
  var slash = trimmed.lastIndexOf("/");
  return slash >= 0 ? trimmed.slice(slash + 1) : trimmed;
}

// Cryptomator does not follow XDG_CONFIG_HOME for its own settings.json.
function settingsPathsForHome(home) {
  var h = typeof home === "string" ? home.trim() : "";
  if (!isValidAbsolutePath(h)) return [];
  var base = normalizePath(h);
  return [
    base + "/.config/Cryptomator/settings.json",
    base + "/.Cryptomator/settings.json"
  ];
}

// Custom labels live beside vaults.json so vaults.json stays untouched for 0.9.0 rollback.
function labelsPathForEnv(xdgConfigHome, home) {
  var xdg = typeof xdgConfigHome === "string" ? xdgConfigHome.trim() : "";
  if (xdg && xdg.charAt(0) === "/") {
    return trimTrailingSlashes(xdg) + "/oppacrypt/cryptomator.json";
  }
  var h = typeof home === "string" ? home.trim() : "";
  if (h && h.charAt(0) === "/") {
    return trimTrailingSlashes(h) + "/.config/oppacrypt/cryptomator.json";
  }
  return "";
}

// Mirrors Cryptomator's mountName normalization:
// displayName, or last path segment if empty. Blank, "." and ".." become "_".
// Each run of whitespace becomes one space; each run of <>:"/\|?* and control
// characters becomes one "_". Whitespace is Unicode's, as in Guava's CharMatcher.
function computeMountName(displayName, vaultPath) {
  var raw = typeof displayName === "string" && displayName.length > 0
    ? displayName
    : lastPathSegment(vaultPath);
  if (!raw || raw.trim() === "" || raw === "." || raw === "..") {
    return "_";
  }
  var s = raw.replace(/[\u0009-\u000D \u0085\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000]+/g, " ");
  s = s.replace(/[<>:"/\\|?*\u0000-\u001F\u007F-\u009F]+/g, "_");
  if (!s || s.trim() === "" || s === "." || s === "..") {
    return "_";
  }
  return s;
}

function expectedMountPoint(vault, home) {
  if (!vault || typeof vault !== "object") return "";
  if (typeof vault.mountPoint === "string" && vault.mountPoint !== "") {
    if (!isValidAbsolutePath(vault.mountPoint) || hasTraversalSegment(vault.mountPoint)) {
      return "";
    }
    var norm = normalizePath(vault.mountPoint);
    return norm === "/" ? "" : norm;
  }
  var h = typeof home === "string" ? home.trim() : "";
  if (!isValidAbsolutePath(h)) return "";
  return normalizePath(h) + "/.local/share/Cryptomator/mnt/" + computeMountName(vault.displayName, vault.path);
}

// Parse Cryptomator settings.json. Unknown keys are ignored; bad or duplicate
// entries are skipped while keeping valid ones. Never throws.
function parseSettingsJson(raw) {
  if (typeof raw !== "string") {
    return { ok: false, vaults: [], reason: "unreadable settings" };
  }
  if (utf8ByteLength(raw) > MAX_SETTINGS_BYTES) {
    return { ok: false, vaults: [], reason: ERR_SETTINGS_TOO_BIG };
  }
  var parsed;
  try {
    parsed = JSON.parse(raw);
  } catch (e) {
    return { ok: false, vaults: [], reason: "malformed settings JSON" };
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    return { ok: false, vaults: [], reason: "settings root must be an object" };
  }
  if (!Array.isArray(parsed.directories)) {
    return { ok: false, vaults: [], reason: "missing directories list" };
  }

  // Keys come from settings.json: maps without a prototype (INJECTION-003).
  var seenIds = Object.create(null);
  var seenPaths = Object.create(null);
  var out = [];

  for (var i = 0; i < parsed.directories.length && out.length < MAX_VAULTS_COUNT; i++) {
    var item = parsed.directories[i];
    if (!item || typeof item !== "object" || Array.isArray(item)) continue;
    if (!isValidVaultId(item.id)) continue;
    if (seenIds[item.id] === true) continue;
    if (!isValidAbsolutePath(item.path)) continue;
    var normPath = normalizePath(item.path);
    if (normPath === "/" || hasTraversalSegment(normPath)) continue;
    if (seenPaths[normPath] === true) continue;

    var displayName = "";
    if (item.displayName !== undefined && item.displayName !== null) {
      if (typeof item.displayName !== "string") continue;
      if (item.displayName.length > MAX_DISPLAY_NAME_CHARS) continue;
      displayName = item.displayName;
    }

    var mountPoint = "";
    if (item.mountPoint !== undefined && item.mountPoint !== null && item.mountPoint !== "") {
      if (typeof item.mountPoint !== "string") continue;
      if (!isValidAbsolutePath(item.mountPoint) || hasTraversalSegment(item.mountPoint)) continue;
      var normMp = normalizePath(item.mountPoint);
      if (normMp === "/") continue;
      mountPoint = normMp;
    }

    var menuName = displayName !== "" ? displayName : lastPathSegment(normPath);
    if (menuName === "") continue;

    seenIds[item.id] = true;
    seenPaths[normPath] = true;
    out.push({
      id: item.id,
      path: normPath,
      displayName: displayName,
      menuName: menuName,
      mountPoint: mountPoint
    });
  }

  return { ok: true, vaults: out, reason: "" };
}

// Decode /proc/self/mountinfo octal escapes (\040, \011, \012, \134) in one pass
// so literal "\040" (encoded as "\134040") is never double-decoded.
function decodeMountInfoPath(encoded) {
  if (typeof encoded !== "string") return "";
  return encoded.replace(/\\(040|011|012|134)/g, function(_, code) {
    if (code === "040") return " ";
    if (code === "011") return "\t";
    if (code === "012") return "\n";
    return "\\";
  });
}

// Parse /proc/self/mountinfo and return deduplicated mountpoints whose fstype
// is exactly "fuse.fuse-nio-adapter".
function parseMountInfo(raw) {
  if (typeof raw !== "string" || raw.length === 0) return [];
  var lines = raw.split(/\r?\n/);
  var seen = Object.create(null);
  var out = [];
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i];
    if (!line) continue;
    var parts = line.split(" ");
    var dash = parts.indexOf("-");
    if (dash < 6 || dash + 2 >= parts.length) continue;
    var fsType = parts[dash + 1];
    if (fsType !== MOUNT_FSTYPE) continue;
    var decoded = decodeMountInfoPath(parts[4]);
    if (!isValidAbsolutePath(decoded)) continue;
    var norm = normalizePath(decoded);
    if (norm === "/" || seen[norm] === true) continue;
    seen[norm] = true;
    out.push(norm);
  }
  return out;
}

// Plain copy of one live menu entry and the texts of its submenu. Lives here
// because a cast to an inline QML component gives null before Qt 6.5.
function describeMenuEntry(watcher) {
  var md = watcher ? watcher.modelData : null;
  if (!md) return null;
  var sub = watcher.sub && watcher.sub.children ? watcher.sub.children.values : null;
  var children = [];
  for (var i = 0; sub && i < sub.length; i++) {
    children.push(sub[i] ? String(sub[i].text || "") : "");
  }
  return {
    text: String(md.text || ""),
    isSeparator: md.isSeparator === true,
    hasChildren: md.hasChildren === true,
    children: children
  };
}

// Match a single vault's menuName against a flat snapshot of tray menu entries:
// [{ text, isSeparator?, hasChildren?, children: [text...] }]
function findMenuCandidates(menuEntries, menuName) {
  var out = [];
  if (!Array.isArray(menuEntries) || typeof menuName !== "string" || menuName === "") {
    return out;
  }
  var openLabel = "* " + menuName;
  for (var i = 0; i < menuEntries.length; i++) {
    var entry = menuEntries[i];
    if (!entry || entry.isSeparator === true) continue;
    var text = typeof entry.text === "string" ? entry.text : "";
    var children = Array.isArray(entry.children) ? entry.children : [];
    var n = children.length;
    if ((text === menuName && n <= 1) || (text === openLabel && n === 2)) {
      out.push({
        index: i,
        text: text,
        childCount: n,
        hasChildren: entry.hasChildren !== undefined ? entry.hasChildren === true : n > 0
      });
    }
  }
  return out;
}

// Determine the click target at the exact moment of clicking. Never returns a
// top-level entry and never returns childIndex !== 0 (so Reveal/Lock All/Quit
// can never be clicked).
function findMenuAction(menuEntries, menuName, wantAction, duplicateName) {
  if (duplicateName === true || !Array.isArray(menuEntries) || menuEntries.length === 0) {
    return { ok: false, entryIndex: -1, childIndex: -1 };
  }
  var candidates = findMenuCandidates(menuEntries, menuName);
  if (candidates.length !== 1) {
    return { ok: false, entryIndex: -1, childIndex: -1 };
  }
  var c = candidates[0];
  if (wantAction === "unlock" && c.text === menuName && c.childCount === 1 && c.hasChildren) {
    return { ok: true, entryIndex: c.index, childIndex: 0 };
  }
  if (wantAction === "lock" && c.text === ("* " + menuName) && c.childCount === 2 && c.hasChildren) {
    return { ok: true, entryIndex: c.index, childIndex: 0 };
  }
  return { ok: false, entryIndex: -1, childIndex: -1 };
}

// Parse custom labels file cryptomator.json:
// {"version":1,"labels":{"<vault id>":"<label>"}}
function parseLabelsJson(raw) {
  if (typeof raw !== "string") {
    return { ok: false, labels: {}, error: "invalid input" };
  }
  if (utf8ByteLength(raw) > MAX_LABELS_BYTES) {
    return { ok: false, labels: {}, error: ERR_LABELS_TOO_BIG };
  }
  var parsed;
  try {
    parsed = JSON.parse(raw);
  } catch (e) {
    return { ok: false, labels: {}, error: "malformed JSON" };
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    return { ok: false, labels: {}, error: "root must be an object" };
  }
  var rootKeys = Object.keys(parsed);
  for (var rk = 0; rk < rootKeys.length; rk++) {
    if (KNOWN_LABELS_ROOT_KEYS[rootKeys[rk]] !== true) {
      return { ok: false, labels: {}, error: "unknown key: " + sanitizeText(rootKeys[rk]) };
    }
  }
  if (parsed.version !== undefined && parsed.version !== 1) {
    return { ok: false, labels: {}, error: "unsupported schema version" };
  }
  if (!parsed.labels || typeof parsed.labels !== "object" || Array.isArray(parsed.labels)) {
    return { ok: false, labels: {}, error: "labels must be an object" };
  }

  var ids = Object.keys(parsed.labels);
  if (ids.length > MAX_LABELS_COUNT) {
    return { ok: false, labels: {}, error: "exceeds 64 labels" };
  }

  var out = {};
  for (var i = 0; i < ids.length; i++) {
    var id = ids[i];
    if (!isValidVaultId(id)) {
      return { ok: false, labels: {}, error: "invalid vault id: " + sanitizeText(id) };
    }
    var val = parsed.labels[id];
    if (typeof val !== "string") {
      return { ok: false, labels: {}, error: "label must be a string" };
    }
    if (val.length > MAX_LABEL_CHARS) {
      return { ok: false, labels: {}, error: "label exceeds 64 characters" };
    }
    var clean = sanitizeText(val);
    if (clean !== "") {
      out[id] = clean;
    }
  }

  return { ok: true, labels: out, error: "" };
}

function serializeLabelsJson(labelsMap) {
  var src = labelsMap && typeof labelsMap === "object" && !Array.isArray(labelsMap) ? labelsMap : {};
  var ids = Object.keys(src).sort();
  var clean = {};
  var count = 0;
  for (var i = 0; i < ids.length && count < MAX_LABELS_COUNT; i++) {
    var id = ids[i];
    if (!isValidVaultId(id)) continue;
    if (typeof src[id] !== "string") continue;
    var val = sanitizeText(src[id]).slice(0, MAX_LABEL_CHARS);
    if (val === "") continue;
    clean[id] = val;
    count += 1;
  }
  return JSON.stringify({ version: 1, labels: clean }, null, 2) + "\n";
}

function validateLabelInput(rawLabel) {
  var clean = sanitizeText(rawLabel === undefined || rawLabel === null ? "" : String(rawLabel));
  if (clean.length > MAX_LABEL_CHARS) {
    return { ok: false, errorKey: "validation.labelTooLong", label: "" };
  }
  return { ok: true, errorKey: "", label: clean };
}

// Build panel row objects matching Model.mergeRows() field names where shared,
// plus kind: "cryptomator" and Cryptomator-specific action flags.
function mergeRows(vaults, labelsMap, menuEntries, menuUsable, mounts, home) {
  var list = Array.isArray(vaults) ? vaults : [];
  var labels = labelsMap && typeof labelsMap === "object" && !Array.isArray(labelsMap) ? labelsMap : {};
  var mountList = Array.isArray(mounts) ? mounts : [];

  var mountSet = Object.create(null);
  for (var m = 0; m < mountList.length; m++) {
    var normM = normalizePath(mountList[m]);
    if (normM) mountSet[normM] = true;
  }

  var nameCounts = Object.create(null);
  for (var n = 0; n < list.length; n++) {
    var vn = list[n] && list[n].menuName ? list[n].menuName : "";
    if (vn) nameCounts[vn] = (nameCounts[vn] || 0) + 1;
  }

  var usable = menuUsable === true && Array.isArray(menuEntries) && menuEntries.length > 0;
  var rows = [];

  for (var i = 0; i < list.length; i++) {
    var v = list[i];
    if (!v || !isValidVaultId(v.id) || !isValidAbsolutePath(v.path)) continue;

    var expMp = expectedMountPoint(v, home);
    var mountedPath = (expMp !== "" && mountSet[expMp] === true) ? expMp : "";
    var duplicateName = (nameCounts[v.menuName] || 0) > 1;

    var rowState = "locked";
    var unknownReason = "";

    if (!usable) {
      rowState = mountedPath !== "" ? "open-nolock" : "locked";
    } else if (duplicateName) {
      rowState = "unknown";
      unknownReason = "duplicate";
    } else {
      var candidates = findMenuCandidates(menuEntries, v.menuName);
      if (candidates.length === 1) {
        var c = candidates[0];
        if (c.childCount === 2) {
          rowState = "open";
        } else if (c.childCount === 1) {
          rowState = "locked";
        } else {
          rowState = "attention";
        }
      } else {
        rowState = "unknown";
        unknownReason = candidates.length > 1 ? "duplicate" : "missing";
      }
    }

    var defaultLabel = sanitizeText(v.displayName) || sanitizeText(lastPathSegment(v.path)) || shortenPathMiddle(v.path, 24);
    var ownLabel = Object.prototype.hasOwnProperty.call(labels, v.id) ? labels[v.id] : undefined;
    var customLabel = typeof ownLabel === "string" ? sanitizeText(ownLabel).slice(0, MAX_LABEL_CHARS) : "";
    var label = customLabel || defaultLabel;
    // Unless the menu says "locked", a mounted vault is open: Cryptomator empties
    // the entry of a vault while its "Lock failed" dialog is up.
    var isOpen = rowState === "open" || (rowState !== "locked" && mountedPath !== "");

    rows.push({
      kind: "cryptomator",
      id: v.id,
      name: v.id,
      path: v.path,
      displayPath: shortenPathMiddle(v.path, 38),
      menuName: v.menuName,
      defaultLabel: defaultLabel,
      customLabel: customLabel,
      label: label,
      state: rowState,
      unknownReason: unknownReason,
      duplicateName: duplicateName || unknownReason === "duplicate",
      mountpoint: mountedPath,
      expectedMountPoint: expMp,
      isOpen: isOpen,
      canOpen: rowState === "locked",
      canClose: rowState === "open",
      canShowInApp: rowState === "attention" || rowState === "unknown" || rowState === "open-nolock",
      canOpenFolder: isOpen && mountedPath !== "",
      canEditLabel: true,
      canAdd: false,
      canRemove: false,
      tracked: true,
      readOnly: false,
      readOnlyDefault: false,
      ownedByOther: false,
      openElsewhere: false,
      missing: false,
      unreadable: false
    });
  }

  return rows;
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    APP_BINARY: APP_BINARY,
    SH_BIN: SH_BIN,
    TEST_BIN: TEST_BIN,
    XDG_OPEN_BIN: XDG_OPEN_BIN,
    TRAY_ITEM_ID: TRAY_ITEM_ID,
    MOUNT_FSTYPE: MOUNT_FSTYPE,
    MAX_SETTINGS_BYTES: MAX_SETTINGS_BYTES,
    MAX_VAULTS_COUNT: MAX_VAULTS_COUNT,
    MAX_LABELS_BYTES: MAX_LABELS_BYTES,
    MAX_LABELS_COUNT: MAX_LABELS_COUNT,
    MAX_LABEL_CHARS: MAX_LABEL_CHARS,
    MAX_DISPLAY_NAME_CHARS: MAX_DISPLAY_NAME_CHARS,
    MAX_PATH_BYTES: MAX_PATH_BYTES,
    ERR_SETTINGS_TOO_BIG: ERR_SETTINGS_TOO_BIG,
    ERR_LABELS_TOO_BIG: ERR_LABELS_TOO_BIG,
    utf8ByteLength: utf8ByteLength,
    sanitizeText: sanitizeText,
    shortenPathMiddle: shortenPathMiddle,
    isValidAbsolutePath: isValidAbsolutePath,
    normalizePath: normalizePath,
    hasTraversalSegment: hasTraversalSegment,
    isValidVaultId: isValidVaultId,
    lastPathSegment: lastPathSegment,
    settingsPathsForHome: settingsPathsForHome,
    labelsPathForEnv: labelsPathForEnv,
    computeMountName: computeMountName,
    expectedMountPoint: expectedMountPoint,
    parseSettingsJson: parseSettingsJson,
    decodeMountInfoPath: decodeMountInfoPath,
    parseMountInfo: parseMountInfo,
    describeMenuEntry: describeMenuEntry,
    findMenuCandidates: findMenuCandidates,
    findMenuAction: findMenuAction,
    parseLabelsJson: parseLabelsJson,
    serializeLabelsJson: serializeLabelsJson,
    validateLabelInput: validateLabelInput,
    mergeRows: mergeRows
  };
}
