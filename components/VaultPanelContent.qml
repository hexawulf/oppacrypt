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
    : mode === "cm-label" ? labelForm.inputItem
    : keyCatcher
  // list | password | add | create | cm-label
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
  readonly property var oppaRows: (!root.needsSetup && service && service.rows) ? service.rows : []
  readonly property var cmRows: (service && service.cryptomatorRows) ? service.cryptomatorRows : []
  readonly property bool hasCryptomator: cmRows.length > 0
  // W1: Cryptomator onboarding states. cmInstalled comes from the backend's
  // binary probe; cmSettingsReason is "" when settings are fine or missing.
  readonly property bool cmInstalled: !!(service && service.cryptomatorInstalled === true)
  readonly property string cmSettingsReason: (service && typeof service.cryptomatorSettingsReason === "string") ? service.cryptomatorSettingsReason : ""
  readonly property int totalRows: oppaRows.length + cmRows.length
  readonly property bool hasOwnedOpen: {
    for (let i = 0; i < rows.length; i++) {
      if (rows[i] && rows[i].canClose) return true
    }
    return false
  }
  readonly property bool hasCmLockableOpen: {
    for (let i = 0; i < cmRows.length; i++) {
      if (cmRows[i] && cmRows[i].canClose) return true
    }
    return false
  }
  readonly property bool hasAnyClosableOpen: (!root.needsSetup && hasOwnedOpen) || hasCmLockableOpen
  readonly property bool isBusy: !!(service && service.busy)
  readonly property bool needsSetup: !!(service && service.needsSetup)
  // The footer (switch and key hints) shows when either kind of vault can be used.
  readonly property bool footerVisible: (!needsSetup || hasCryptomator) && mode === "list" && !isBusy
  readonly property bool closeOnLockOn: !!(service && service.closeOnLockShown === true)
  readonly property bool closeOnLockSaving: !!(service && service.closeOnLockSaving === true)

  function toggleCloseOnLock() {
    if (!root.footerVisible || root.closeOnLockSaving) return
    if (!root.service || typeof root.service.setCloseOnLock !== "function") return
    root.service.setCloseOnLock(!root.closeOnLockOn)
  }

  Commons.Translations {
    id: tr
    directory: Qt.resolvedUrl("../i18n")
  }

  // Asks the service-owned picker for a path. The translated filter labels are
  // pushed here because the service runs without qs.Commons.
  function pickFile(purpose, startPath) {
    if (!root.service || typeof root.service.pickFile !== "function") return
    root.service.pickerTexts = {
      "vaults": tr.t("picker.filter.vaults"),
      "vault": tr.t("picker.filter.vault"),
      "all": tr.t("picker.filter.all"),
      "cryptomator": tr.t("picker.filter.cryptomator")
    }
    root.service.pickFile(purpose, startPath)
  }

  function clampSelection() {
    if (totalRows === 0) {
      selectedIndex = 0
      menuRowIndex = -1
    } else if (selectedIndex >= totalRows) {
      selectedIndex = totalRows - 1
    } else if (selectedIndex < 0) {
      selectedIndex = 0
    }
  }

  onRowsChanged: clampSelection()
  onCmRowsChanged: clampSelection()
  onNeedsSetupChanged: clampSelection()

  function resetToList() {
    mode = "list"
    menuRowIndex = -1
    unlockPath = ""
    unlockName = ""
    unlockLabel = ""
    unlockReadOnly = false
    passwordPrompt.clearField()
    createForm.clearPasswords()
    labelForm.clearForm()
    keyCatcher.forceActiveFocus()
  }

  function openLabelMode(row) {
    if (!row || isBusy || (service && service.cryptomatorLabelsDamaged)) return
    if (service && typeof service.clearLastResult === "function") service.clearLastResult()
    menuRowIndex = -1
    mode = "cm-label"
    labelForm.openForRow(row)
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

  function unlockCryptomatorRow(row) {
    if (!row || isBusy || !service || typeof service.unlockCryptomator !== "function") return
    if (typeof service.clearLastResult === "function") service.clearLastResult()
    menuRowIndex = -1
    let res = service.unlockCryptomator(row.id)
    if (res && res.ok) {
      root.closePanelRequested()
    }
  }

  // W1: Open vault… result. Invalid picks launch nothing and surface an
  // error through the service result banner; a valid pick launches
  // Cryptomator and closes the panel so its window gets the keyboard.
  function cryptomatorPickFinished(path, errorKey) {
    if (!service || typeof service.cryptomatorPickFinished !== "function") return
    let ok = service.cryptomatorPickFinished(path, errorKey)
    if (ok) root.closePanelRequested()
  }

  // W1: New vault… launches Cryptomator with no argument and closes the
  // panel; creating happens in Cryptomator's own window.
  function newCryptomatorVault() {
    if (isBusy || !service || typeof service.newCryptomatorVault !== "function") return
    let ok = service.newCryptomatorVault()
    if (ok) root.closePanelRequested()
  }

  function lockCryptomatorRow(row) {
    if (!row || isBusy || !service || typeof service.lockCryptomator !== "function") return
    if (typeof service.clearLastResult === "function") service.clearLastResult()
    menuRowIndex = -1
    service.lockCryptomator(row.id)
  }

  function showCryptomatorRow(row) {
    if (!row || isBusy || !service || typeof service.showCryptomatorInApp !== "function") return
    if (typeof service.clearLastResult === "function") service.clearLastResult()
    menuRowIndex = -1
    let res = service.showCryptomatorInApp(row.id)
    if (res && res.ok) {
      root.closePanelRequested()
    }
  }

  function openCryptomatorFolderRow(row) {
    if (!row || isBusy || !service || typeof service.openCryptomatorFolder !== "function") return
    service.openCryptomatorFolder(row.id)
  }

  function moveCursor(dy) {
    if (mode !== "list" || isBusy || totalRows === 0) return
    menuRowIndex = -1
    selectedIndex = Math.max(0, Math.min(totalRows - 1, selectedIndex + dy))
  }

  function activateSelected() {
    if (mode !== "list" || isBusy || totalRows === 0) return
    clampSelection()
    if (selectedIndex < oppaRows.length) {
      let row = oppaRows[selectedIndex]
      if (!row) return
      if (row.canClose) {
        service.closeVault(row.name)
      } else if (row.canOpen) {
        beginUnlock(row, row.readOnlyDefault === true)
      }
      return
    }
    let cm = cmRows[selectedIndex - oppaRows.length]
    if (!cm) return
    if (cm.canClose) {
      lockCryptomatorRow(cm)
    } else if (cm.canOpen) {
      unlockCryptomatorRow(cm)
    } else if (cm.canShowInApp) {
      showCryptomatorRow(cm)
    }
  }

  function copyToClipboard(text) {
    let fn = root.copyCallback
    if (typeof fn === "function") {
      fn(text)
      return
    }
    Quickshell.execDetached([Model.WL_COPY_BIN, "--", String(text)])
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
    // System file picker result (W2). Cancel is an empty path and error.
    function onFilePicked(purpose, path, errorKey) {
      if (purpose === "add" && root.mode === "add") addForm.applyPickedPath(path, errorKey)
      else if (purpose === "create" && root.mode === "create") createForm.applyPickedPath(path, errorKey)
      else if (purpose === "cryptomator" && root.mode === "list") root.cryptomatorPickFinished(path, errorKey)
    }
  }

  PanelKeyCatcher {
    id: keyCatcher
    anchors.fill: parent
    blocked: root.mode === "password" || root.mode === "add" || root.mode === "create" || root.mode === "cm-label"
    onMoveRequested: function(dx, dy) {
      if (dy !== 0) root.moveCursor(dy)
    }
    onActivateRequested: root.activateSelected()
    onCloseRequested: root.handleEscape()
    onTextKey: function(text, modifiers) { root.handleListKey(text) }
  }

  // List-mode keyboard nav: the selection cursor covers rows; the buttons are
  // reached by letter shortcuts (PanelKeyCatcher swallows Tab in list mode,
  // so Tab never reaches them). "o" = Open vault…, "N" = New vault….
  function handleListKey(text) {
    if (root.mode !== "list" || root.isBusy) return
    if (!root.needsSetup && text === "a") root.openAddMode()
    else if (!root.needsSetup && text === "n") root.openCreateMode()
    else if (text === "r" && (!root.needsSetup || root.hasCryptomator) && root.service) root.service.probeAndRefresh()
    // The Cryptomator section also shows under the setup card, so its
    // shortcuts do not depend on the Oppacrypt CLI being set up.
    else if (root.cmInstalled && text === "o" && root.service && root.service.pickerAvailable) root.pickFile("cryptomator", "")
    else if (root.cmInstalled && text === "N") root.newCryptomatorVault()
    else if (text === "c") root.toggleCloseOnLock()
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
        objectName: "headerRepoButton"
        iconText: "󰊤"
        tooltipText: Model.neutralizeMarkup(tr.t("panel.repo"))
        iconSize: Style.font.subtitle
        horizontalPadding: Style.space(6)
        verticalPadding: Style.space(4)
        onClicked: {
          Quickshell.execDetached([Model.XDG_OPEN_BIN, Model.REPO_URL])
          root.closePanelRequested()
        }
      }

      Button {
        objectName: "headerCloseAllButton"
        visible: !root.isBusy && root.mode === "list" && root.hasAnyClosableOpen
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

    // Damaged cryptomator.json warning banner (never overwrites; disables label editing).
    BorderSurface {
      objectName: "damagedCmLabelsBanner"
      visible: root.hasCryptomator && !!(root.service && root.service.cryptomatorLabelsDamaged)
      Layout.fillWidth: true
      implicitHeight: cmDmgText.implicitHeight + Style.space(10)
      radius: Style.cornerRadius
      color: Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.16)
      borderSpec: Border.flat(Commons.Color.urgent, 1)

      PlainText {
        id: cmDmgText
        anchors.fill: parent
        anchors.margins: Style.space(5)
        text: tr.t("cryptomator.labelsDamaged").arg(Model.sanitizeText(root.service ? root.service.cryptomatorLabelsError : ""))
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }
    }

    // The list below may be out of date when the CLI could not be asked.
    BorderSurface {
      objectName: "statusErrorBanner"
      visible: root.mode === "list" && !root.needsSetup && !!(root.service && (root.service.statusError !== "" || root.service.statusTimedOut))
      Layout.fillWidth: true
      implicitHeight: stText.implicitHeight + Style.space(10)
      radius: Style.cornerRadius
      color: Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.16)
      borderSpec: Border.flat(Commons.Color.urgent, 1)

      PlainText {
        id: stText
        anchors.fill: parent
        anchors.margins: Style.space(5)
        text: root.service && root.service.statusTimedOut
          ? tr.t("result.statusTimeout")
          : tr.t("result.statusFailed").arg(Model.sanitizeText(root.service ? root.service.statusError : ""))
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
      visible: root.needsSetup && !root.isBusy && root.mode === "list"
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
      onBrowseRequested: function(startPath) { root.pickFile("add", startPath) }
    }

    CreateForm {
      id: createForm
      objectName: "createForm"
      visible: !root.needsSetup && !root.isBusy && root.mode === "create"
      Layout.fillWidth: true
      service: root.service
      strings: tr
      onCancelled: root.resetToList()
      onBrowseRequested: function(startPath) { root.pickFile("create", startPath) }
    }

    // 3b. Cryptomator custom label form (§2.3).
    LabelForm {
      id: labelForm
      objectName: "cmLabelForm"
      visible: !root.isBusy && root.mode === "cm-label"
      Layout.fillWidth: true
      service: root.service
      strings: tr
      onSubmitted: root.resetToList()
      onCancelled: root.resetToList()
    }

    // 4. Empty state when no Oppacrypt vaults are configured and no Cryptomator vaults exist.
    ColumnLayout {
      objectName: "emptyState"
      visible: !root.needsSetup && !root.isBusy && root.mode === "list" && root.rows.length === 0 && !root.hasCryptomator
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

      // W1/A5: one caption line when Cryptomator is not installed, only in
      // this empty state (no Oppacrypt vaults). No install command, no link.
      PlainText {
        objectName: "emptyCryptomatorTip"
        visible: !root.cmInstalled
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        text: tr.t("cryptomator.notInstalledTip")
        font.pixelSize: Style.font.caption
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

    // 4b. Compact Oppacrypt buttons when only Cryptomator vaults exist (§2.4).
    RowLayout {
      objectName: "compactOppacryptEmpty"
      visible: !root.needsSetup && !root.isBusy && root.mode === "list" && root.rows.length === 0 && root.hasCryptomator
      Layout.fillWidth: true
      spacing: Style.space(8)

      Button {
        objectName: "compactAddButton"
        text: Model.neutralizeMarkup(tr.t("empty.add"))
        bordered: true
        focusable: true
        enabled: !(root.service && root.service.vaultsFileDamaged)
        onClicked: root.openAddMode()
      }

      Button {
        objectName: "compactCreateButton"
        text: Model.neutralizeMarkup(tr.t("empty.create"))
        bordered: true
        focusable: true
        onClicked: root.openCreateMode()
      }

      Item { Layout.fillWidth: true }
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

    // 6. Cryptomator section (W1): shown whenever the Cryptomator app is
    // installed. With vaults: the unchanged rows plus one compact button
    // row at the end. Without vaults: one line (empty hint or a sanitized
    // warning reason) plus the same two buttons. Absent only when
    // Cryptomator is not installed (the empty state carries a tip instead).
    ColumnLayout {
      objectName: "cryptomatorSection"
      visible: !root.isBusy && root.mode === "list" && root.cmInstalled
      Layout.fillWidth: true
      spacing: Style.space(6)

      PanelSeparator {
        Layout.fillWidth: true
      }

      PanelSectionHeader {
        objectName: "cryptomatorSectionHeader"
        Layout.fillWidth: true
        text: tr.t("cryptomator.section")
      }

      // W1: settings exist but are unreadable -> sanitized warning reason.
      PlainText {
        objectName: "cryptomatorSettingsWarning"
        visible: root.cmRows.length === 0 && root.cmSettingsReason !== ""
        Layout.fillWidth: true
        text: Model.sanitizeText(root.cmSettingsReason)
        font.pixelSize: Style.font.caption
        color: Commons.Color.urgent
        wrapMode: Text.WordWrap
      }

      // W1: installed, no vaults yet (or no settings file yet).
      PlainText {
        objectName: "cryptomatorEmptyHint"
        visible: root.cmRows.length === 0 && root.cmSettingsReason === ""
        Layout.fillWidth: true
        text: tr.t("cryptomator.empty")
        font.pixelSize: Style.font.caption
        opacity: 0.85
        wrapMode: Text.WordWrap
      }

      Repeater {
        model: root.cmRows
        delegate: CryptomatorRow {
          required property var modelData
          required property int index
          readonly property int flatIndex: root.oppaRows.length + index
          row: modelData
          strings: tr
          selected: root.selectedIndex === flatIndex
          menuOpen: root.menuRowIndex === flatIndex
          disabled: root.isBusy
          labelsDisabled: !!(root.service && root.service.cryptomatorLabelsDamaged)
          onRowHovered: root.selectedIndex = flatIndex
          onUnlockRequested: root.unlockCryptomatorRow(modelData)
          onLockRequested: root.lockCryptomatorRow(modelData)
          onShowInAppRequested: root.showCryptomatorRow(modelData)
          onFolderRequested: root.openCryptomatorFolderRow(modelData)
          onEditLabelRequested: root.openLabelMode(modelData)
          onMenuToggled: root.menuRowIndex = (root.menuRowIndex === flatIndex ? -1 : flatIndex)
        }
      }

      // W1: the same two buttons in one compact row at the end of the
      // section, in every installed state. Open vault… needs the system
      // picker (A8: hidden while no FileChooser portal exists); New vault…
      // launches Cryptomator directly. Both are disabled while busy.
      RowLayout {
        objectName: "cryptomatorActions"
        Layout.fillWidth: true
        spacing: Style.space(8)

        Button {
          objectName: "cmOpenVaultButton"
          visible: !!(root.service && root.service.pickerAvailable)
          text: Model.neutralizeMarkup(tr.t("cryptomator.openVault"))
          bordered: true
          focusable: true
          enabled: !root.isBusy
          fontSize: Style.font.caption
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(4)
          onClicked: root.pickFile("cryptomator", "")
        }

        Button {
          objectName: "cmNewVaultButton"
          text: Model.neutralizeMarkup(tr.t("cryptomator.newVault"))
          bordered: true
          focusable: true
          enabled: !root.isBusy
          fontSize: Style.font.caption
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(4)
          onClicked: root.newCryptomatorVault()
        }

        Item { Layout.fillWidth: true }
      }
    }

    PanelSeparator {
      visible: root.footerVisible
      Layout.fillWidth: true
    }

    // Close-on-lock switch ("c"). Saved by Omarchy in shell.json.
    RowLayout {
      objectName: "closeOnLockRow"
      visible: root.footerVisible
      Layout.fillWidth: true
      spacing: Style.space(8)

      PlainText {
        objectName: "closeOnLockLabel"
        Layout.fillWidth: true
        text: tr.t("settings.closeOnLock")
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap

        TapHandler { onTapped: root.toggleCloseOnLock() }
      }

      ToggleSwitch {
        objectName: "closeOnLockSwitch"
        checked: root.closeOnLockOn
        busy: root.closeOnLockSaving
        onToggled: root.toggleCloseOnLock()
      }
    }

    PlainText {
      visible: root.footerVisible
      Layout.fillWidth: true
      text: tr.t("footer.keys")
      font.pixelSize: Style.font.caption
      opacity: 0.85
      wrapMode: Text.WordWrap
    }
  }
}
