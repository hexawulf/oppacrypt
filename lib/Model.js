// Pure helper functions for the Oppacrypt Omarchy plugin.
// Dual-compatible with QML (import "lib/Model.js" as Model) and Node tests.

var CLI_PATH = "/usr/local/bin/oppacrypt-cli";
var POLICY_PATH = "/usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy";
var REPO_URL = "https://github.com/hexawulf/oppacrypt";
var MIN_CLI_VERSION = "0.6.2";
// The installer (commit and checksum) and the oppacrypt-cli v0.6.2 binaries that
// it may install (one checksum per CPU) are fixed here. So what this command
// installs cannot change after a review of this plugin, not even if someone
// changes the release.
// For a new CLI release, change all five values here and in the README.
var INSTALL_COMMAND = '(cd "$(mktemp -d)" && curl -fsSLo install.sh https://raw.githubusercontent.com/hexawulf/oppacrypt-cli/aadb2aed06452436573cd998ba693a4791b6e350/install.sh && echo "2302e85bff9262351ab1ca4ddb6fea28bb3fffa6d902cb0b3024d4e04b19130e  install.sh" | sha256sum -c - && OPPACRYPT_POLKIT=1 sh install.sh --version 0.6.2 --sha256-amd64 f6b7cafdf0809043a5cf0854853aa3e1e657125b7c189a7630d6e88328be5009 --sha256-arm64 7cafbd9c4edf8d5226ee7f1d0913f17704223ba36eabcafbada8400b6b5a45c9)';
// Only the policy is missing: the CLI on disk brings it along. polkit only
// watches policy directories that existed when it started, hence the reload.
var POLICY_COMMAND = CLI_PATH + " polkit-policy | sudo install -D -o root -g root -m 0644 /dev/stdin " + POLICY_PATH + " && sudo systemctl reload polkit";

var MAX_VAULTS_BYTES = 65536;
var MAX_VAULTS_COUNT = 64;
var MAX_PATH_BYTES = 4096;
var MAX_LABEL_CHARS = 64;
var MAX_STATUS_BYTES = 262144;
var MIN_VAULT_MIB = 4;
var MAX_VAULT_MIB = 1048576; // 1 TiB
var MAX_PASSWORD_BYTES = 128;
var PASSWORD_ADVISORY_MIN_CHARS = 12;
var TEAL_ACCENT = "#008F8B";

// W3 hardening constants.
// Status checks read a few small files under /run/oppacrypt; a healthy run
// takes milliseconds. 10 s is far beyond any legitimate duration and bounds
// how long close-on-lock can wait for a hung CLI.
var STATUS_TIMEOUT_MS = 10000;
// After the service-side timeout signals the wrapper, timeout(1) escalates to
// KILL after this grace period, so a TERM-ignoring CLI still dies.
var STATUS_KILL_GRACE_MS = 5000;
// stderr is only shown sliced to 240 chars; cap the read well above that.
var STATUS_STDERR_CAP_BYTES = 4096;
// Bounded reads of user-writable files (vaults.json, cryptomator.json,
// Cryptomator's settings): timeout(1) kills the reader after READ_TIMEOUT_MS,
// and the reader itself gives up after READ_DEADLINE_MS in case a process in
// uninterruptible sleep cannot be reaped. Exit codes of the read script:
var READ_TIMEOUT_MS = 5000;
var READ_DEADLINE_MS = 7000;
var READ_EXIT_MISSING = 10;
var READ_EXIT_UNREADABLE = 11;
var READ_EXIT_NOT_REGULAR = 12;
var TIMEOUT_BIN = "/usr/bin/timeout";
var BASH_BIN = "/usr/bin/bash";
var HEAD_BIN = "/usr/bin/head";
var STAT_BIN = "/usr/bin/stat";
// Every program is started by absolute path, never looked up in PATH: the
// shell's PATH can hold user-writable folders before /usr/bin, and pkexec
// receives the vault password on stdin (DEPS-001).
var PKEXEC_BIN = "/usr/bin/pkexec";
var SH_BIN = "/usr/bin/sh";
var TEST_BIN = "/usr/bin/test";
var ID_BIN = "/usr/bin/id";
var XDG_OPEN_BIN = "/usr/bin/xdg-open";
var WL_COPY_BIN = "/usr/bin/wl-copy";
// Omarchy's own command for a bar widget's options in shell.json. The panel's
// close-on-lock switch saves through it, so shell.json stays the one place the
// setting lives and only Omarchy writes that file.
var OMARCHY_BAR_BIN = "/usr/bin/omarchy-bar";
var PLUGIN_ID = "hexawulf.oppacrypt";
var SETTING_SAVE_TIMEOUT_S = 10;
var SWITCHABLE_SETTINGS = ["closeOnLock"];
var ERR_VAULTS_TOO_BIG = "file exceeds 64 KiB limit";
var ERR_STATUS_TOO_BIG = "status output exceeds 256 KiB limit";
var ERR_STATUS_TIMEOUT = "status check timed out";

