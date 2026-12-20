pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "components" as Components
import "lib/Model.js" as Model

// Bar widget entry point for hexawulf.oppacrypt.
// Owns only the bar button, KeyboardPanel shell, and safe IPC target.
Panel {
  id: root
  moduleName: "hexawulf.oppacrypt"
  ipcTarget: "hexawulf.oppacrypt"
  manageIpc: false

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property var sharedService: bar && bar.shell && typeof bar.shell.serviceFor === "function"
    ? bar.shell.serviceFor(moduleName) : null
  readonly property var service: sharedService || localService
  readonly property bool sessionLocked: !!(bar && bar.shell && bar.shell.sessionLocked === true)

  function syncServiceState() {
    if (!service) return
    service.settings = settings || {}
    service.panelOpen = root.opened
  }

  onSettingsChanged: syncServiceState()
  onOpenedChanged: syncServiceState()
  onServiceChanged: syncServiceState()
  onSessionLockedChanged: {
    if (service && typeof service.handleSessionLockedChanged === "function") {
      service.handleSessionLockedChanged(sessionLocked)
    }
  }
  Component.onCompleted: syncServiceState()

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  // Fallback service if loaded in a host without serviceFor() support.
  Service {
    id: localService
  }

  Connections {
    target: root.service
    function onNotificationRequested(title, body) {
      if (root.bar) {
        // Values are already stripped of control/bidi chars and markup-neutralized.
        let t = Model.neutralizeMarkup(title)
        let b = Model.neutralizeMarkup(body)
        Quickshell.execDetached(["omarchy-notification-send", t, b])
      }
    }
  }

  BarIconButton {
    id: button
    objectName: "barButton"
    anchors.fill: parent
    bar: root.bar
    tooltipText: {
      var n = root.service ? root.service.openCount : 0
      var raw = n > 0
        ? strings.tn("bar.tooltip.open", n).arg(Commons.I18n.formatNumber(n))
        : strings.t("bar.tooltip.none")
      return Model.neutralizeMarkup(raw)
    }
    iconComponent: Component {
      Components.OppacryptIcon {
        open: root.service ? root.service.openCount > 0 : false
      }
    }
    // Left click toggles the panel; right click does nothing (spec §2.2).
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton) {
        root.toggle()
      }
    }
  }

  KeyboardPanel {
    id: keyboardPanel
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.opened
    yielding: !!(root.service && root.service.awaitingPolkit)
    focusTarget: loadedContent ? loadedContent.keyTarget : null
    contentWidth: fittedContentWidth(Style.space(420))
    contentHeight: fittedContentHeight(loadedContentHeight > 0 ? loadedContentHeight : Style.space(260))

    content: Component {
      Components.VaultPanelContent {
        service: root.service
        onClosePanelRequested: root.close()
      }
    }
  }

  // Safe IPC target: panel open/close/toggle and closing vaults only.
  // Never accepts a password or triggers openVault / createVault.
  ShellIpc {
    target: root.ipcTarget

    function open(): void { root.open() }
    function close(): void { root.close() }
    function toggle(): void { root.toggle() }
    function closeVault(name: string): void {
      if (root.service && typeof name === "string" && name !== "") {
        root.service.closeVault(name)
      }
    }
    function closeAll(): void {
      if (root.service) {
        root.service.closeAllOwnedVaults(false)
      }
    }
  }
}
