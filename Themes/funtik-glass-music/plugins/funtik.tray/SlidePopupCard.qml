import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

PopupWindow {
  id: root

  required property Item anchorItem
  required property QtObject bar
  property var owner: null
  property int margin: Style.gapsOut  // floating card: detached from the bar
  property int padding: Style.spacing.popupPadding
  property int contentWidth: Style.space(280)
  property int contentHeight: Style.space(200)
  property color borderColor: Commons.Color.popups.border
  // Kept for API compatibility; the liquid-glass card draws no border.
  property var borderSpec: Border.none()
  property bool open: false
  property bool centerOnBar: false
  // "click" — uses HyprlandFocusGrab so clicking outside dismisses the popup.
  // "hover" — passive overlay; the owning widget controls open via hover.
  property string triggerMode: "click"
  // Liquid-glass junction fillets: the surface grows by the fillet on the
  // bar-parallel sides so the card can pour out of the bar strip.
  readonly property int fillet: Style.space(22)
  readonly property bool filletHorizontal: !bar || bar.position === "top" || bar.position === "bottom"
  readonly property string barPos: bar ? bar.position : "top"
  // Kept at 0: any overlap into the bar showed as a dark tab on the strip.
  readonly property int overlap: 0
  readonly property int expL: 0
  readonly property int expR: 0
  readonly property int expT: 0
  readonly property int expB: 0
  // Keep the card's junction fillets clear of the screen edge (and of the
  // bar strip's own rounded corner there, which left a hole at the seam).
  readonly property int edgeMargin: Style.gapsOut + fillet + Style.space(16)

  readonly property var coordinatorKey: owner || root
  readonly property var anchorWindow: anchorItem ? anchorItem.QsWindow.window : null
  readonly property var popupScreen: anchorWindow ? anchorWindow.screen : null
  readonly property bool containsMouse: cardHover.hovered
  readonly property real screenW: popupScreen ? popupScreen.width : 0
  readonly property real screenH: popupScreen ? popupScreen.height : 0
  // Thickness of the painted bar strip on this screen, notch floor
  // included. The bar window's size trails the strip while it settles into
  // a new edge or thickness, so the window can lag the bar.
  readonly property real barThickness: !bar ? 0
    : (typeof bar.barSizeFor === "function" && popupScreen ? bar.barSizeFor(popupScreen.name) : bar.barSize)
  readonly property real availableCardWidth: screenW > 0
    ? Math.max(120, screenW - ((bar && (bar.position === "left" || bar.position === "right")) ? barThickness : 0) - root.margin * 2)
    : 0
  readonly property real availableCardHeight: screenH > 0
    ? Math.max(120, screenH - ((bar && (bar.position === "top" || bar.position === "bottom")) ? barThickness : 0) - root.margin * 2)
    : 0
  readonly property real verticalContentInset: padding * 2 + Border.top(borderSpec) + Border.bottom(borderSpec)

  function fittedContentWidth(width, cap) {
    var desired = Math.max(1, Number(width) || 1)
    var maxWidth = root.availableCardWidth > 0 ? root.availableCardWidth : desired
    if (cap !== undefined && Number(cap) > 0) maxWidth = Math.min(maxWidth, Number(cap))
    return Math.round(Math.min(desired, maxWidth))
  }

  function fittedContentHeight(implicitHeight, cap) {
    var desired = Math.max(root.verticalContentInset, (Number(implicitHeight) || 0) + root.verticalContentInset)
    var maxHeight = root.availableCardHeight > 0 ? root.availableCardHeight : desired
    if (cap !== undefined && Number(cap) > 0) maxHeight = Math.min(maxHeight, Number(cap))
    return Math.round(Math.min(desired, maxHeight))
  }

  function cappedContentHeight(height) {
    var desired = Math.max(root.padding * 2, Number(height) || root.padding * 2)
    var maxHeight = root.availableCardHeight > 0 ? root.availableCardHeight : desired
    return Math.round(Math.min(desired, maxHeight))
  }

  function close() {
    if (owner && "close" in owner) owner.close()
    else root.open = false
  }

  default property alias contentItem: contentHolder.children

  visible: open || card.opacity > 0
  color: "transparent"
  // A closing card stays mapped until its fade ends; it must not take clicks
  // meant for the bar underneath while it does.
  mask: Region { item: root.open ? card : null }
  implicitWidth: contentWidth + expL + expR
  implicitHeight: contentHeight + expT + expB

  onOpenChanged: {
    if (!bar) return
    if (open) bar.requestPopout(coordinatorKey)
    else if (bar.activePopout === coordinatorKey) bar.releasePopout(coordinatorKey)
  }

  // Outside-click dismissal via Hyprland's focus grab. While `active`, input
  // is routed only to the listed windows; clicking anywhere else clears the
  // grab and we close the popup. Skipped for hover-mode popups so the cursor
  // can move freely between the trigger and the popup.
  HyprlandFocusGrab {
    active: root.open && root.triggerMode === "click"
    windows: root.anchorWindow ? [root, root.anchorWindow] : [root]
    onCleared: root.close()
  }

  anchor {
    window: anchorItem ? anchorItem.QsWindow.window : null
    adjustment: PopupAdjustment.Slide
    edges: Edges.Top | Edges.Left
    gravity: Edges.Bottom | Edges.Right
    rect.width: 1
    rect.height: 1

    onAnchoring: {
      if (!root.anchorItem || !root.bar) return

      var target = root.anchorItem
      var popupWidth = root.implicitWidth
      var popupHeight = root.implicitHeight
      var localX = target.width / 2 - popupWidth / 2
      var localY = target.height + root.margin - root.expT

      if (root.bar.position === "bottom") {
        localY = -popupHeight - root.margin + root.expB
      } else if (root.bar.position === "left") {
        localX = target.width + root.margin - root.expL
        localY = target.height / 2 - popupHeight / 2
      } else if (root.bar.position === "right") {
        localX = -popupWidth - root.margin + root.expR
        localY = target.height / 2 - popupHeight / 2
      }

      var window = target.QsWindow.window
      if (!window) return

      if (root.centerOnBar) {
        var cx = 0;
        var cy = 0;
        if (root.bar.position === "top" || root.bar.position === "bottom") {
          cx = window.width / 2 - popupWidth / 2
          cy = root.bar.position === "bottom"
            ? window.height - root.barThickness - popupHeight - root.margin + root.expB
            : root.barThickness + root.margin - root.expT
          cx = Math.max(root.edgeMargin, Math.min(cx, window.width - popupWidth - root.edgeMargin))
        } else {
          cx = root.bar.position === "left"
            ? root.barThickness + root.margin - root.expL
            : window.width - root.barThickness - popupWidth - root.margin + root.expR
          cy = window.height / 2 - popupHeight / 2
          cy = Math.max(root.edgeMargin, Math.min(cy, window.height - popupHeight - root.edgeMargin))
        }

        // qmllint disable unresolved-type
        root.anchor.rect.x = Math.round(cx)
        root.anchor.rect.y = Math.round(cy)
        // qmllint enable unresolved-type
        return
      }

      var point = window.contentItem.mapFromItem(target, localX, localY)

      if (root.bar.position === "top" || root.bar.position === "bottom") {
        point.x = Math.max(root.edgeMargin, Math.min(point.x, window.width - popupWidth - root.edgeMargin))
      } else {
        point.y = Math.max(root.edgeMargin, Math.min(point.y, window.height - popupHeight - root.edgeMargin))
      }

      // qmllint disable unresolved-type
      root.anchor.rect.x = Math.round(point.x)
      root.anchor.rect.y = Math.round(point.y)
      // qmllint enable unresolved-type
    }
  }

  // Liquid-glass outline: concave quarter-pipe fillets on the bar side
  // (arc centres in the empty corners outside the card, so the bar's edge
  // curves smoothly into the card's sides), convex corners away from it;
  // the fill is the bar's own glass verbatim, so the card reads as poured
  // out of the bar strip with no visible boundary.
  function cardPath(w, h) {
    var r = Math.max(0, Math.min(Math.max(Style.cornerRadius, Style.space(12)), Math.min(w, h) / 2))
    var k = 0.5523
    return "M" + r + ",0 L" + (w - r) + ",0"
      + " C" + (w - r + k * r) + ",0 " + w + "," + (k * r) + " " + w + "," + r
      + " L" + w + "," + (h - r)
      + " C" + w + "," + (h - r + k * r) + " " + (w - r + k * r) + "," + h + " " + (w - r) + "," + h
      + " L" + r + "," + h
      + " C" + (r - k * r) + "," + h + " 0," + (h - r + k * r) + " 0," + (h - r)
      + " L0," + r
      + " C0," + (k * r) + " " + (r - k * r) + ",0 " + r + ",0 Z"
  }

  Item {
    id: card
    anchors.fill: parent
    // No border: padding plus the fillet/overlap expansion is the inset.
    readonly property int contentTopInset: root.padding + root.expT
    readonly property int contentRightInset: root.padding + root.expR
    readonly property int contentBottomInset: root.padding + root.expB
    readonly property int contentLeftInset: root.padding + root.expL

    // Soft drop shadow: blurred silhouette offset below the card.
    Item {
      anchors.fill: parent
      anchors.topMargin: Style.space(6)
      layer.enabled: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.55
        blurMax: 64
      }

      Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
          fillRule: ShapePath.WindingFill
          strokeWidth: 0
          fillColor: Util.alpha(Qt.rgba(0, 0, 0, 1), 0.35)
          PathSvg { path: root.cardPath(card.width, card.height) }
        }
      }
    }

    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer

      ShapePath {
        fillRule: ShapePath.WindingFill
        fillColor: Util.alpha(Commons.Color.popups.background, 0.78)
        strokeColor: Util.alpha(Commons.Color.accent, 0.38)
        strokeWidth: Math.max(1, Style.normalBorderWidth)
        PathSvg { path: root.cardPath(card.width, card.height) }
      }
    }

    // Neon bloom: the card's own outline, thickened in the theme accent and
    // blurred. Only the inner half survives the card's clipping, so the edge
    // reads as a thin lit rim with a glow bleeding into the glass, never as
    // a colored frame.
    Item {
      anchors.fill: parent
      layer.enabled: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.45
        blurMax: 64
      }

      Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
          fillRule: ShapePath.WindingFill
          fillColor: "transparent"
          strokeColor: Util.alpha(Commons.Color.accent, 0.3)
          strokeWidth: Style.space(6)
          PathSvg { path: root.cardPath(card.width, card.height) }
        }
      }
    }

    // Grows out of the bar from just under full size as it fades in, as the
    // keyboard panels do, and goes in two thirds of the time. funtik slide:
    // also travels out from the bar edge while it arrives.
    property real shown: root.open ? 1 : 0
    Behavior on shown {
      id: showing
      NumberAnimation {
        duration: Style.duration(showing.targetValue > 0 ? 240 : 150)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }
    opacity: shown
    scale: 0.95 + 0.05 * shown
    // Floats in: starts a little away from the bar, settles into place.
    transform: Translate {
      x: root.bar && root.bar.position === "left" ? Style.space(16) * (1 - card.shown)
        : root.bar && root.bar.position === "right" ? -Style.space(16) * (1 - card.shown) : 0
      y: root.bar && root.bar.position === "bottom" ? -Style.space(16) * (1 - card.shown)
        : (!root.bar || root.bar.position === "top") ? Style.space(16) * (1 - card.shown) : 0
    }
    transformOrigin: !root.bar || root.bar.position === "top" ? Item.Top
      : root.bar.position === "bottom" ? Item.Bottom
      : root.bar.position === "left" ? Item.Left : Item.Right

    Item {
      id: contentHolder
      anchors.fill: parent
      // Right-to-left languages read the card mirrored; the card itself
      // stays where the bar puts it.
      LayoutMirroring.enabled: Commons.I18n.rightToLeft
      LayoutMirroring.childrenInherit: true
      anchors.topMargin: card.contentTopInset
      anchors.rightMargin: card.contentRightInset
      anchors.bottomMargin: card.contentBottomInset
      anchors.leftMargin: card.contentLeftInset
    }

    HoverHandler {
      id: cardHover
    }
  }
}
