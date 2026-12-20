pragma Singleton
import QtQuick

// Test stub for Quickshell.Services.SystemTray.
// Uses real QtObject instances for SystemTrayItem and QsMenuEntry (matching real
// Quickshell's QObject types so Instantiator/Repeater preserve methods and signals).
// Records every click on every top-level and submenu entry.
QtObject {
  id: tray

  readonly property QtObject items: QtObject {
    id: itemsModel
    property var values: []
  }

  // Every triggered() call across all stubbed menu entries is recorded here.
  property var clickedEntries: []
  property int _menuRevision: 0

  signal menuRevisionChangedSignal()

  property Component _entryComp: Component {
    QtObject {
      id: entry
      property string itemId: ""
      property string text: ""
      property bool isSeparator: false
      property bool hasChildren: false
      property bool enabled: true
      property var children: []
      property bool isTopLevel: true
      property string parentText: ""
      property int childIndex: -1
      property bool _stale: false
      property var _onTriggered: null

      function triggered() {
        tray._recordClick({
          itemId: entry.itemId,
          text: entry.text,
          isTopLevel: entry.isTopLevel,
          parentText: entry.parentText,
          childIndex: entry.childIndex,
          stale: entry._stale === true
        })
        if (typeof entry._onTriggered === "function") entry._onTriggered()
      }
    }
  }

  property Component _menuHandleComp: Component {
    QtObject {
      property var children: []
    }
  }

  property Component _itemComp: Component {
    QtObject {
      id: itemObj
      property string id: ""
      property string title: ""
      property bool hasMenu: false
      property var menu: null

      function setMenuEntries(nextSpecs) {
        if (itemObj.menu && itemObj.menu.children) {
          tray._markStale(itemObj.menu.children)
        }
        if (nextSpecs === null) {
          itemObj.menu = null
          itemObj.hasMenu = false
        } else {
          var built = tray._buildEntries(itemObj.id, nextSpecs)
          var handle = tray._menuHandleComp.createObject(itemObj, { children: built })
          itemObj.menu = handle
          itemObj.hasMenu = true
        }
        tray._menuRevision += 1
        tray.menuRevisionChangedSignal()
        itemsModel.values = itemsModel.values.slice(0)
      }
    }
  }

  function reset() {
    var old = itemsModel.values
    itemsModel.values = []
    for (var i = 0; i < old.length; i++) {
      if (old[i] && typeof old[i].destroy === "function") old[i].destroy()
    }
    clickedEntries = []
    _menuRevision = 0
  }

  function setItems(list) {
    itemsModel.values = Array.isArray(list) ? list.slice(0) : []
    _menuRevision += 1
    menuRevisionChangedSignal()
  }

  function _recordClick(info) {
    clickedEntries = clickedEntries.concat([info])
  }

  function _buildEntries(itemId, entrySpecs) {
    var entries = []
    if (!Array.isArray(entrySpecs)) return entries
    for (var i = 0; i < entrySpecs.length; i++) {
      entries.push(makeEntry(itemId, entrySpecs[i]))
    }
    return entries
  }

  function makeEntry(itemId, spec) {
    var s = spec || {}
    var text = typeof s.text === "string" ? s.text : ""
    var isSep = s.isSeparator === true
    var rawKids = Array.isArray(s.children) ? s.children : []
    var entryObj = _entryComp.createObject(tray, {
      itemId: itemId,
      text: text,
      isSeparator: isSep,
      hasChildren: !isSep && rawKids.length > 0,
      enabled: s.enabled !== undefined ? s.enabled === true : !isSep,
      isTopLevel: true,
      parentText: "",
      childIndex: -1,
      _onTriggered: typeof s.onTriggered === "function" ? s.onTriggered : null
    })
    var kids = []
    for (var i = 0; i < rawKids.length; i++) {
      var kSpec = rawKids[i]
      var isObj = kSpec && typeof kSpec === "object"
      var kText = isObj ? String(kSpec.text || "") : String(kSpec || "")
      var kEnabled = isObj && kSpec.enabled !== undefined ? kSpec.enabled === true : true
      var kCb = isObj && typeof kSpec.onTriggered === "function" ? kSpec.onTriggered : null
      var childObj = _entryComp.createObject(entryObj, {
        itemId: itemId,
        text: kText,
        isSeparator: false,
        hasChildren: false,
        enabled: kEnabled,
        isTopLevel: false,
        parentText: text,
        childIndex: i,
        _onTriggered: kCb
      })
      kids.push(childObj)
    }
    entryObj.children = kids
    return entryObj
  }

  function _markStale(entries) {
    if (!entries || entries.length === undefined) return
    for (var i = 0; i < entries.length; i++) {
      var e = entries[i]
      if (!e) continue
      e._stale = true
      if (e.children && e.children.length !== undefined) {
        for (var j = 0; j < e.children.length; j++) {
          if (e.children[j]) e.children[j]._stale = true
        }
      }
    }
  }

  function makeTrayItem(id, entrySpecs) {
    var itemId = String(id || "")
    var item = _itemComp.createObject(tray, {
      id: itemId,
      title: itemId,
      hasMenu: false,
      menu: null
    })
    if (entrySpecs !== null) {
      var built = _buildEntries(itemId, entrySpecs)
      var handle = _menuHandleComp.createObject(item, { children: built })
      item.menu = handle
      item.hasMenu = true
    }
    return item
  }
}
