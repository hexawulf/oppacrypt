pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Dialogs

// The plugin's one system file picker, owned by the service (Service.qml)
// so it survives panel close and is shared by every monitor. Wraps
// FileDialog: with the Omarchy qtengine theme this is the desktop's
// xdg-desktop-portal file chooser; without a portal Qt shows its own
// fallback dialog. The service configures the dialog per purpose (mode,
// filters, start folder, proposed name) and converts the resulting URL to
// a path with Model.fileUrlToPath. This component only owns the dialog and
// reports the raw result; it never decides what a path means.
Item {
  id: root
  visible: false

  signal resolved(string purpose, url fileUrl)
  signal dismissed(string purpose)

  property string _purpose: ""

  // config: { save, nameFilters, defaultSuffix, currentFolder, selectedFile }
  function open(purpose, config) {
    _purpose = purpose
    var c = config || {}
    dialog.fileMode = c.save === true ? FileDialog.SaveFile : FileDialog.OpenFile
    dialog.nameFilters = c.nameFilters || []
    dialog.defaultSuffix = c.defaultSuffix || ""
    dialog.currentFolder = c.currentFolder || ""
    // Only a proposed name is set (Create). Setting an empty selectedFile
    // makes Qt log "Cannot set  as a selected file"; a name left from an
    // earlier pick is harmless, as only a file the user accepts is reported.
    if (c.selectedFile) dialog.selectedFile = c.selectedFile
    dialog.open()
  }

  FileDialog {
    id: dialog
    onAccepted: root.resolved(root._purpose, selectedFile)
    onRejected: root.dismissed(root._purpose)
  }
}
