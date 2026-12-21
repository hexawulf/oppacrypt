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
  // From the bar: bar.shell only carries the lock state for whole-bar plugins.
  readonly property var barHost: bar
  readonly property bool sessionLocked: !!(barHost && barHost.sessionLocked === true)

  function syncSettings() {
    if (service) service.settings = settings || {}
  }

  // Every monitor has its own bar and panel but they share one service, so a
  // closed panel must not report "closed" unless it was the open one.
  onSettingsChanged: syncSettings()
  onOpenedChanged: if (service) service.panelOpen = root.opened
  onServiceChanged: {
    syncSettings()
    if (service && root.opened) service.panelOpen = true
  }
  onSessionLockedChanged: {
    if (service && typeof service.handleSessionLockedChanged === "function") {
      service.handleSessionLockedChanged(sessionLocked)
    }
  }
  Component.onCompleted: syncSettings()

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  // Fallback service if loaded in a host without serviceFor() support.
  Service {
    id: localService
    _autoInit: false
  }

  Connections {
    target: root.service
    // Critical: Omarchy keeps the card until it is dismissed. A normal toast
    // runs out behind the lock screen, and the user would never see that a
    // vault stayed open.
    function onNotificationRequested() {
      var names = root.service.takeLockNotice()
      if (root.service.takeLockCheckFailed()) {
        Quickshell.execDetached([
          "omarchy-notification-send", "-u", "critical",
          Model.neutralizeMarkup(strings.t("notify.lockFailedTitle")),
          Model.neutralizeMarkup(strings.t("notify.lockCheckFailed"))
        ])
      }
      if (names === "") return
      Quickshell.execDetached([
        "omarchy-notification-send", "-u", "critical",
        Model.neutralizeMarkup(strings.t("notify.lockFailedTitle")),
        Model.neutralizeMarkup(strings.t("notify.lockFailedBody").arg(names))
      ])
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
        objectName: "barIcon"
        color: root.setting("matchBar", false) === true ? root.barForeground : tealColor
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
    objectName: "keyboardPanel"
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.opened
    yielding: !!(root.service && (root.service.awaitingPolkit || root.service.pickerOpen))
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
