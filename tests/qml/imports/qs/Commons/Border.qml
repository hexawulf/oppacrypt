pragma Singleton
import QtQuick

QtObject {
  function none() { return { width: 0, color: "transparent" } }
  function flat(color, width) { return { width: width || 1, color: color || "transparent" } }
  function controlSpec(state, fg, accent) {
    if (state === "focus") return { width: 1, color: accent || "#008F8B" }
    if (state === "hover-cursor") return { width: 1, color: fg || "#bebebe" }
    return { width: 1, color: Qt.rgba(1, 1, 1, 0.15) }
  }
  function surfaceSpec(surface, part, color, width) { return { width: width || 1, color: color || "#333333" } }
  function top(spec) { return spec && spec.width ? spec.width : 0 }
  function bottom(spec) { return spec && spec.width ? spec.width : 0 }
  function left(spec) { return spec && spec.width ? spec.width : 0 }
  function right(spec) { return spec && spec.width ? spec.width : 0 }
}
