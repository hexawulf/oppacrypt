import QtQuick

Item {
  id: root
  property Item anchorItem: null
  property QtObject bar: null
  property var owner: null
  property int contentWidth: 360
  property int contentHeight: 300
  property bool open: false
  property bool yielding: false
  property Item focusTarget: null
  property Component content: null
  readonly property Item loadedContent: loader.item
  readonly property real loadedContentHeight: loader.item ? loader.item.implicitHeight : 0

  function fittedContentWidth(w) { return Math.round(w) }
  function fittedContentHeight(h) { return Math.round(h + 24) }
  function close() { if (owner && owner.close) owner.close(); else open = false }

  Loader {
    id: loader
    active: !!root.content && root.open
    sourceComponent: root.content
  }
}
