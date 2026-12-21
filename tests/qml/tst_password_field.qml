import QtQuick
import QtTest
import "../../components" as Components

// LOGGING-003 (security audit 2026-12-21): a revealed password must not be
// selectable, so it cannot reach the primary selection or the clipboard.
Item {
  id: host
  width: 400
  height: 120

  Components.Field {
    id: pw
    width: 300
    password: true
    revealed: true
  }

  Components.Field {
    id: plain
    y: 50
    width: 300
  }

  TestCase {
    name: "OppacryptPasswordField"
    when: windowShown

    function init() {
      pw.text = "canary-pass-123"
      plain.text = "/home/alex/vault.vc"
      pw.forceActiveFocus()
    }

    function test_passwordFieldIsNotMouseSelectable() {
      compare(pw.selectByMouse, false)
      compare(plain.selectByMouse, true, "plain fields keep mouse selection")
      mouseDrag(pw, 4, pw.height / 2, pw.width - 8, 0)
      compare(pw.selectedText, "")
    }

    function test_passwordFieldDropsAnySelection() {
      pw.selectAll()
      compare(pw.selectedText, "", "selectAll() left a selection")
      pw.select(0, 5)
      compare(pw.selectedText, "")
      plain.selectAll()
      compare(plain.selectedText, "/home/alex/vault.vc", "plain fields keep selection")
    }

    function test_passwordFieldBlocksSelectAllAndCopyKeys() {
      keySequence(StandardKey.SelectAll)
      compare(pw.selectedText, "")
      keySequence(StandardKey.Copy)
      keySequence(StandardKey.Cut)
      compare(pw.text, "canary-pass-123", "Cut removed the text")
      keyClick(Qt.Key_A, Qt.ControlModifier)
      compare(pw.selectedText, "")
      keyClick(Qt.Key_Delete, Qt.ShiftModifier)
      compare(pw.text, "canary-pass-123", "Shift+Delete cut the text")
    }

    function test_maskedFieldStillTakesTyping() {
      pw.revealed = false
      pw.text = ""
      keyClick(Qt.Key_A)
      keyClick(Qt.Key_B)
      compare(pw.text, "ab")
      pw.revealed = true
    }
  }
}
