import QtQuick
import qs.Commons

// Bar symbol for Oppacrypt: simplified padlock from the Oppacrypt avatar in
// teal #008F8B (>= 3.15:1 contrast across all 24 stock Omarchy themes). The
// setting matchBar swaps it for the bar's text color, which follows the
// wallpaper on a transparent bar.
// State never depends on colour alone: shackle is closed when all vaults are
// closed, and clearly lifted/open when at least one vault is open.
Item {
  id: root

  readonly property color tealColor: "#008F8B"

  property real iconSize: Style.bar.iconSize
  property color color: tealColor
  property bool open: false

  width: Math.round(iconSize)
  height: Math.round(iconSize)
  implicitWidth: width
  implicitHeight: height

  // Pixel-aligned Canvas guarantees razor-sharp edges at 12, 14, 16 and 24 px
  // and punches a true transparent keyhole where size allows (>= 16 px).
  Canvas {
    id: canvas
    anchors.fill: parent
    antialiasing: true
    renderStrategy: Canvas.Cooperative

    property color strokeColor: root.color
    property bool isOpen: root.open
    property int pxSize: root.width

    onStrokeColorChanged: requestPaint()
    onIsOpenChanged: requestPaint()
    onPxSizeChanged: requestPaint()
    Component.onCompleted: requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      var s = width
      if (s <= 0 || height <= 0) return
      ctx.clearRect(0, 0, s, height)
      ctx.save()

      // Proportions tuned for crisp pixel alignment from 12 px up to 24+ px.
      var stroke = Math.max(1.5, Math.round(s * 0.145 * 2) / 2)
      var bodyW = Math.round(s * 0.78)
      if ((s - bodyW) % 2 !== 0 && bodyW > 4) bodyW -= 1
      var bodyH = Math.round(s * 0.48)
      var bodyX = Math.floor((s - bodyW) / 2)
      var bodyY = s - bodyH
      var bodyR = Math.max(1.2, Math.round(s * 0.12))

      // Shackle geometry.
      var shackleR = Math.max(2, Math.round(bodyW * 0.27))
      var cx = s / 2
      var archTopY = Math.max(stroke / 2, Math.round(s * 0.06) + stroke / 2)
      var archCy = archTopY + shackleR

      ctx.strokeStyle = root.color
      ctx.fillStyle = root.color
      ctx.lineWidth = stroke
      ctx.lineCap = "round"
      ctx.lineJoin = "round"

      ctx.beginPath()
      if (!root.open) {
        // Closed shackle: symmetric U-arch anchored cleanly into both sides of the body.
        let leftX = cx - shackleR
        let rightX = cx + shackleR
        ctx.moveTo(leftX, bodyY + 0.5)
        ctx.lineTo(leftX, archCy)
        ctx.arc(cx, archCy, shackleR, Math.PI, 0, false)
        ctx.lineTo(rightX, bodyY + 0.5)
      } else {
        // Open shackle: pivoted/lifted upward with a clear open gap on the right.
        let openShift = Math.max(1, Math.round(s * 0.1))
        let oCx = cx + openShift
        let oLeftX = oCx - shackleR
        let oRightX = oCx + shackleR
        let openArchCy = Math.max(stroke / 2 + shackleR, archCy - Math.max(1, Math.round(s * 0.08)))
        ctx.moveTo(oLeftX, bodyY + 0.5)
        ctx.lineTo(oLeftX, openArchCy)
        ctx.arc(oCx, openArchCy, shackleR, Math.PI, -0.18, false)
        // Stop right leg high above the body for an unmistakable open silhouette even at 12 px.
        let gapStopY = Math.min(openArchCy + Math.max(0.5, s * 0.04), bodyY - Math.max(2.5, s * 0.22))
        if (gapStopY > openArchCy) {
          ctx.lineTo(oRightX, gapStopY)
        }
      }
      ctx.stroke()

      // Rounded padlock body.
      ctx.beginPath()
      ctx.moveTo(bodyX + bodyR, bodyY)
      ctx.lineTo(bodyX + bodyW - bodyR, bodyY)
      ctx.quadraticCurveTo(bodyX + bodyW, bodyY, bodyX + bodyW, bodyY + bodyR)
      ctx.lineTo(bodyX + bodyW, bodyY + bodyH - bodyR)
      ctx.quadraticCurveTo(bodyX + bodyW, bodyY + bodyH, bodyX + bodyW - bodyR, bodyY + bodyH)
      ctx.lineTo(bodyX + bodyR, bodyY + bodyH)
      ctx.quadraticCurveTo(bodyX, bodyY + bodyH, bodyX, bodyY + bodyH - bodyR)
      ctx.lineTo(bodyX, bodyY + bodyR)
      ctx.quadraticCurveTo(bodyX, bodyY, bodyX + bodyR, bodyY)
      ctx.closePath()
      ctx.fill()

      // Transparent keyhole cutout only where it remains crisp (>= 16 px).
      if (s >= 16) {
        ctx.globalCompositeOperation = "destination-out"
        let khCx = s / 2
        let khR = Math.max(1.2, s * 0.095)
        let khY = bodyY + bodyH * 0.42
        ctx.beginPath()
        ctx.arc(khCx, khY, khR, 0, Math.PI * 2, false)
        ctx.fill()

        let slotW = Math.max(1.2, Math.round(s * 0.09))
        let slotH = Math.max(2, Math.round(bodyH * 0.34))
        ctx.fillRect(khCx - slotW / 2, khY, slotW, slotH)
      }

      ctx.restore()
    }
  }
}