var VALID_VAULT_NAME_RE = /^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$/;
var VALID_VAULT_STATES = {
  "closed": true,
  "open": true,
  "open-elsewhere": true,
  "missing": true,
  "unreadable": true
};
var KNOWN_CONFIG_KEYS = { "version": true, "vaults": true };
var KNOWN_ENTRY_KEYS = { "path": true, "label": true, "readOnly": true };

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
  // Replace control characters (U+0000..U+001F, U+007F..U+009F) with spaces
  // and strip Unicode bidi overrides/isolates/marks.
  s = s.replace(/[\u0000-\u001F\u007F-\u009F]/g, " ");
  s = s.replace(/[\u061C\u200E\u200F\u202A-\u202E\u2066-\u2069]/g, "");
  s = s.replace(/\s+/g, " ").trim();
  return s;
}

// Neutralizes markup before handing dynamic text to Omarchy-owned components
// whose internal Text.textFormat defaults to AutoText (tooltips, notifications).
function neutralizeMarkup(str) {
  var s = sanitizeText(str);
  return s
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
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

function isValidVaultName(name) {
  return typeof name === "string" && VALID_VAULT_NAME_RE.test(name);
}

// Strip trailing "/" in linear time. The regex /\/+$/ backtracks: on a
// long run of "/" that is not at the end it costs O(n^2) (INJECTION-002).
function trimTrailingSlashes(p) {
  var e = p.length;
  while (e > 0 && p.charCodeAt(e - 1) === 47) e--;
  return p.slice(0, e);
}

// Mirrors oppacrypt-cli session.NameFor(vaultPath).
function deriveVaultName(vaultPath) {
  if (typeof vaultPath !== "string" || vaultPath.length === 0) return "";
  var trimmed = trimTrailingSlashes(vaultPath);
  if (trimmed.length === 0) return "";
  var slash = trimmed.lastIndexOf("/");
  var base = slash >= 0 ? trimmed.slice(slash + 1) : trimmed;
  if (base === "" || base === "." || base === "..") return "";
  var dot = base.lastIndexOf(".");
  var stem = dot >= 0 ? base.slice(0, dot) : base;
  return isValidVaultName(stem) ? stem : "";
}

function parseSemver(v) {
  if (typeof v !== "string") return null;
  var m = /^v?(\d+)\.(\d+)\.(\d+)$/.exec(v.trim());
  if (!m) return null;
  return [parseInt(m[1], 10), parseInt(m[2], 10), parseInt(m[3], 10)];
}

function compareSemver(a, b) {
  var pa = parseSemver(a);
  var pb = parseSemver(b);
  if (!pa || !pb) return NaN;
  for (var i = 0; i < 3; i++) {
    if (pa[i] !== pb[i]) return pa[i] < pb[i] ? -1 : 1;
  }
  return 0;
}

function parseVersionOutput(stdout) {
  if (typeof stdout !== "string") return "";
  var firstLine = stdout.split(/\r?\n/)[0].trim();
  var m = /^oppacrypt-cli\s+(\d+\.\d+\.\d+)$/.exec(firstLine);
  return m ? m[1] : "";
}

function isValidAbsolutePath(p) {
  if (typeof p !== "string" || p.length < 2) return false;
  if (p.charAt(0) !== "/") return false;
  if (/[\u0000\r\n]/.test(p)) return false;
  if (utf8ByteLength(p) > MAX_PATH_BYTES) return false;
  return true;
}

// True for the xdg-document-portal FUSE folders. Root under pkexec cannot
// read those, so a vault picked from there could never be opened; the user
// must pick the file from its real folder instead.
function isDocumentPortalPath(p) {
  if (typeof p !== "string") return false;
  return /^\/run\/user\/[0-9]+\/doc(\/|$)/.test(p) || /^\/run\/flatpak\/doc(\/|$)/.test(p);
}

// W1: a picked Cryptomator vault path must be absolute, local (not a
// document-portal FUSE path) and end in .cryptomator. Anything else is
// rejected and nothing is launched; Cryptomator itself decides what a
// valid path means (unknown vaults are added, known ones unlocked).
function isCryptomatorVaultPath(p) {
  if (!isValidAbsolutePath(p)) return false;
  if (isDocumentPortalPath(p)) return false;
  return p.length > ".cryptomator".length && p.endsWith(".cryptomator");
}

// Converts a file:// URL from a file dialog into an absolute local path.
// Only scheme "file" with an empty host or "localhost" is accepted.
// Percent-escapes are decoded strictly: a malformed escape is an error, not
// a crash. Relative paths, control characters (NUL, newlines, C0/C1), bidi
// controls, over-long paths and document-portal paths are rejected.
// Returns { ok, path, errorKey }; errorKey is an i18n catalog key.
function fileUrlToPath(url) {
  var invalid = { ok: false, path: "", errorKey: "picker.error.invalid" };
  if (typeof url !== "string") return invalid;
  var m = /^([A-Za-z][A-Za-z0-9+.-]*):\/\/([^\/]*)([\s\S]*)$/.exec(url.trim());
  if (!m) return invalid;
  if (m[1].toLowerCase() !== "file") return invalid;
  var host = m[2].toLowerCase();
  if (host !== "" && host !== "localhost") return invalid;
  var decoded;
  try {
    decoded = decodeURIComponent(m[3]);
  } catch (e) {
    return invalid;
  }
  // Control characters (NUL, newlines, C0/C1) and bidi controls never belong
  // in a path; reject rather than silently rewrite what the user picked.
  if (/[\u0000-\u001F\u007F-\u009F\u061C\u200E\u200F\u202A-\u202E\u2066-\u2069]/.test(decoded)) {
    return invalid;
  }
  if (!isValidAbsolutePath(decoded)) return invalid;
  if (isDocumentPortalPath(decoded)) {
    return { ok: false, path: "", errorKey: "picker.error.documentPortal" };
  }
  return { ok: true, path: decoded, errorKey: "" };
}

function parseVaultsJson(raw) {
  if (typeof raw !== "string") {
    return { ok: false, vaults: [], error: "invalid input" };
  }
  if (utf8ByteLength(raw) > MAX_VAULTS_BYTES) {
    return { ok: false, vaults: [], error: ERR_VAULTS_TOO_BIG };
  }
  var parsed;
  try {
    parsed = JSON.parse(raw);
  } catch (e) {
    return { ok: false, vaults: [], error: "malformed JSON" };
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    return { ok: false, vaults: [], error: "root must be an object" };
  }
  var rootKeys = Object.keys(parsed);
  for (var rk = 0; rk < rootKeys.length; rk++) {
    if (KNOWN_CONFIG_KEYS[rootKeys[rk]] !== true) {
      return { ok: false, vaults: [], error: "unknown key: " + sanitizeText(rootKeys[rk]) };
    }
  }
  if (parsed.version !== undefined && parsed.version !== 1) {
    return { ok: false, vaults: [], error: "unsupported schema version" };
  }
  if (!Array.isArray(parsed.vaults)) {
    return { ok: false, vaults: [], error: "vaults must be an array" };
  }
  if (parsed.vaults.length > MAX_VAULTS_COUNT) {
    return { ok: false, vaults: [], error: "exceeds 64 vault entries" };
  }

  var seen = Object.create(null);
  var out = [];
  for (var i = 0; i < parsed.vaults.length; i++) {
    var item = parsed.vaults[i];
    if (!item || typeof item !== "object" || Array.isArray(item)) {
      return { ok: false, vaults: [], error: "entry " + i + " must be an object" };
    }
    var keys = Object.keys(item);
    for (var k = 0; k < keys.length; k++) {
      if (KNOWN_ENTRY_KEYS[keys[k]] !== true) {
        return { ok: false, vaults: [], error: "unknown entry key: " + sanitizeText(keys[k]) };
      }
    }
    if (!isValidAbsolutePath(item.path)) {
      return { ok: false, vaults: [], error: "invalid path in entry " + i };
    }
    if (seen[item.path]) {
      return { ok: false, vaults: [], error: "duplicate path in entry " + i };
    }
    seen[item.path] = true;

    var label = "";
    if (item.label !== undefined) {
      if (typeof item.label !== "string") {
        return { ok: false, vaults: [], error: "label must be a string in entry " + i };
      }
      if (item.label.length > MAX_LABEL_CHARS) {
        return { ok: false, vaults: [], error: "label exceeds 64 characters in entry " + i };
      }
      label = sanitizeText(item.label);
    }

    var readOnly = false;
    if (item.readOnly !== undefined) {
      if (typeof item.readOnly !== "boolean") {
        return { ok: false, vaults: [], error: "readOnly must be a boolean in entry " + i };
      }
      readOnly = item.readOnly;
    }

    out.push({
      path: item.path,
      label: label,
      readOnly: readOnly
    });
  }
  return { ok: true, vaults: out, error: "" };
}

function serializeVaultsJson(vaults) {
  var list = Array.isArray(vaults) ? vaults : [];
  var clean = [];
  for (var i = 0; i < list.length && clean.length < MAX_VAULTS_COUNT; i++) {
    var v = list[i];
    if (!v || !isValidAbsolutePath(v.path)) continue;
    clean.push({
      path: v.path,
      label: sanitizeText(v.label || "").slice(0, MAX_LABEL_CHARS),
      readOnly: v.readOnly === true
    });
  }
  return JSON.stringify({ version: 1, vaults: clean }, null, 2) + "\n";
}

function parseStatusJson(raw) {
  if (typeof raw !== "string") {
    return { ok: false, error: "empty status output", data: null };
  }
  if (utf8ByteLength(raw) > MAX_STATUS_BYTES) {
    return { ok: false, error: ERR_STATUS_TOO_BIG, data: null };
  }
  var parsed;
  try {
    parsed = JSON.parse(raw);
  } catch (e) {
    return { ok: false, error: "malformed status JSON", data: null };
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    return { ok: false, error: "status root must be an object", data: null };
  }
  if (parsed.schema !== 1) {
    return { ok: false, error: "unsupported status schema", data: null };
  }
  if (typeof parsed.version !== "string" || !parseSemver(parsed.version)) {
    return { ok: false, error: "invalid CLI version in status JSON", data: null };
  }
  if (!Array.isArray(parsed.open) || !Array.isArray(parsed.vaults)) {
    return { ok: false, error: "open and vaults must be arrays", data: null };
  }
  if (parsed.open.length > MAX_VAULTS_COUNT * 2 || parsed.vaults.length > MAX_VAULTS_COUNT * 2) {
    return { ok: false, error: "status arrays exceed safe limit", data: null };
  }

  var openOut = [];
  for (var i = 0; i < parsed.open.length; i++) {
    var o = parsed.open[i];
    if (!o || typeof o !== "object" || Array.isArray(o)) {
      return { ok: false, error: "invalid open entry " + i, data: null };
    }
    if (!isValidVaultName(o.name) ||
        !isValidAbsolutePath(o.vault) ||
        !isValidAbsolutePath(o.mountpoint) ||
        typeof o.mapping !== "string" ||
        typeof o.fs !== "string" ||
        typeof o.read_only !== "boolean") {
      return { ok: false, error: "missing or invalid fields in open entry " + i, data: null };
    }
    var uid = null;
    if (o.uid !== undefined && o.uid !== null) {
      if (typeof o.uid !== "number" || !isFinite(o.uid) || Math.floor(o.uid) !== o.uid || o.uid < 0) {
        return { ok: false, error: "invalid uid in open entry " + i, data: null };
      }
      uid = o.uid;
    }
    openOut.push({
      name: o.name,
      vault: o.vault,
      loop: typeof o.loop === "string" ? sanitizeText(o.loop) : "",
      mapping: sanitizeText(o.mapping),
      mountpoint: o.mountpoint,
      fs: sanitizeText(o.fs),
      readOnly: o.read_only,
      opened: typeof o.opened === "string" ? sanitizeText(o.opened) : "",
      uid: uid
    });
  }

  var vaultsOut = [];
  for (var j = 0; j < parsed.vaults.length; j++) {
    var v = parsed.vaults[j];
    if (!v || typeof v !== "object" || Array.isArray(v)) {
      return { ok: false, error: "invalid vault status entry " + j, data: null };
    }
    if (!isValidAbsolutePath(v.path) || VALID_VAULT_STATES[v.state] !== true) {
      return { ok: false, error: "invalid path or state in vault entry " + j, data: null };
    }
    var vname = typeof v.name === "string" && isValidVaultName(v.name) ? v.name : "";
    vaultsOut.push({
      path: v.path,
      state: v.state,
      name: vname
    });
  }

  return {
    ok: true,
    error: "",
    data: {
      schema: 1,
      version: parsed.version,
      open: openOut,
      vaults: vaultsOut
    }
  };
}

function buildOpenArgv(vaultPath, name, readOnly, launcher, cliBin) {
  if (!isValidAbsolutePath(vaultPath)) throw new Error("vaultPath must be absolute");
  var resolvedName = name || deriveVaultName(vaultPath);
  if (!isValidVaultName(resolvedName)) throw new Error("invalid vault name");
  var priv = launcher || PKEXEC_BIN;
  var bin = cliBin || CLI_PATH;
  var argv = [priv, bin, "open", "--password-fd", "0", "--name", resolvedName];
  if (readOnly === true) argv.push("--read-only");
  argv.push(vaultPath);
  return argv;
}

function buildCloseArgv(target, launcher, cliBin) {
  if (typeof target !== "string" || target.length === 0) throw new Error("empty close target");
  if (!isValidVaultName(target) && !isValidAbsolutePath(target)) {
    throw new Error("close target must be a vault name or absolute path");
  }
  var priv = launcher || PKEXEC_BIN;
  var bin = cliBin || CLI_PATH;
  return [priv, bin, "close", target];
}

function buildCreateArgv(vaultPath, sizeArg, fsType, launcher, cliBin) {
  if (!isValidAbsolutePath(vaultPath)) throw new Error("vaultPath must be absolute");
  if (fsType !== "exfat" && fsType !== "ext4") throw new Error("unsupported filesystem");
  if (typeof sizeArg !== "string" || !/^\d+[MG]$/.test(sizeArg)) throw new Error("invalid size argument");
  var priv = launcher || PKEXEC_BIN;
  var bin = cliBin || CLI_PATH;
  return [priv, bin, "create", "--password-fd", "0", "--size", sizeArg, "--fs", fsType, vaultPath];
}

function buildStatusArgv(paths, cliBin) {
  var bin = cliBin || CLI_PATH;
  var argv = [bin, "status", "--json"];
  var list = Array.isArray(paths) ? paths : [];
  for (var i = 0; i < list.length; i++) {
    if (isValidAbsolutePath(list[i])) argv.push(list[i]);
  }
  return argv;
}

// Wrap the status command so the read itself is bounded and a hung CLI is
// stopped. The outermost process is timeout(1): it runs the command in its own
// process group, forwards signals it receives to that group, and kills the
// whole group on expiry, so no orphaned process is left behind. Inside, bash
// runs the CLI with stdout piped through head(1), which caps the bytes read at
// MAX_STATUS_BYTES + 1 (one extra byte lets the service detect truncation),
// and stderr through a second head capped at STATUS_STDERR_CAP_BYTES.
// pipefail keeps the CLI's exit code. The wrapper bash traps TERM with a
// no-op: a trapped signal waits for the running pipeline, so when timeout(1)
// forwards TERM to the group the wrapper stays until the CLI is gone, and a
// CLI that ignores TERM is still killed by timeout(1)'s KILL escalation.
// (With bash's default action the wrapper died first, timeout(1) saw its
// child exit and never sent the KILL.) Children get the default TERM action
// back, because a trap with a command is not inherited across exec.
// All untrusted values (paths) travel as positional parameters ("$@"), never
// interpolated into the script string.
// The service additionally enforces STATUS_TIMEOUT_MS itself and maps
// timeout(1)'s exit codes 124/137 to the timeout error.
function buildStatusCmdArgv(paths, cliBin, timeoutMs) {
  var inner = buildStatusArgv(paths, cliBin);
  var ms = typeof timeoutMs === "number" && isFinite(timeoutMs) && timeoutMs > 0 ? timeoutMs : STATUS_TIMEOUT_MS;
  var seconds = Math.max(1, Math.ceil(ms / 1000));
  var grace = Math.max(1, Math.ceil(STATUS_KILL_GRACE_MS / 1000));
  var script = "trap : TERM; set -o pipefail; \"$@\" 2> >(" + HEAD_BIN + " -c " + STATUS_STDERR_CAP_BYTES + " >&2) | "
    + HEAD_BIN + " -c " + (MAX_STATUS_BYTES + 1);
  return [TIMEOUT_BIN, "-s", "TERM", "-k", String(grace), String(seconds + grace), BASH_BIN, "-c", script, "oppacrypt-status"].concat(inner);
}

// Read at most maxBytes + 1 bytes of one regular file. The one extra byte
// lets the caller's parser see that the file is over its limit. The path and
// the byte count travel as positional parameters, never inside the script.
//   - A path that does not exist (and is no dangling link) exits
//     READ_EXIT_MISSING.
//   - A path that is not a regular file (FIFO, device, directory) exits
//     READ_EXIT_NOT_REGULAR before it is opened, so a FIFO is never opened.
//   - The file is then opened once, as fd 3, and bash checks that very
//     descriptor ("-f /dev/fd/3" is fstat in bash): a file swapped for a FIFO
//     or a device after the first check is not read either. A FIFO swapped in
//     between can block the open; timeout(1) ends that.
//   - head(1) reads from that descriptor, so a file that grows or is
//     replaced after the check is still read only up to the cap.
//   - An open that fails exits READ_EXIT_UNREADABLE.
function buildBoundedReadArgv(path, maxBytes, timeoutMs) {
  var cap = typeof maxBytes === "number" && isFinite(maxBytes) && maxBytes >= 0 ? Math.floor(maxBytes) : 0;
  var ms = typeof timeoutMs === "number" && isFinite(timeoutMs) && timeoutMs > 0 ? timeoutMs : READ_TIMEOUT_MS;
  var seconds = Math.max(1, Math.ceil(ms / 1000));
  var script = "if [ ! -e \"$1\" ] && [ ! -L \"$1\" ]; then exit " + READ_EXIT_MISSING + "; fi; "
    + "[ -f \"$1\" ] || exit " + READ_EXIT_NOT_REGULAR + "; "
    + "{ [ -f /dev/fd/3 ] || exit " + READ_EXIT_NOT_REGULAR + "; exec " + HEAD_BIN + " -c \"$2\" <&3; } 3<\"$1\" 2>/dev/null"
    + " || exit " + READ_EXIT_UNREADABLE;
  // TERM first (bash and head die on it, also inside a blocked open), KILL one
  // second later. With "-s KILL" timeout(1) would kill its own process group,
  // itself included, and leave no exit code; this way it exits 124 or 137.
  return [TIMEOUT_BIN, "-s", "TERM", "-k", "1", String(seconds), BASH_BIN, "-c", script, "oppacrypt-read", String(path), String(cap + 1)];
}

// Result of a bounded read: "ok" (text holds at most the cap + 1 bytes),
// "missing" (normal on first run) or "unreadable" (anything else: not a
// regular file, open failed, stopped by the timeout, could not start, or
// ended by a signal: crashed is Qt's QProcess::CrashExit).
function boundedReadStatus(exitCode, crashed) {
  if (crashed === true) return "unreadable";
  if (exitCode === 0) return "ok";
  if (exitCode === READ_EXIT_MISSING) return "missing";
  return "unreadable";
}

function mapExitCode(action, exitCode, stderr) {
  var detail = sanitizeText(stderr || "").slice(0, 240);
  if (exitCode === 0) {
    return { kind: "ok", neutral: true, focusPassword: false, messageKey: "", detail: "" };
  }
  if (exitCode === 3) {
    return { kind: "wrong-password", neutral: false, focusPassword: true, messageKey: "result.wrongPassword", detail: detail };
  }
  if (exitCode === 4 && action === "open") {
    return { kind: "busy", neutral: false, focusPassword: false, messageKey: "result.busyOpen", detail: detail };
  }
  if (exitCode === 4) {
    return { kind: "busy", neutral: false, focusPassword: false, messageKey: "result.busy", detail: detail };
  }
  if (exitCode === 126) {
    return { kind: "dismissed", neutral: true, focusPassword: false, messageKey: "result.dismissed", detail: "" };
  }
  if (exitCode === 127) {
    return { kind: "not-authorized", neutral: false, focusPassword: false, messageKey: "result.notAuthorized", detail: detail };
  }
  return { kind: "error", neutral: false, focusPassword: false, messageKey: "result.other", detail: detail || ("exit " + exitCode) };
}

function setupState(cliFound, cliVersion, policyFound) {
  if (!cliFound) {
    return {
      needed: true,
      reason: "missing-cli",
      messageKey: "setup.missingCli",
      version: "",
      command: INSTALL_COMMAND
    };
  }
  var cmp = compareSemver(cliVersion || "", MIN_CLI_VERSION);
  if (isNaN(cmp) || cmp < 0) {
    return {
      needed: true,
      reason: "outdated-cli",
      messageKey: "setup.outdatedCli",
      version: sanitizeText(cliVersion || "unknown"),
      command: INSTALL_COMMAND
    };
  }
  if (!policyFound) {
    return {
      needed: true,
      reason: "missing-policy",
      messageKey: "setup.missingPolicy",
      version: cliVersion,
      command: POLICY_COMMAND
    };
  }
  return {
    needed: false,
    reason: "ready",
    messageKey: "",
    version: cliVersion,
    command: ""
  };
}

function mergeRows(configuredVaults, statusData, currentUid) {
  var configured = Array.isArray(configuredVaults) ? configuredVaults : [];
  var openList = statusData && Array.isArray(statusData.open) ? statusData.open : [];
  var statusList = statusData && Array.isArray(statusData.vaults) ? statusData.vaults : [];

  // Keys are names and paths from outside: maps without a prototype, so a
  // vault called "constructor" or "__proto__" is just a key (INJECTION-003).
  var openByVault = Object.create(null);
  var openByName = Object.create(null);
  for (var i = 0; i < openList.length; i++) {
    openByVault[openList[i].vault] = openList[i];
    openByName[openList[i].name] = openList[i];
  }
  var statusByPath = Object.create(null);
  for (var j = 0; j < statusList.length; j++) {
    statusByPath[statusList[j].path] = statusList[j];
  }

  var matchedOpen = Object.create(null);
  var rows = [];

  for (var c = 0; c < configured.length; c++) {
    var cfg = configured[c];
    var st = statusByPath[cfg.path] || null;
    var live = openByVault[cfg.path] || (st && st.name ? openByName[st.name] : null);
    var derived = deriveVaultName(cfg.path);
    var name = (live && live.name) || (st && st.name) || derived;
    var label = sanitizeText(cfg.label) || name || shortenPathMiddle(cfg.path, 24);

    var rowState = st ? st.state : (live ? "open" : "closed");
    var isOpen = rowState === "open" && !!live;
    var openElsewhere = rowState === "open-elsewhere";
    var missing = rowState === "missing";
    var unreadable = rowState === "unreadable";
    var ownedByOther = false;
    if (isOpen) {
      matchedOpen[live.name] = true;
      if (typeof currentUid === "number" && currentUid >= 0) {
        ownedByOther = live.uid === null || live.uid !== currentUid;
      }
    }

    rows.push({
      path: cfg.path,
      label: label,
      displayPath: shortenPathMiddle(cfg.path, 38),
      name: name,
      state: rowState,
      readOnly: isOpen ? live.readOnly : cfg.readOnly === true,
      readOnlyDefault: cfg.readOnly === true,
      mountpoint: isOpen ? live.mountpoint : "",
      fs: isOpen ? live.fs : "",
      uid: isOpen ? live.uid : null,
      tracked: true,
      canOpen: rowState === "closed" && isValidVaultName(name),
      canClose: isOpen && !ownedByOther,
      canOpenFolder: isOpen && live.mountpoint !== "",
      canAdd: false,
      canRemove: true,
      ownedByOther: ownedByOther,
      openElsewhere: openElsewhere,
      missing: missing,
      unreadable: unreadable
    });
  }

  // Append live open vaults not present in vaults.json.
  for (var u = 0; u < openList.length; u++) {
    var ov = openList[u];
    if (matchedOpen[ov.name]) continue;
    var other = typeof currentUid === "number" && currentUid >= 0
      ? (ov.uid === null || ov.uid !== currentUid)
      : false;
    rows.push({
      path: ov.vault,
      label: ov.name,
      displayPath: shortenPathMiddle(ov.vault, 38),
      name: ov.name,
      state: "open",
      readOnly: ov.readOnly === true,
      readOnlyDefault: false,
      mountpoint: ov.mountpoint,
      fs: ov.fs,
      uid: ov.uid,
      tracked: false,
      canOpen: false,
      canClose: !other,
      canOpenFolder: ov.mountpoint !== "",
      canAdd: true,
      canRemove: false,
      ownedByOther: other,
      openElsewhere: false,
      missing: false,
      unreadable: false
    });
  }

  return rows;
}

function validateAddForm(path, label, existingVaults) {
  var p = typeof path === "string" ? path.trim() : "";
  if (!p || p.charAt(0) !== "/" || /[\u0000\r\n]/.test(p)) {
    return { ok: false, errorKey: "validation.pathAbsolute" };
  }
  if (utf8ByteLength(p) > MAX_PATH_BYTES) {
    return { ok: false, errorKey: "validation.pathTooLong" };
  }
  if (!deriveVaultName(p)) {
    return { ok: false, errorKey: "validation.pathInvalidName" };
  }
  var cleanLabel = sanitizeText(label || "");
  if (cleanLabel.length > MAX_LABEL_CHARS) {
    return { ok: false, errorKey: "validation.labelTooLong" };
  }
  var list = Array.isArray(existingVaults) ? existingVaults : [];
  for (var i = 0; i < list.length; i++) {
    if (list[i] && list[i].path === p) {
      return { ok: false, errorKey: "validation.pathDuplicate" };
    }
  }
  return { ok: true, errorKey: "", path: p, label: cleanLabel, name: deriveVaultName(p) };
}

function parseSizeInput(numStr, unit) {
  var raw = typeof numStr === "string" ? numStr.trim() : String(numStr || "").trim();
  if (!/^\d+$/.test(raw)) return { ok: false, sizeArg: "", mib: 0 };
  var n = parseInt(raw, 10);
  if (!isFinite(n) || n <= 0) return { ok: false, sizeArg: "", mib: 0 };
  var u = String(unit || "MiB");
  var mib = u === "GiB" ? n * 1024 : (u === "MiB" ? n : 0);
  if (mib < MIN_VAULT_MIB || mib > MAX_VAULT_MIB) {
    return { ok: false, sizeArg: "", mib: 0 };
  }
  var suffix = u === "GiB" ? "G" : "M";
  return { ok: true, sizeArg: String(n) + suffix, mib: mib };
}

function validateCreateForm(opts) {
  var o = opts || {};
  var p = typeof o.path === "string" ? o.path.trim() : "";
  if (!p || p.charAt(0) !== "/" || /[\u0000\r\n]/.test(p)) {
    return { ok: false, errorKey: "validation.pathAbsolute", weakPassword: false };
  }
  if (utf8ByteLength(p) > MAX_PATH_BYTES) {
    return { ok: false, errorKey: "validation.pathTooLong", weakPassword: false };
  }
  if (p.charAt(p.length - 1) === "/") {
    return { ok: false, errorKey: "validation.pathNeedsFileName", weakPassword: false };
  }
  var name = deriveVaultName(p);
  if (!name) {
    return { ok: false, errorKey: "validation.pathInvalidName", weakPassword: false };
  }
  if (o.exists === true) {
    return { ok: false, errorKey: "validation.pathExists", weakPassword: false };
  }
  var sz = parseSizeInput(o.sizeNum, o.sizeUnit);
  if (!sz.ok) {
    return { ok: false, errorKey: "validation.sizeInvalid", weakPassword: false };
  }
  if (o.fsType !== "exfat" && o.fsType !== "ext4") {
    return { ok: false, errorKey: "validation.fsInvalid", weakPassword: false };
  }
  var pw1 = typeof o.password === "string" ? o.password : "";
  var pw2 = typeof o.confirm === "string" ? o.confirm : "";
  var pwBytes = utf8ByteLength(pw1);
  if (pwBytes === 0) {
    return { ok: false, errorKey: "validation.passwordEmpty", weakPassword: false };
  }
  if (pwBytes > MAX_PASSWORD_BYTES) {
    return { ok: false, errorKey: "validation.passwordTooLong", weakPassword: false };
  }
  if (pw1 !== pw2) {
    return { ok: false, errorKey: "validation.passwordMismatch", weakPassword: false };
  }
  return {
    ok: true,
    errorKey: "",
    path: p,
    name: name,
    sizeArg: sz.sizeArg,
    fsType: o.fsType,
    weakPassword: pw1.length < PASSWORD_ADVISORY_MIN_CHARS
  };
}

function configPathForEnv(xdgConfigHome, home) {
  var xdg = typeof xdgConfigHome === "string" ? xdgConfigHome.trim() : "";
  if (xdg && xdg.charAt(0) === "/") {
    return trimTrailingSlashes(xdg) + "/oppacrypt/vaults.json";
  }
  var h = typeof home === "string" ? home.trim() : "";
  if (h && h.charAt(0) === "/") {
    return trimTrailingSlashes(h) + "/.config/oppacrypt/vaults.json";
  }
  return "";
}

// argv for `omarchy bar set hexawulf.oppacrypt <key> true|false --json`,
// under timeout(1). Only the keys in SWITCHABLE_SETTINGS; anything else is null.
function buildSetSettingArgv(key, on) {
  if (SWITCHABLE_SETTINGS.indexOf(key) === -1) return null;
  return [TIMEOUT_BIN, "-s", "TERM", "-k", "1", String(SETTING_SAVE_TIMEOUT_S),
    OMARCHY_BAR_BIN, "set", PLUGIN_ID, key, on === true ? "true" : "false", "--json"];
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    CLI_PATH: CLI_PATH,
    POLICY_PATH: POLICY_PATH,
    REPO_URL: REPO_URL,
    OMARCHY_BAR_BIN: OMARCHY_BAR_BIN,
    PLUGIN_ID: PLUGIN_ID,
    SWITCHABLE_SETTINGS: SWITCHABLE_SETTINGS,
    buildSetSettingArgv: buildSetSettingArgv,
    MIN_CLI_VERSION: MIN_CLI_VERSION,
    INSTALL_COMMAND: INSTALL_COMMAND,
    POLICY_COMMAND: POLICY_COMMAND,
    MAX_VAULTS_BYTES: MAX_VAULTS_BYTES,
    MAX_VAULTS_COUNT: MAX_VAULTS_COUNT,
    MAX_PATH_BYTES: MAX_PATH_BYTES,
    MAX_LABEL_CHARS: MAX_LABEL_CHARS,
    MAX_STATUS_BYTES: MAX_STATUS_BYTES,
    MIN_VAULT_MIB: MIN_VAULT_MIB,
    MAX_VAULT_MIB: MAX_VAULT_MIB,
    MAX_PASSWORD_BYTES: MAX_PASSWORD_BYTES,
    PASSWORD_ADVISORY_MIN_CHARS: PASSWORD_ADVISORY_MIN_CHARS,
    TEAL_ACCENT: TEAL_ACCENT,
    STATUS_TIMEOUT_MS: STATUS_TIMEOUT_MS,
    STATUS_KILL_GRACE_MS: STATUS_KILL_GRACE_MS,
    STATUS_STDERR_CAP_BYTES: STATUS_STDERR_CAP_BYTES,
    READ_TIMEOUT_MS: READ_TIMEOUT_MS,
    READ_DEADLINE_MS: READ_DEADLINE_MS,
    READ_EXIT_MISSING: READ_EXIT_MISSING,
    READ_EXIT_UNREADABLE: READ_EXIT_UNREADABLE,
    READ_EXIT_NOT_REGULAR: READ_EXIT_NOT_REGULAR,
    TIMEOUT_BIN: TIMEOUT_BIN,
    BASH_BIN: BASH_BIN,
    HEAD_BIN: HEAD_BIN,
    STAT_BIN: STAT_BIN,
    PKEXEC_BIN: PKEXEC_BIN,
    SH_BIN: SH_BIN,
    TEST_BIN: TEST_BIN,
    ID_BIN: ID_BIN,
    XDG_OPEN_BIN: XDG_OPEN_BIN,
    WL_COPY_BIN: WL_COPY_BIN,
    ERR_VAULTS_TOO_BIG: ERR_VAULTS_TOO_BIG,
    ERR_STATUS_TOO_BIG: ERR_STATUS_TOO_BIG,
    ERR_STATUS_TIMEOUT: ERR_STATUS_TIMEOUT,
    utf8ByteLength: utf8ByteLength,
    sanitizeText: sanitizeText,
    neutralizeMarkup: neutralizeMarkup,
    shortenPathMiddle: shortenPathMiddle,
    isValidVaultName: isValidVaultName,
    deriveVaultName: deriveVaultName,
    parseSemver: parseSemver,
    compareSemver: compareSemver,
    parseVersionOutput: parseVersionOutput,
    isValidAbsolutePath: isValidAbsolutePath,
    isDocumentPortalPath: isDocumentPortalPath,
    isCryptomatorVaultPath: isCryptomatorVaultPath,
    fileUrlToPath: fileUrlToPath,
    parseVaultsJson: parseVaultsJson,
    serializeVaultsJson: serializeVaultsJson,
    parseStatusJson: parseStatusJson,
    buildOpenArgv: buildOpenArgv,
    buildCloseArgv: buildCloseArgv,
    buildCreateArgv: buildCreateArgv,
    buildStatusArgv: buildStatusArgv,
    buildStatusCmdArgv: buildStatusCmdArgv,
    buildBoundedReadArgv: buildBoundedReadArgv,
    boundedReadStatus: boundedReadStatus,
    mapExitCode: mapExitCode,
    setupState: setupState,
    mergeRows: mergeRows,
    validateAddForm: validateAddForm,
    parseSizeInput: parseSizeInput,
    validateCreateForm: validateCreateForm,
    configPathForEnv: configPathForEnv
  };
}
