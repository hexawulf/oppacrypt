pragma Singleton
import QtQuick

QtObject {
  function mix(a, b, t) { return t > 0.5 ? b : a }
}
