import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "fred.font-scale"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property var shellStops: [9, 10, 11, 12, 14, 16, 18, 20]
  readonly property var termStops: [8, 9, 10, 11, 12, 14, 16, 18, 20]
  readonly property var gtkStops: [80, 90, 100, 110, 120, 130, 140, 150]
  readonly property string scriptPath: Qt.resolvedUrl("font-scale.sh").toString().replace(/^file:\/\//, "")

  readonly property int defaultShellSize: 12
  readonly property int defaultTerminalSize: 9
  readonly property int defaultGtkScale: 100

  property bool popupOpen: false
  property bool fontPickerOpen: false
  property string currentFont: ""
  property var availableFonts: []
  property int termPt: defaultTerminalSize
  property int gtkPercent: defaultGtkScale

  property int shellPreviewIdx: -1
  property int termPreviewIdx: -1
  property int gtkPreviewIdx: -1
  property var commandQueue: []

  readonly property bool allSizesDefault: shownShellPx() === defaultShellSize
    && shownTermPt() === defaultTerminalSize
    && shownGtkPercent() === defaultGtkScale

  function close() {
    popupOpen = false
    fontPickerOpen = false
  }

  function sanitizeFontName(value) {
    return String(value || "").replace(/[\u0000-\u001f\u007f]/g, "").trim().slice(0, 120)
  }

  function safeTooltipText(value) {
    return sanitizeFontName(value).replace(/[<>]/g, "")
  }

  function nearestIndex(stops, value) {
    var best = 0
    var bestDist = 1e9
    for (var i = 0; i < stops.length; i++) {
      var d = Math.abs(stops[i] - value)
      if (d < bestDist) {
        bestDist = d
        best = i
      }
    }
    return best
  }

  function shownShellPx() {
    return shellPreviewIdx >= 0 ? shellStops[shellPreviewIdx] : Style.font.baseSize
  }

  function shownTermPt() {
    return termPreviewIdx >= 0 ? termStops[termPreviewIdx] : termPt
  }

  function shownGtkPercent() {
    return gtkPreviewIdx >= 0 ? gtkStops[gtkPreviewIdx] : gtkStops[nearestIndex(gtkStops, gtkPercent)]
  }

  function commandBucket(args) {
    var cmd = args.length > 0 ? args[0] : ""
    if (cmd === "shell" || cmd === "reset-shell") return "shell"
    if (cmd === "terminal") return "terminal"
    if (cmd === "gtk") return "gtk"
    if (cmd === "status" || cmd === "fonts") return "status"
    return cmd
  }

  function enqueueCommand(args) {
    if (helperProc.running) {
      var bucket = commandBucket(args)
      var q = commandQueue.slice()

      if (bucket === "reset") {
        q = q.filter(function(item) {
          var b = commandBucket(item)
          return b !== "shell" && b !== "terminal" && b !== "gtk" && b !== "reset"
        })
        q.push(args)
        commandQueue = q
        return
      }

      for (var i = 0; i < q.length; i++) {
        if (commandBucket(q[i]) === bucket) {
          if (bucket === "status" && q[i].indexOf("--with-fonts") !== -1 && args.indexOf("--with-fonts") === -1) {
            return
          }
          q[i] = args
          commandQueue = q
          return
        }
      }

      q.push(args)
      commandQueue = q
      return
    }
    helperProc.command = ["bash", scriptPath].concat(args)
    helperProc.running = true
  }

  function refreshStatus(withFonts) {
    enqueueCommand(withFonts ? ["status", "--with-fonts"] : ["status"])
  }

  function applyFont(fontName) {
    var clean = sanitizeFontName(fontName)
    if (!clean || clean === currentFont) {
      fontPickerOpen = false
      return
    }
    currentFont = clean
    fontPickerOpen = false
    popupOpen = false
    Commons.Util.execArgv(["bash", scriptPath, "font", clean])
  }

  function applyShellStop(idx) {
    idx = Math.max(0, Math.min(shellStops.length - 1, Math.round(idx)))
    shellPreviewIdx = idx
    enqueueCommand(["shell", String(shellStops[idx])])
  }

  function resetShell() {
    shellPreviewIdx = nearestIndex(shellStops, defaultShellSize)
    enqueueCommand(["reset-shell"])
  }

  function applyTermStop(idx) {
    idx = Math.max(0, Math.min(termStops.length - 1, Math.round(idx)))
    termPreviewIdx = idx
    enqueueCommand(["terminal", String(termStops[idx])])
  }

  function resetTerminal() {
    termPreviewIdx = nearestIndex(termStops, defaultTerminalSize)
    enqueueCommand(["terminal", String(defaultTerminalSize)])
  }

  function applyGtkStop(idx) {
    idx = Math.max(0, Math.min(gtkStops.length - 1, Math.round(idx)))
    gtkPreviewIdx = idx
    enqueueCommand(["gtk", String(gtkStops[idx])])
  }

  function resetGtk() {
    gtkPreviewIdx = nearestIndex(gtkStops, defaultGtkScale)
    enqueueCommand(["gtk", String(defaultGtkScale)])
  }

  function resetSizes() {
    shellPreviewIdx = nearestIndex(shellStops, defaultShellSize)
    termPreviewIdx = nearestIndex(termStops, defaultTerminalSize)
    gtkPreviewIdx = nearestIndex(gtkStops, defaultGtkScale)
    enqueueCommand(["reset"])
  }

  function parseStatus(raw) {
    try {
      var data = JSON.parse(String(raw || "").trim())
      if (data.termPt !== undefined) {
        var parsedTerm = Math.round(Number(data.termPt))
        if (!isNaN(parsedTerm)) root.termPt = parsedTerm
      }
      if (data.gtkPercent !== undefined) {
        var parsedGtk = Math.round(Number(data.gtkPercent))
        if (!isNaN(parsedGtk)) root.gtkPercent = parsedGtk
      }
      if (data.font !== undefined) {
        var parsedFont = sanitizeFontName(data.font)
        if (parsedFont !== "") root.currentFont = parsedFont
      }
      if (Array.isArray(data.fonts)) {
        var list = []
        var maxFonts = Math.min(data.fonts.length, 200)
        for (var i = 0; i < maxFonts; i++) {
          var name = sanitizeFontName(data.fonts[i])
          if (name !== "") list.push(name)
        }
        root.availableFonts = list
      }
    } catch (e) {
      // Keep last known values if output is malformed.
    }
  }

  onPopupOpenChanged: {
    if (popupOpen) {
      refreshStatus(true)
    } else {
      fontPickerOpen = false
      if (!helperProc.running) {
        shellPreviewTimer.stop()
        shellPreviewIdx = -1
        termPreviewIdx = -1
        gtkPreviewIdx = -1
      }
    }
  }

  Component.onCompleted: refreshStatus(false)

  Connections {
    target: Style.font
    function onBaseSizeChanged() {
      if (!helperProc.running && root.shellPreviewIdx >= 0) {
        shellPreviewTimer.stop()
        root.shellPreviewIdx = -1
      }
    }
  }

  // Fallback to clear shellPreviewIdx if shell.toml was written with the same
  // value Style.font.baseSize already has (so onBaseSizeChanged won't fire).
  Timer {
    id: shellPreviewTimer
    interval: 600
    repeat: false
    onTriggered: {
      if (!helperProc.running) root.shellPreviewIdx = -1
    }
  }

  Process {
    id: helperProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parseStatus(text)
    }
    onRunningChanged: {
      if (running) return
      if (root.commandQueue.length > 0) {
        var q = root.commandQueue.slice()
        var next = q.shift()
        root.commandQueue = q
        helperProc.command = ["bash", root.scriptPath].concat(next)
        helperProc.running = true
      } else {
        root.termPreviewIdx = -1
        root.gtkPreviewIdx = -1
        if (root.shellPreviewIdx >= 0) {
          if (Style.font.baseSize === root.shellStops[root.shellPreviewIdx]) {
            shellPreviewTimer.stop()
            root.shellPreviewIdx = -1
          } else {
            shellPreviewTimer.restart()
          }
        }
      }
    }
  }

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰉿"
    tooltipText: root.currentFont !== ""
      ? strings.t("tooltip")
          .arg(root.safeTooltipText(root.currentFont))
          .arg(Commons.I18n.formatNumber(root.shownShellPx()))
          .arg(Commons.I18n.formatNumber(root.shownTermPt()))
          .arg(Commons.I18n.formatNumber(root.shownGtkPercent()))
      : strings.t("tooltipNoFont")
          .arg(Commons.I18n.formatNumber(root.shownShellPx()))
          .arg(Commons.I18n.formatNumber(root.shownTermPt()))
          .arg(Commons.I18n.formatNumber(root.shownGtkPercent()))
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton) root.popupOpen = !root.popupOpen
    }
  }

  component SliderBlock: Column {
    id: block
    width: parent.width
    spacing: Style.space(4)

    required property string label
    required property var stops
    required property int currentIndex
    required property int defaultValue
    required property string unitSuffix
    property int actualValue: stops[currentIndex]

    signal stopChosen(int idx)
    signal resetRequested()

    readonly property int liveVal: slider.dragging
      ? stops[Math.max(0, Math.min(stops.length - 1, Math.round(slider.liveValue)))]
      : actualValue
    readonly property bool isDefault: actualValue === defaultValue

    Item {
      width: parent.width
      implicitHeight: Math.max(labelText.implicitHeight, valueText.implicitHeight, itemResetBtn.implicitHeight)

      PanelSectionHeader {
        id: labelText
        text: block.label
        foreground: Commons.Color.popups.text
        fontFamily: Style.font.family
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        id: valueText
        textFormat: Text.PlainText
        text: Commons.I18n.formatNumber(block.liveVal) + block.unitSuffix
        color: block.isDefault
          ? Qt.darker(Commons.Color.popups.text, 1.3)
          : Commons.Color.accent
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.bold: true
        anchors.right: itemResetBtn.left
        anchors.rightMargin: Style.space(6)
        anchors.verticalCenter: parent.verticalCenter
      }

      Button {
        id: itemResetBtn
        iconText: "󰦛"
        iconSize: Style.font.body
        foreground: Commons.Color.popups.text
        fontFamily: Style.font.family
        opacity: block.isDefault ? 0.28 : 0.9
        enabled: !block.isDefault
        tooltipText: strings.t("resetItem").arg(Commons.I18n.formatNumber(block.defaultValue) + block.unitSuffix)
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        onClicked: block.resetRequested()
      }
    }

    PanelSlider {
      id: slider
      bar: root.bar
      width: parent.width
      implicitHeight: Math.max(Style.space(22), knobSize + Style.space(6))
      minimum: 0
      maximum: block.stops.length - 1
      step: 1
      integer: true
      tickCount: block.stops.length
      value: block.currentIndex
      onReleased: function(v) { block.stopChosen(v) }
      onRightClicked: block.resetRequested()
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(300))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(10)

      // Title row
      Text {
        textFormat: Text.PlainText
        text: strings.t("title")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }

      PanelSeparator {
        foreground: Commons.Color.popups.text
      }

      // Font picker section
      Column {
        width: parent.width
        spacing: Style.space(5)

        PanelSectionHeader {
          text: strings.t("font")
          foreground: Commons.Color.popups.text
          fontFamily: Style.font.family
        }

        Column {
          width: parent.width
          spacing: 0

          BorderSurface {
            id: fontTrigger
            width: parent.width
            height: Style.spacing.controlHeight
            radius: Style.cornerRadius
            color: Style.controlFill(root.fontPickerOpen, fontTriggerHover.hovered, Commons.Color.popups.text, Commons.Color.accent)
            borderSpec: Border.controlSpec(
              root.fontPickerOpen ? "focus" : (fontTriggerHover.hovered ? "hover-cursor" : "normal"),
              Commons.Color.popups.text,
              Commons.Color.accent
            )

            HoverHandler {
              id: fontTriggerHover
            }

            Text {
              textFormat: Text.PlainText
              text: root.currentFont !== "" ? root.currentFont : Style.font.family
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              elide: Text.ElideRight
              anchors.left: parent.left
              anchors.right: fontChevron.left
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: fontTrigger.borderLeft + Style.spacing.controlPaddingX
              anchors.rightMargin: Style.spacing.md
            }

            Text {
              id: fontChevron
              textFormat: Text.PlainText
              text: "󰅀"
              color: Qt.darker(Commons.Color.popups.text, 1.2)
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              rotation: root.fontPickerOpen ? 180 : 0
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.rightMargin: fontTrigger.borderRight + Style.spacing.controlGap

              Behavior on rotation {
                NumberAnimation {
                  duration: Style.duration(180)
                  easing.type: Easing.OutCubic
                }
              }
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                root.fontPickerOpen = !root.fontPickerOpen
                if (root.fontPickerOpen && root.availableFonts.length === 0) {
                  root.refreshStatus(true)
                }
              }
            }
          }

          // Collapsible inline font list
          Item {
            id: fontListWrapper
            width: parent.width
            readonly property real targetHeight: fontListSurface.implicitHeight + Style.space(6)
            height: root.fontPickerOpen ? targetHeight : 0
            opacity: root.fontPickerOpen ? 1 : 0
            visible: height > 0 || opacity > 0
            clip: true

            Behavior on height {
              NumberAnimation {
                duration: Style.duration(root.fontPickerOpen ? 180 : 120)
                easing.type: Easing.Bezier
                easing.bezierCurve: Style.easeOut
              }
            }

            Behavior on opacity {
              NumberAnimation {
                duration: Style.duration(root.fontPickerOpen ? 180 : 120)
                easing.type: Easing.OutCubic
              }
            }

            BorderSurface {
              id: fontListSurface
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.topMargin: Style.space(6)
              padding: Style.space(4)
              radius: Style.cornerRadius
              color: Commons.Color.popups.background
              borderSpec: Border.controlSpec("normal", Commons.Color.popups.text, Commons.Color.accent)
              implicitHeight: (root.availableFonts.length > 0 ? fontFlickable.height : emptyFontLabel.implicitHeight + Style.space(8))
                + contentTopInset + contentBottomInset

              Text {
                id: emptyFontLabel
                visible: root.availableFonts.length === 0
                textFormat: Text.PlainText
                text: strings.t("fontEmpty")
                color: Qt.darker(Commons.Color.popups.text, 1.4)
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                anchors.centerIn: parent
              }

              Flickable {
                id: fontFlickable
                visible: root.availableFonts.length > 0
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: fontListSurface.contentLeftInset
                anchors.rightMargin: fontListSurface.contentRightInset
                anchors.topMargin: fontListSurface.contentTopInset
                height: Math.min(fontRowsColumn.implicitHeight, Style.spacing.popupRowHeight * 6 + Style.space(10))
                contentWidth: width
                contentHeight: fontRowsColumn.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                WheelScroll {
                  flickable: fontFlickable
                }

                Column {
                  id: fontRowsColumn
                  width: fontFlickable.width
                  spacing: Style.space(2)

                  Repeater {
                    model: root.availableFonts

                    Rectangle {
                      id: fontRow
                      required property string modelData
                      readonly property bool isCurrent: modelData === root.currentFont

                      width: parent.width
                      height: Style.spacing.popupRowHeight
                      radius: Style.cornerRadius
                      color: fontRowMouse.containsMouse
                        ? Style.hoverFill
                        : (isCurrent ? Style.selectedFillFor(Commons.Color.popups.text, Commons.Color.accent) : "transparent")

                      Text {
                        textFormat: Text.PlainText
                        text: fontRow.modelData
                        color: fontRow.isCurrent ? Commons.Color.accent : Commons.Color.popups.text
                        font.family: fontRow.modelData
                        font.pixelSize: Style.font.body
                        font.bold: fontRow.isCurrent
                        elide: Text.ElideRight
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.right: fontCheckmark.visible ? fontCheckmark.left : parent.right
                        anchors.leftMargin: Style.spacing.controlPaddingX
                        anchors.rightMargin: Style.spacing.controlPaddingX
                      }

                      Text {
                        id: fontCheckmark
                        visible: fontRow.isCurrent
                        textFormat: Text.PlainText
                        text: "✓"
                        color: Commons.Color.accent
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right
                        anchors.rightMargin: Style.spacing.controlPaddingX
                      }

                      MouseArea {
                        id: fontRowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.applyFont(fontRow.modelData)
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }

      PanelSeparator {
        foreground: Commons.Color.popups.text
      }

      // 1. Omarchy Shell
      SliderBlock {
        label: strings.t("shell")
        stops: root.shellStops
        currentIndex: root.shellPreviewIdx >= 0
          ? root.shellPreviewIdx
          : root.nearestIndex(root.shellStops, Style.font.baseSize)
        actualValue: root.shownShellPx()
        defaultValue: root.defaultShellSize
        unitSuffix: "px"
        onStopChosen: function(idx) { root.applyShellStop(idx) }
        onResetRequested: root.resetShell()
      }

      // 2. Terminal
      SliderBlock {
        label: strings.t("terminal")
        stops: root.termStops
        currentIndex: root.termPreviewIdx >= 0
          ? root.termPreviewIdx
          : root.nearestIndex(root.termStops, root.termPt)
        actualValue: root.shownTermPt()
        defaultValue: root.defaultTerminalSize
        unitSuffix: "pt"
        onStopChosen: function(idx) { root.applyTermStop(idx) }
        onResetRequested: root.resetTerminal()
      }

      // 3. Apps (GTK)
      SliderBlock {
        label: strings.t("gtk")
        stops: root.gtkStops
        currentIndex: root.gtkPreviewIdx >= 0
          ? root.gtkPreviewIdx
          : root.nearestIndex(root.gtkStops, root.gtkPercent)
        actualValue: root.shownGtkPercent()
        defaultValue: root.defaultGtkScale
        unitSuffix: "%"
        onStopChosen: function(idx) { root.applyGtkStop(idx) }
        onResetRequested: root.resetGtk()
      }

      PanelSeparator {
        foreground: Commons.Color.popups.text
      }

      // Footer: right-click hint + size Reset button
      Item {
        width: parent.width
        implicitHeight: Math.max(hintText.implicitHeight, resetSizesBtn.implicitHeight)

        Text {
          id: hintText
          textFormat: Text.PlainText
          text: strings.t("hint.rightClick")
          color: Qt.darker(Commons.Color.popups.text, 1.45)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
          anchors.left: parent.left
          anchors.right: resetSizesBtn.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
        }

        Button {
          id: resetSizesBtn
          text: strings.t("resetSizes")
          bordered: true
          foreground: Commons.Color.popups.text
          fontFamily: Style.font.family
          fontSize: Style.font.caption
          opacity: root.allSizesDefault ? 0.45 : 1.0
          enabled: !root.allSizesDefault
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          onClicked: root.resetSizes()
        }
      }
    }
  }
}
