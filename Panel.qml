import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "freesilicon.silicon-vitals"
  ipcTarget: "freesilicon.silicon-vitals"
  manageIpc: false

  property bool settingsOpen: false
  property bool pendingSettingsOpen: false

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color accent: Commons.Color.accent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  // Share one Service.qml instance across monitors when the shell provides
  // serviceFor(); fall back to a widget-local service otherwise.
  readonly property var sharedService: bar && bar.shell && typeof bar.shell.serviceFor === "function"
    ? bar.shell.serviceFor(moduleName) : null
  readonly property var service: sharedService || localService

  function pushSettings() { if (service) service.settings = settings }
  onSettingsChanged: pushSettings()
  onServiceChanged: pushSettings()
  Component.onCompleted: pushSettings()

  readonly property string barPillText: Model.formatBarPill(service.telemetry, service.models, service.dictation, settings)
  readonly property string barTooltipText: Model.formatTooltip(service.telemetry, service.models, service.dictation, settings)
  readonly property bool thermalAlert: service.telemetry && service.telemetry.thermals
    && service.telemetry.thermals.status === "hot"
  readonly property bool aiActive: service.models && (service.models.state === "running" || service.models.state === "activating")

  readonly property string heroStatusText: {
    if (service.actionStatus !== "") return service.actionStatus
    if (service.lastError !== "") return service.lastError
    if (service.refreshing && !service.probed) return "Reading silicon telemetry…"
    var plat = service.telemetry.platform ? service.telemetry.platform.modelName : "Linux Host"
    return plat + " · " + (service.telemetry.platform ? service.telemetry.platform.arch : "")
  }

  function refreshService() { service.refresh() }

  function broadcastRefresh() {
    if (sharedService) {
      sharedService.refresh()
      return
    }
    var items = bar && typeof bar.moduleWidgets === "function" ? bar.moduleWidgets(moduleName) : [root]
    for (var i = 0; i < items.length; i++) {
      if (items[i] && typeof items[i].refreshService === "function") items[i].refreshService()
    }
  }

  function persistSettings(values) {
    var entry = { id: root.moduleName }
    for (var existing in root.settings) if (existing !== "id") entry[existing] = root.settings[existing]
    for (var key in values) {
      if (values[key] === undefined) delete entry[key]
      else entry[key] = values[key]
    }
    root.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function") {
      root.bar.shell.updateEntryInline(root.moduleName, entry)
    }
  }

  function showSettings(open) {
    var next = open === true
    if (settingsOpen === next || pageFlip.running) return
    pendingSettingsOpen = next
    pageFlip.restart()
  }

  function cycleRefreshInterval() {
    var opts = ["2", "5", "10", "30"]
    var cur = String(service.refreshIntervalSec)
    var idx = opts.indexOf(cur)
    var next = opts[(idx + 1) % opts.length]
    persistSettings({ refreshInterval: next })
  }

  function toggleTemperatureUnit() {
    persistSettings({ temperatureUnit: service.temperatureUnit === "C" ? "F" : "C" })
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onOpenedChanged: {
    if (!opened) {
      pageFlip.stop()
      settingsOpen = false
      pendingSettingsOpen = false
      cardRotation.angle = 0
      return
    }
    if (panelFlick) panelFlick.contentY = 0
    if (settingsFlick) settingsFlick.contentY = 0
    service.refreshIfStale()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  Service {
    id: localService
    active: root.sharedService === null
  }

  SequentialAnimation {
    id: pageFlip
    NumberAnimation {
      target: cardRotation
      property: "angle"
      from: 0
      to: 90
      duration: 120
      easing.type: Easing.InQuad
    }
    ScriptAction {
      script: {
        root.settingsOpen = root.pendingSettingsOpen
        cardRotation.angle = -90
        if (root.settingsOpen && settingsFlick) settingsFlick.contentY = 0
      }
    }
    NumberAnimation {
      target: cardRotation
      property: "angle"
      from: -90
      to: 0
      duration: 160
      easing.type: Easing.OutQuad
    }
    ScriptAction {
      script: Qt.callLater(function() { keyCatcher.forceActiveFocus() })
    }
  }

  IpcHandler {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function openSettings(): void { root.open(); root.showSettings(true) }
    function closeSettings(): void { root.showSettings(false) }
    function refresh(): string { root.broadcastRefresh(); return "ok" }
    function toggleAi(): string { return service.toggleAiModel() ? "ok" : "unavailable" }
    function toggleDictation(): string { return service.toggleDictation() ? "ok" : "unavailable" }
    function status(): string {
      return service.statusJson ? service.statusJson() : JSON.stringify({ error: "unavailable" })
    }
  }

  Text {
    id: barPillMeasure
    visible: false
    textFormat: Text.PlainText
    text: root.barPillText
    font.family: root.fontFamily
    font.pixelSize: button.fontSize
    renderType: Text.NativeRendering
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    labelText: root.barPillText
    fixedWidth: button.vertical ? -1 : (labelText !== ""
      ? Math.ceil(barPillMeasure.implicitWidth + button.canvasSize + Style.space(16))
      : button.slotSize)
    iconComponent: Component {
      Item {
        SiliconIcon {
          anchors.centerIn: parent
          iconSize: Style.space(12)
          color: root.thermalAlert ? root.urgent : root.foreground
          coreColor: root.thermalAlert ? root.urgent : (root.aiActive ? root.accent : root.foreground)
          activePulse: root.aiActive
        }
      }
    }
    tooltipText: root.barTooltipText
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton || buttonCode === Qt.MiddleButton) service.refresh()
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(420))
    contentHeight: panel.fittedContentHeight(root.settingsOpen
      ? settingsHeader.implicitHeight + settingsContent.implicitHeight + Style.space(24)
      : fixedHeader.implicitHeight + vitalsContent.implicitHeight + Style.space(18), Style.space(620))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: false
      onCloseRequested: {
        if (root.settingsOpen) root.showSettings(false)
        else root.close()
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(text) {
        if (text === "r" || text === "R") service.refresh()
        else if (text === "s" || text === "S") root.showSettings(!root.settingsOpen)
        else if (!root.settingsOpen && (text === "a" || text === "A")) service.toggleAiModel()
        else if (!root.settingsOpen && (text === "d" || text === "D")) service.toggleDictation()
      }

      transform: Rotation {
        id: cardRotation
        origin.x: keyCatcher.width / 2
        origin.y: keyCatcher.height / 2
        axis.x: 0
        axis.y: 1
        axis.z: 0
      }

      ColumnLayout {
        id: mainPage
        anchors.fill: parent
        visible: !root.settingsOpen
        spacing: Style.space(10)

        Column {
          id: fixedHeader
          Layout.fillWidth: true
          spacing: Style.space(10)

          Item {
            width: parent.width
            implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight, refreshButton.implicitHeight)

            SiliconIcon {
              id: heroIcon
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              iconSize: Style.font.display
              color: root.thermalAlert ? root.urgent : root.foreground
              coreColor: root.aiActive ? root.accent : root.foreground
              activePulse: root.aiActive
            }

            Column {
              id: heroLabels
              anchors.left: heroIcon.right
              anchors.leftMargin: Style.space(12)
              anchors.right: settingsButton.left
              anchors.rightMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)

              Row {
                spacing: Style.space(8)
                Text {
                  textFormat: Text.PlainText
                  text: "SILICON VITALS"
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.title
                  font.bold: true
                }
                BorderSurface {
                  visible: service.telemetry.platform && service.telemetry.platform.label !== ""
                  implicitWidth: platTag.implicitWidth + Style.space(10)
                  implicitHeight: platTag.implicitHeight + Style.space(4)
                  anchors.verticalCenter: parent.verticalCenter
                  color: "transparent"
                  borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
                  radius: Style.cornerRadius
                  Text {
                    id: platTag
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: service.telemetry.platform ? service.telemetry.platform.label.toUpperCase() : ""
                    color: root.accent
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }
              }

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: root.heroStatusText
                color: service.lastError !== "" && service.actionStatus === "" ? root.urgent : root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
              }
            }

            PanelActionButton {
              id: settingsButton
              anchors.right: refreshButton.left
              anchors.rightMargin: Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              iconText: "󰒓"
              tooltipText: "Silicon Vitals settings"
              foreground: root.foreground
              fontFamily: root.fontFamily
              onClicked: root.showSettings(true)
            }

            PanelActionButton {
              id: refreshButton
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              iconText: service.refreshing ? "󰑓" : "󰑐"
              tooltipText: "Refresh telemetry (r)"
              foreground: root.foreground
              fontFamily: root.fontFamily
              enabled: !service.refreshing
              onClicked: service.refresh()
            }
          }

          PanelSeparator {
            foreground: root.foreground
          }
        }

        Flickable {
          id: panelFlick
          Layout.fillWidth: true
          Layout.fillHeight: true
          contentWidth: width
          contentHeight: vitalsContent.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          flickableDirection: Flickable.VerticalFlick
          interactive: contentHeight > height
          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

          Column {
            id: vitalsContent
            width: panelFlick.width
            spacing: Style.space(10)

            // 1. Thermals & Power
            PanelSectionHeader {
              text: "THERMALS & POWER"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            RowLayout {
              width: parent.width
              spacing: Style.space(12)

              Column {
                Layout.fillWidth: true
                spacing: Style.space(2)
                Text {
                  textFormat: Text.PlainText
                  text: "SoC " + Model.formatTemp(service.telemetry.thermals.socC, service.temperatureUnit)
                    + "  ·  Peak " + Model.formatTemp(service.telemetry.thermals.peakC, service.temperatureUnit)
                  color: root.thermalAlert ? root.urgent : root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  font.bold: true
                }
                Text {
                  textFormat: Text.PlainText
                  text: service.telemetry.thermals.zones.slice(0, 3).map(function(z) {
                    return z.type + " " + Model.formatTemp(z.tempC, service.temperatureUnit)
                  }).join("  ·  ") || "No thermal zones reported"
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  width: parent.width
                  wrapMode: Text.WordWrap
                  maximumLineCount: 2
                  elide: Text.ElideRight
                }
              }

              Column {
                visible: service.telemetry.power.present || service.telemetry.power.watts !== null
                spacing: Style.space(2)
                Text {
                  anchors.right: parent.right
                  textFormat: Text.PlainText
                  text: service.telemetry.power.present
                    ? ((service.telemetry.power.batteryPercent !== null ? service.telemetry.power.batteryPercent + "%" : "--") + " · " + service.telemetry.power.status)
                    : (Model.formatWatts(service.telemetry.power.watts) + " · " + service.telemetry.power.status)
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  font.bold: true
                }
                Text {
                  anchors.right: parent.right
                  textFormat: Text.PlainText
                  text: {
                    var bits = []
                    if (service.telemetry.power.present && service.telemetry.power.watts !== null) {
                      bits.push(Model.formatWatts(service.telemetry.power.watts))
                    }
                    if (service.telemetry.power.batteryTempC !== null) {
                      bits.push("Batt " + Model.formatTemp(service.telemetry.power.batteryTempC, service.temperatureUnit))
                    }
                    return bits.join(" · ")
                  }
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }
            }

            Text {
              visible: service.telemetry.memory.totalGib !== null
              width: parent.width
              textFormat: Text.PlainText
              text: "Memory: " + Model.formatGib(service.telemetry.memory.usedGib)
                + " / " + Model.formatGib(service.telemetry.memory.totalGib)
                + (service.telemetry.memory.usedPercent !== null ? " (" + service.telemetry.memory.usedPercent + "%)" : "")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }

            PanelSeparator { foreground: root.foreground }

            // 2. GPU & Memory Fabric
            PanelSectionHeader {
              text: "GPU & MEMORY FABRIC"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Column {
              width: parent.width
              spacing: Style.space(4)

              // NVIDIA GPU block (DGX Spark GB10 / discrete NVIDIA)
              Repeater {
                model: service.telemetry.nvidia.gpus
                delegate: RowLayout {
                  required property var modelData
                  width: parent.width
                  Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: modelData.name + (modelData.curMhz !== null ? " · " + Math.round(modelData.curMhz) + " MHz" : "")
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    elide: Text.ElideRight
                  }
                  Text {
                    textFormat: Text.PlainText
                    text: (modelData.utilPercent !== null ? Math.round(modelData.utilPercent) + "% · " : "")
                      + Model.formatTemp(modelData.tempC, service.temperatureUnit)
                      + (modelData.powerWatts !== null ? " · " + Model.formatWatts(modelData.powerWatts) : "")
                    color: root.accent
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                  }
                }
              }

              // Devfreq GPU + Memory Fabric + NPU clocks
              Repeater {
                model: service.telemetry.devfreq.devices.slice(0, 5)
                delegate: RowLayout {
                  required property var modelData
                  width: parent.width
                  Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: modelData.name + " (" + modelData.role.toUpperCase() + ")"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    elide: Text.ElideRight
                  }
                  Text {
                    textFormat: Text.PlainText
                    text: Model.formatFreqMhz(modelData.curHz)
                      + (modelData.maxHz > 0 ? " / " + Model.formatFreqMhz(modelData.maxHz) : "")
                      + (modelData.utilPercent !== null ? " · " + modelData.utilPercent + "%" : "")
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }
              }

              // DRM render nodes
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: service.telemetry.drm.devices.length > 0
                  ? ("DRM: " + service.telemetry.drm.devices.map(function(d) {
                      return d.node + (d.driver ? " (" + d.driver + ")" : "")
                    }).join(", "))
                  : "DRM: no renderD* nodes detected"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
            }

            PanelSeparator { foreground: root.foreground }

            // 3. Accelerators
            PanelSectionHeader {
              text: "ACCELERATORS"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Column {
              width: parent.width
              spacing: Style.space(3)
              Text {
                visible: service.telemetry.accelerators.nodes.length === 0
                textFormat: Text.PlainText
                text: "No EdgeTPU / NPU / /dev/accel nodes active"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
              Repeater {
                model: service.telemetry.accelerators.nodes
                delegate: RowLayout {
                  required property var modelData
                  width: parent.width
                  Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: modelData.label + " (" + modelData.path + ")"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    elide: Text.ElideRight
                  }
                  Text {
                    textFormat: Text.PlainText
                    text: "READY"
                    color: root.accent
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }
              }
            }

            PanelSeparator { foreground: root.foreground }

            // 4. Local AI & Dictation
            PanelSectionHeader {
              text: "LOCAL AI & DICTATION"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            RowLayout {
              width: parent.width
              spacing: Style.space(8)
              Column {
                Layout.fillWidth: true
                spacing: Style.space(2)
                Text {
                  textFormat: Text.PlainText
                  text: {
                    if (!service.models.installed) return "omarchy-models: not installed"
                    if (service.models.primaryModel) {
                      return service.models.primaryModel.name + " (" + service.models.state + ")"
                    }
                    return "omarchy-models: " + service.models.state
                  }
                  color: root.aiActive ? root.accent : root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  elide: Text.ElideRight
                  width: parent.width
                }
                Text {
                  textFormat: Text.PlainText
                  text: {
                    if (service.models.vramTotalGib && service.models.vramTotalGib > 0) {
                      return "VRAM " + Model.formatGib(service.models.vramFreeGib) + " free / " + Model.formatGib(service.models.vramTotalGib)
                    }
                    if (service.models.ramTotalGib) {
                      return "Host RAM " + Model.formatGib(service.models.ramTotalGib)
                    }
                    return "Shortcut: [a] start/stop"
                  }
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }
              Button {
                text: root.aiActive ? "Stop AI" : "Start AI"
                bordered: true
                foreground: root.foreground
                background: Commons.Color.popups.background
                accent: root.accent
                fontFamily: root.fontFamily
                fontSize: Style.font.caption
                enabled: service.models.installed && !service.actionRunning
                onClicked: service.toggleAiModel()
              }
            }

            RowLayout {
              width: parent.width
              spacing: Style.space(8)
              Column {
                Layout.fillWidth: true
                spacing: Style.space(2)
                Text {
                  textFormat: Text.PlainText
                  text: service.dictation.configured
                    ? ("Dictation: " + service.dictation.backend + " (" + service.dictation.state + ")")
                    : "Dictation: not configured"
                  color: service.dictation.recording ? root.urgent : root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  elide: Text.ElideRight
                  width: parent.width
                }
                Text {
                  textFormat: Text.PlainText
                  text: "omarchy-default-dictation · Shortcut: [d] toggle"
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }
              Button {
                text: service.dictation.recording ? "Stop Mic" : "Toggle Mic"
                bordered: true
                foreground: root.foreground
                background: Commons.Color.popups.background
                accent: root.accent
                fontFamily: root.fontFamily
                fontSize: Style.font.caption
                enabled: service.dictation.available && !service.actionRunning
                onClicked: service.toggleDictation()
              }
            }
          }
        }
      }

      // Settings back-face
      ColumnLayout {
        id: settingsPage
        anchors.fill: parent
        visible: root.settingsOpen
        spacing: Style.space(10)

        RowLayout {
          id: settingsHeader
          Layout.fillWidth: true
          PanelActionButton {
            iconText: "󰁍"
            tooltipText: "Back to Silicon Vitals"
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: root.showSettings(false)
          }
          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: "SILICON VITALS SETTINGS"
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.title
            font.bold: true
          }
        }

        PanelSeparator { foreground: root.foreground }

        Flickable {
          id: settingsFlick
          Layout.fillWidth: true
          Layout.fillHeight: true
          contentWidth: width
          contentHeight: settingsContent.implicitHeight
          clip: true

          Column {
            id: settingsContent
            width: settingsFlick.width
            spacing: Style.space(8)

            Toggle {
              width: parent.width
              label: "Show battery and power in bar"
              description: "Include battery percentage or desktop wattage in the bar pill"
              checked: service.showPowerInBar
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              onClicked: root.persistSettings({ showPowerInBar: !service.showPowerInBar })
            }

            Toggle {
              width: parent.width
              label: "Show GPU / AI badge in bar"
              description: "Show active AI, dictation, or GPU load in the bar pill"
              checked: service.showAcceleratorInBar
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              onClicked: root.persistSettings({ showAcceleratorInBar: !service.showAcceleratorInBar })
            }

            RowLayout {
              width: parent.width
              Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: "Temperature unit"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
              }
              Button {
                text: "°" + service.temperatureUnit
                bordered: true
                foreground: root.foreground
                background: Commons.Color.popups.background
                accent: root.accent
                fontFamily: root.fontFamily
                fontSize: Style.font.bodySmall
                onClicked: root.toggleTemperatureUnit()
              }
            }

            RowLayout {
              width: parent.width
              Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: "Refresh interval"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
              }
              Button {
                text: service.refreshIntervalSec + "s"
                bordered: true
                foreground: root.foreground
                background: Commons.Color.popups.background
                accent: root.accent
                fontFamily: root.fontFamily
                fontSize: Style.font.bodySmall
                onClicked: root.cycleRefreshInterval()
              }
            }
          }
        }
      }
    }
  }
}
