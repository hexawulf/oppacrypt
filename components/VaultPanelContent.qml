pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../lib/Model.js" as Model

// Standalone panel body Item. Accepts `service` as a property so QML tests
// and offscreen screenshot renders can drive every state with a fake service.
Item {
  id: root

  required property var service
  // KeyboardPanel focuses this on open and when polkit's window is gone.
  readonly property Item keyTarget: mode === "password" ? passwordPrompt.inputItem
    : mode === "add" ? addForm.inputItem
    : mode === "create" ? createForm.inputItem
    : keyCatcher
  // list | password | add | create
  property string mode: "list"
  property int selectedIndex: 0
  property int menuRowIndex: -1

  // Target vault currently being unlocked in password mode.
  property string unlockPath: ""
  property string unlockName: ""
  property string unlockLabel: ""
  property bool unlockReadOnly: false

  // Optional custom copy callback for tests; falls back to wl-copy.
  property var copyCallback: null

  signal closePanelRequested()

  implicitWidth: Style.space(396)
  implicitHeight: mainColumn.implicitHeight

  readonly property var rows: service && service.rows ? service.rows : []
  readonly property bool hasOwnedOpen: {
    for (let i = 0; i < rows.length; i++) {
      if (rows[i] && rows[i].canClose) return true
    }
    return false
  }
  readonly property bool isBusy: !!(service && service.busy)
  readonly property bool needsSetup: !!(service && service.needsSetup)

  Commons.Translations {
    id: tr
    directory: Qt.resolvedUrl("../i18n")
  }

  function clampSelection() {
    if (rows.length === 0) {
      selectedIndex = 0
      menuRowIndex = -1
    } else if (selectedIndex >= rows.length) {
      selectedIndex = rows.length - 1
    } else if (selectedIndex < 0) {
      selectedIndex = 0
    }
  }

  onRowsChanged: clampSelection()

  function resetToList() {
    mode = "list"
    menuRowIndex = -1
    unlockPath = ""
    unlockName = ""
    unlockLabel = ""
    unlockReadOnly = false
    passwordPrompt.clearField()
    createForm.clearPasswords()
    keyCatcher.forceActiveFocus()
  }

  function beginUnlock(row, readOnly) {
    if (!row || isBusy) return
    if (service && typeof service.clearLastResult === "function") service.clearLastResult()
    menuRowIndex = -1
    unlockPath = row.path
    unlockName = row.name
    unlockLabel = row.label
    unlockReadOnly = readOnly === true
    mode = "password"
    passwordPrompt.clearAndFocus()
  }

  function openAddMode() {
    if (isBusy || needsSetup) return
    if (service && typeof service.clearLastResult === "function") service.clearLastResult()
    menuRowIndex = -1
    mode = "add"
    addForm.resetAndFocus()
  }

  function openCreateMode() {
    if (isBusy || needsSetup) return
    if (service && typeof service.clearLastResult === "function") service.clearLastResult()
    menuRowIndex = -1
    mode = "create"
    createForm.resetAndFocus()
  }

  function handleEscape() {
    if (isBusy) return
    if (menuRowIndex >= 0) {
      menuRowIndex = -1
      return
    }
    if (mode !== "list") {
      resetToList()
      return
    }
    root.closePanelRequested()
  }

  function moveCursor(dy) {
    if (mode !== "list" || isBusy || rows.length === 0) return
    menuRowIndex = -1
    selectedIndex = Math.max(0, Math.min(rows.length - 1, selectedIndex + dy))
  }

  function activateSelected() {
    if (mode !== "list" || isBusy || rows.length === 0) return
    clampSelection()
    var row = rows[selectedIndex]
    if (!row) return
    if (row.canClose) {
      service.closeVault(row.name)
    } else if (row.canOpen) {
      beginUnlock(row, row.readOnlyDefault === true)
    }
  }

  function copyToClipboard(text) {
    let fn = root.copyCallback
    if (typeof fn === "function") {
      fn(text)
      return
    }
    Quickshell.execDetached(["wl-copy", "--", String(text)])
  }

  function formatResultMessage(res) {
    if (!res || !res.messageKey) return ""
    var base = tr.t(res.messageKey)
    if (res.messageKey === "result.other") {
      return base.arg(Model.sanitizeText(res.detail || ""))
    }
    return base
  }

  Connections {
    target: root.service
    function onOperationFinished(action, exitCode, kind, focusPassword) {
      if (exitCode === 0 && (action === "open" || action === "create")) {
        root.resetToList()
      } else if (focusPassword && root.mode === "password") {
        passwordPrompt.clearAndFocus()
      } else if (kind === "dismissed" && root.mode === "password") {
        passwordPrompt.clearField()
      }
    }
    // Panel closed or screen locked. The content outlives both.
    function onWipeRequested() { root.resetToList() }
  }

  PanelKeyCatcher {
    id: keyCatcher
    anchors.fill: parent
    blocked: root.mode === "password" || root.mode === "add" || root.mode === "create"
    onMoveRequested: function(dx, dy) {
      if (dy !== 0) root.moveCursor(dy)
    }
    onActivateRequested: root.activateSelected()
    onCloseRequested: root.handleEscape()
    onTextKey: function(text, modifiers) {
      if (root.mode !== "list" || root.isBusy || root.needsSetup) return
      if (text === "a") root.openAddMode()
      else if (text === "n") root.openCreateMode()
      else if (text === "r" && root.service) root.service.probeAndRefresh()
    }
  }

  ColumnLayout {
    id: mainColumn
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    spacing: Style.space(10)

    // Header row with decorative Oppacrypt avatar (36x36, non-focusable).
    RowLayout {
      Layout.fillWidth: true
      spacing: Style.space(10)

      Image {
        objectName: "headerAvatar"
        source: Qt.resolvedUrl("../assets/oppacrypt-128.png")
        Layout.preferredWidth: 36
        Layout.preferredHeight: 36
        sourceSize.width: 72
        sourceSize.height: 72
        fillMode: Image.PreserveAspectFit
        smooth: true
        focus: false
        activeFocusOnTab: false
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.space(1)

        PlainText {
          Layout.fillWidth: true
          text: tr.t("app.name")
          font.pixelSize: Style.font.title
          font.bold: true
          elide: Text.ElideRight
        }

        PlainText {
          Layout.fillWidth: true
          text: {
            if (!root.service) return tr.t("app.subtitle")
            if (root.service.openCount > 0) {
              return tr.tn("bar.tooltip.open", root.service.openCount).arg(Commons.I18n.formatNumber(root.service.openCount))
            }
            return tr.t("app.subtitle")
          }
          font.pixelSize: Style.font.caption
          opacity: 0.8
          elide: Text.ElideRight
        }
      }

      Button {
        objectName: "headerCloseAllButton"
        visible: !root.needsSetup && !root.isBusy && root.mode === "list" && root.hasOwnedOpen
        text: Model.neutralizeMarkup(tr.t("panel.closeAll"))
        bordered: true
        enabled: !root.isBusy
        fontSize: Style.font.caption
        horizontalPadding: Style.space(8)
        verticalPadding: Style.space(4)
        onClicked: root.service.closeAllOwnedVaults(false)
      }

      Button {
        objectName: "headerBackButton"
        visible: root.mode !== "list" && !root.isBusy
        text: Model.neutralizeMarkup(tr.t("panel.back"))
        bordered: true
        fontSize: Style.font.caption
        horizontalPadding: Style.space(8)
        verticalPadding: Style.space(4)
        onClicked: root.resetToList()
      }
    }

    PanelSeparator { Layout.fillWidth: true }

    // Damaged vaults.json warning banner (never overwrites).
    BorderSurface {
      objectName: "damagedVaultsBanner"
      visible: !!(root.service && root.service.vaultsFileDamaged)
      Layout.fillWidth: true
      implicitHeight: dmgText.implicitHeight + Style.space(10)
      radius: Style.cornerRadius
      color: Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.16)
      borderSpec: Border.flat(Commons.Color.urgent, 1)

      PlainText {
        id: dmgText
        anchors.fill: parent
        anchors.margins: Style.space(5)
        text: tr.t("vaults.damaged").arg(Model.sanitizeText(root.service ? root.service.vaultsFileError : ""))
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }
    }

    // The list below may be out of date when the CLI could not be asked.
    BorderSurface {
      objectName: "statusErrorBanner"
      visible: root.mode === "list" && !root.needsSetup && !!(root.service && root.service.statusError)
      Layout.fillWidth: true
      implicitHeight: stText.implicitHeight + Style.space(10)
      radius: Style.cornerRadius
      color: Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.16)
      borderSpec: Border.flat(Commons.Color.urgent, 1)

      PlainText {
        id: stText
        anchors.fill: parent
        anchors.margins: Style.space(5)
        text: tr.t("result.statusFailed").arg(Model.sanitizeText(root.service ? root.service.statusError : ""))
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }
    }

    // Operation feedback banner (the password prompt renders its own).
    BorderSurface {
      objectName: "resultBanner"
      visible: (root.mode === "list" || root.mode === "create") && !root.isBusy && !!(root.service && root.service.lastResult && root.service.lastResult.messageKey)
      Layout.fillWidth: true
      implicitHeight: resText.implicitHeight + Style.space(10)
      radius: Style.cornerRadius
      color: (root.service && root.service.lastResult && root.service.lastResult.neutral)
        ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
        : Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.16)
      borderSpec: Border.flat(
        (root.service && root.service.lastResult && root.service.lastResult.neutral)
          ? Commons.Color.accent
          : Commons.Color.urgent,
        1
      )

      PlainText {
        id: resText
        anchors.fill: parent
        anchors.margins: Style.space(5)
        text: root.formatResultMessage(root.service ? root.service.lastResult : null)
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }
    }

    // Working state banner with spinner (inputs locked, KeyboardPanel yielding while polkit asks).
    BorderSurface {
      objectName: "workingCard"
      visible: root.isBusy
      Layout.fillWidth: true
      implicitHeight: workRow.implicitHeight + Style.space(16)
      radius: Style.cornerRadius
      color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
      borderSpec: Border.flat(Model.TEAL_ACCENT, 1.5)

      RowLayout {
        id: workRow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Style.space(8)
        spacing: Style.space(10)

        // Constant-rate linear spinner respecting Style.duration().
        Item {
          Layout.preferredWidth: 18
          Layout.preferredHeight: 18
          Rectangle {
            id: spinnerRing
            anchors.fill: parent
            radius: 9
            color: "transparent"
            border.width: 2
            border.color: Model.TEAL_ACCENT
            Rectangle {
              width: 6
              height: 6
              radius: 3
              color: Commons.Color.popups.background
              anchors.top: parent.top
              anchors.horizontalCenter: parent.horizontalCenter
              anchors.topMargin: -1
            }
            RotationAnimation on rotation {
              running: root.isBusy && Style.duration(900) > 0
              from: 0
              to: 360
              duration: 900
              loops: Animation.Infinite
            }
          }
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: Style.space(2)

          PlainText {
            Layout.fillWidth: true
            font.bold: true
            text: {
              if (!root.service) return ""
              var op = root.service.activeOp
              var tgt = Model.shortenPathMiddle(root.service.activeTarget || "", 30)
              if (op === "open") return tr.t("working.open").arg(tgt)
              if (op === "close") return tr.t("working.close").arg(tgt)
              if (op === "create") return tr.t("working.create").arg(tgt)
              return tr.t("working.closeAll")
            }
            elide: Text.ElideRight
          }

          PlainText {
            visible: !!(root.service && root.service.awaitingPolkit)
            Layout.fillWidth: true
            text: tr.t("working.polkit")
            font.pixelSize: Style.font.caption
            opacity: 0.85
            wrapMode: Text.WordWrap
          }
        }
      }
    }

    // 1. Setup card when CLI or polkit policy is missing/outdated.
    SetupCard {
      objectName: "setupCard"
      visible: root.needsSetup && !root.isBusy
      Layout.fillWidth: true
      setupInfo: root.service ? root.service.setupInfo : null
      strings: tr
      onCopyCommandRequested: function(cmd) { root.copyToClipboard(cmd) }
      onRefreshRequested: if (root.service) root.service.probeAndRefresh()
    }

    // 2. Password prompt state.
    PasswordPrompt {
      id: passwordPrompt
      objectName: "passwordPrompt"
      visible: !root.needsSetup && !root.isBusy && root.mode === "password"
      Layout.fillWidth: true
      strings: tr
      vaultPath: root.unlockPath
      vaultName: root.unlockName
      vaultLabel: root.unlockLabel
      readOnly: root.unlockReadOnly
      busy: root.isBusy
      errorMessage: root.formatResultMessage(root.service ? root.service.lastResult : null)
      errorNeutral: !!(root.service && root.service.lastResult && root.service.lastResult.neutral)
      onSubmitted: function(pw) {
        if (root.service) {
          root.service.openVault(root.unlockPath, root.unlockName, pw, root.unlockReadOnly)
        }
      }
      onCancelled: root.resetToList()
    }

    // 3. Add and Create forms.
    AddForm {
      id: addForm
      objectName: "addForm"
      visible: !root.needsSetup && !root.isBusy && root.mode === "add"
      Layout.fillWidth: true
      service: root.service
      strings: tr
      onSubmitted: root.resetToList()
      onCancelled: root.resetToList()
    }

    CreateForm {
      id: createForm
      objectName: "createForm"
      visible: !root.needsSetup && !root.isBusy && root.mode === "create"
      Layout.fillWidth: true
      service: root.service
      strings: tr
      onCancelled: root.resetToList()
    }

    // 4. Empty state when no vaults are configured and none are open.
    ColumnLayout {
      objectName: "emptyState"
      visible: !root.needsSetup && !root.isBusy && root.mode === "list" && root.rows.length === 0
      Layout.fillWidth: true
      spacing: Style.space(10)

      Image {
        source: Qt.resolvedUrl("../assets/oppacrypt-128.png")
        Layout.alignment: Qt.AlignHCenter
        Layout.preferredWidth: 56
        Layout.preferredHeight: 56
        sourceSize.width: 112
        sourceSize.height: 112
        fillMode: Image.PreserveAspectFit
        smooth: true
        focus: false
        activeFocusOnTab: false
      }

      PlainText {
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        text: tr.t("empty.title")
        font.pixelSize: Style.font.subtitle
        font.bold: true
        wrapMode: Text.WordWrap
      }

      PlainText {
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        text: tr.t("empty.body")
        font.pixelSize: Style.font.body
        wrapMode: Text.WordWrap
        opacity: 0.85
      }

      RowLayout {
        Layout.alignment: Qt.AlignHCenter
        spacing: Style.space(8)

        Button {
          objectName: "emptyAddButton"
          text: Model.neutralizeMarkup(tr.t("empty.add"))
          bordered: true
          focusable: true
          enabled: !(root.service && root.service.vaultsFileDamaged)
          onClicked: root.openAddMode()
        }

        Button {
          objectName: "emptyCreateButton"
          text: Model.neutralizeMarkup(tr.t("empty.create"))
          bordered: true
          focusable: true
          onClicked: root.openCreateMode()
        }
      }
    }

    // 5. Vault list state.
    ColumnLayout {
      objectName: "vaultList"
      visible: !root.needsSetup && !root.isBusy && root.mode === "list" && root.rows.length > 0
      Layout.fillWidth: true
      spacing: Style.space(6)

      Repeater {
        model: root.rows
        delegate: VaultRow {
          required property var modelData
          required property int index
          row: modelData
          strings: tr
          selected: root.selectedIndex === index
          menuOpen: root.menuRowIndex === index
          disabled: root.isBusy
          onRowHovered: root.selectedIndex = index
          onOpenRequested: function(ro) { root.beginUnlock(modelData, ro) }
          onCloseRequested: root.service.closeVault(modelData.name)
          onFolderRequested: root.service.openFolderFor(modelData.mountpoint)
          onAddRequested: root.service.addVault(modelData.path, modelData.name, false)
          onRemoveRequested: {
            root.menuRowIndex = -1
            root.service.removeVault(modelData.path)
          }
          onMenuToggled: root.menuRowIndex = (root.menuRowIndex === index ? -1 : index)
        }
      }

      RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Style.space(4)
        spacing: Style.space(8)

        Button {
          objectName: "listAddButton"
          text: Model.neutralizeMarkup(tr.t("panel.add"))
          bordered: true
          focusable: true
          enabled: !(root.service && root.service.vaultsFileDamaged)
          onClicked: root.openAddMode()
        }

        Button {
          objectName: "listCreateButton"
          text: Model.neutralizeMarkup(tr.t("panel.create"))
          bordered: true
          focusable: true
          onClicked: root.openCreateMode()
        }

        Item { Layout.fillWidth: true }

        Button {
          objectName: "listRefreshButton"
          text: Model.neutralizeMarkup(tr.t("panel.refresh"))
          bordered: true
          focusable: true
          onClicked: if (root.service) root.service.probeAndRefresh()
        }
      }
    }

    PanelSeparator {
      visible: !root.needsSetup && root.mode === "list" && !root.isBusy
      Layout.fillWidth: true
    }

    PlainText {
      visible: !root.needsSetup && root.mode === "list" && !root.isBusy
      Layout.fillWidth: true
      text: tr.t("footer.keys")
      font.pixelSize: Style.font.caption
      opacity: 0.85
      wrapMode: Text.WordWrap
    }
  }
}
