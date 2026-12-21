import QtQuick
import QtTest
import Quickshell
import "../.." as Plugin

// LOGIC-003 (security audit 2026-12-21): a stopped probe process still
// reports its exit later. That late report must not answer the next caller.
TestCase {
  id: tc
  name: "OppacryptProbes"

  Component {
    id: serviceComp
    Plugin.Service {}
  }

  Component {
    id: probeComp
    Plugin.FileSizeProbe {}
  }

  function test_staleExistsExitDoesNotAnswerNextCheck() {
    Quickshell.reset()
    var procs = []
    Quickshell.processHandler = function(argv, stdin, proc) {
      if (argv[0] === "/usr/bin/test") { procs.push(proc); return { async: true } }
      return { exitCode: 0, stdout: "" }
    }
    var svc = createTemporaryObject(serviceComp, tc, {
      _uidOverride: 1000,
      _autoInit: false,
      _runDirOverride: "/nonexistent"
    })
    var first = []
    var second = []
    svc.checkPathExists("/home/alex/missing.vc", function(e) { first.push(e) })
    svc.checkPathExists("/etc/passwd", function(e) { second.push(e) })
    compare(procs.length, 2)
    // The first check was stopped; its exit arrives after the second started.
    procs[0].finish(143, "", "")
    compare(second.length, 0, "a stopped check answered the next one")
    compare(first.length, 0)
    procs[1].finish(0, "", "")
    compare(second, [true])
    compare(first.length, 0)
  }

  function test_staleSizeExitDoesNotAnswerNextProbe() {
    Quickshell.reset()
    var procs = []
    Quickshell.processHandler = function(argv, stdin, proc) {
      if (argv[0] === "/usr/bin/stat") { procs.push(proc); return { async: true } }
      return { exitCode: 0, stdout: "" }
    }
    var probe = createTemporaryObject(probeComp, tc)
    var sizes = []
    probe.probe("/home/alex/a.json", function(n) { sizes.push("a:" + n) })
    probe.probe("/home/alex/b.json", function(n) { sizes.push("b:" + n) })
    compare(procs.length, 2)
    procs[0].finish(0, "10\n", "")
    compare(sizes, [], "a stopped probe answered the next one")
    procs[1].finish(0, "999999\n", "")
    compare(sizes, ["b:999999"])
  }

  function test_probeStillAnswersOnce() {
    Quickshell.reset()
    Quickshell.processHandler = function(argv) {
      if (argv[0] === "/usr/bin/stat") return { exitCode: 0, stdout: "42\n" }
      return { exitCode: 0, stdout: "" }
    }
    var probe = createTemporaryObject(probeComp, tc)
    var sizes = []
    probe.probe("/home/alex/a.json", function(n) { sizes.push(n) })
    compare(sizes, [42])
  }

  // SECRETS-001: closing the panel or locking drops a pending path check,
  // so its callback (which holds the form's password) never runs.
  function test_wipeDropsPendingPathCheck() {
    Quickshell.reset()
    var procs = []
    Quickshell.processHandler = function(argv, stdin, proc) {
      if (argv[0] === "/usr/bin/test") { procs.push(proc); return { async: true } }
      return { exitCode: 0, stdout: "" }
    }
    var svc = createTemporaryObject(serviceComp, tc, {
      _uidOverride: 1000,
      _autoInit: false,
      _runDirOverride: "/nonexistent"
    })
    var answers = []
    svc.checkPathExists("/home/alex/new.vc", function(e) { answers.push(e) })
    svc.handleSessionLockedChanged(true)
    procs[0].finish(1, "", "")
    compare(answers, [], "a dropped path check still answered")
  }
}
