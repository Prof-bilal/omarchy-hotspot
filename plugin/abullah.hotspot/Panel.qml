import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Wi-Fi hotspot manager: shares the internet connection that does NOT come
// from the broadcasting Wi-Fi card. The bar icon shows whether a hotspot is
// up; the panel edits the SSID/password/band and starts or stops sharing.
// All real work happens in hotspot.py (nmcli), which also detects when the
// only Wi-Fi card is the one carrying internet and refuses to start.
Panel {
  id: root
  moduleName: "abullah.hotspot"
  ipcTarget: "abullah.hotspot"

  property string scriptPath: decodeURIComponent(
    Qt.resolvedUrl("hotspot.py").toString().replace(/^(file|qs):\/\//, ""))

  property var status: ({})
  property bool statusLoaded: false
  property bool busy: false
  property string notice: ""

  property string ssid: ""
  property bool ssidTouched: false
  property string password: ""
  property bool passwordTouched: false
  property bool passwordRevealed: false
  property string band: "auto"   // "auto" | "bg" | "a"
  property bool bandTouched: false
  property bool passwordFetched: false

  property string focusSection: "ssid"   // ssid | password | band | action
  property bool cursorActive: false

  readonly property var ap: status.ap || ({})
  readonly property var upstream: status.upstream || ({})
  readonly property var shareable: status.shareable || ({})
  readonly property var bands: status.bands || ({ bg: true, a: false })
  readonly property bool apActive: ap.active === true
  readonly property string problem: status.problem || ""
  readonly property bool candidateConnected: status.candidate_connected === true
  readonly property bool ethernetReady: status.ethernet_ready === true
  readonly property bool concurrentAp: status.concurrent_ap === true
  readonly property string shareMode: status.mode || ""
  readonly property bool fieldsEnabled: !root.busy && !root.apActive

  // Hide 5 GHz when the radio has no usable 5 GHz AP channels (avoids NM's
  // "device is not compatible with channels" failure).
  readonly property var bandValues: bands.a === true ? ["auto", "bg", "a"] : ["auto", "bg"]

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function refresh() {
    if (!statusProc.running) statusProc.running = true
  }

  function applyStatus(raw) {
    var parsed = null
    try { parsed = JSON.parse(raw) } catch (e) { parsed = null }
    if (!parsed || parsed.ok !== true) return
    status = parsed
    statusLoaded = true
    notice = ""
    if (!ssidTouched && ssid === "") {
      var savedSsid = parsed.saved && parsed.saved.ssid ? parsed.saved.ssid : ""
      ssid = savedSsid !== "" ? savedSsid : (parsed.suggested_ssid || "")
    }
    if (!bandTouched && parsed.saved && parsed.saved.band) {
      var savedBand = parsed.saved.band
      var allow5 = parsed.bands && parsed.bands.a === true
      if (savedBand === "a" && !allow5) band = "auto"
      else if (savedBand === "bg" || savedBand === "a" || savedBand === "auto") band = savedBand
    }
    if (bandValues.indexOf(band) < 0) band = "auto"
    if (parsed.saved && parsed.saved.password_set && !passwordFetched && opened) {
      passwordFetched = true
      if (!pwProc.running) pwProc.running = true
    }
  }

  function problemText() {
    if (problem === "no_upstream") return strings.t("panel.noUpstream")
    if (problem === "wifi_upstream") return strings.t("panel.wifiUpstream")
    if (problem === "no_wifi") return strings.t("panel.noWifi")
    if (problem === "wifi_off") return strings.t("panel.wifiOff")
    return strings.t("panel.noWifiDevice")
  }

  function upstreamText() {
    var u = upstream
    if (!u || !u.dev) return ""
    var kind = u.type === "wifi" ? strings.t("panel.viaWifi")
      : u.type === "ethernet" ? strings.t("panel.viaEthernet")
      : (u.type || strings.t("panel.viaOther"))
    if (u.name) kind += " · " + u.name
    return strings.t("panel.via").arg(kind)
  }

  function bandLabel() {
    if (band === "bg") return strings.t("panel.band24")
    if (band === "a") return strings.t("panel.band5")
    return strings.t("panel.bandAuto")
  }

  function cycleBand(step) {
    // Drop a saved 5 GHz choice if this radio cannot use it.
    if (bandValues.indexOf(band) < 0) band = "auto"
    var i = bandValues.indexOf(band)
    if (i < 0) i = 0
    var n = bandValues.length
    band = bandValues[(((i + step) % n) + n) % n]
    bandTouched = true
  }

  function generatePassword() {
    var chars = "abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789"
    var out = ""
    for (var i = 0; i < 14; i++)
      out += chars.charAt(Math.floor(Math.random() * chars.length))
    password = out
    passwordTouched = true
    passwordRevealed = true
  }

  function moveSection(step) {
    var sections = ["ssid", "password", "band", "action"]
    var i = sections.indexOf(focusSection)
    if (i < 0) i = 0
    var n = sections.length
    focusSection = sections[(((i + step) % n) + n) % n]
    cursorActive = true
  }

  function activateSection() {
    if (focusSection === "ssid") { ssidField.forceActiveFocus(); return }
    if (focusSection === "password") { passwordField.forceActiveFocus(); return }
    if (focusSection === "band") { cycleBand(1); return }
    toggleSharing()
  }

  function toggleSharing() {
    if (busy) return
    if (apActive) {
      notice = ""
      busy = true
      actionProc.command = ["python3", "-B", scriptPath, "stop"]
    } else {
      if (ssid.trim() === "") { notice = strings.t("panel.needSsid"); return }
      if (password.length < 8) { notice = strings.t("panel.needPassword"); return }
      notice = ""
      busy = true
      actionProc.command = ["python3", "-B", scriptPath, "start", ssid.trim(), password, band === "auto" ? "" : band]
    }
    actionProc.running = true
  }

  function actionError(code, detail) {
    if (code === "bad_ssid") return strings.t("panel.errBadSsid")
    if (code === "bad_password") return strings.t("panel.errBadPassword")
    if (code === "already_on") return strings.t("panel.errAlreadyOn")
    if (code === "no_5ghz") return strings.t("panel.errNo5ghz")
    if (code === "no_channel") return strings.t("panel.errNoChannel")
    if (code === "channel_mismatch") return strings.t("panel.errChannelMismatch").arg(detail || "")
    if (code === "nmcli_up" || code === "nmcli_modify" || code === "not_ap"
        || code === "create_ap_start" || code === "create_ap_missing")
      return strings.t("panel.errStart").arg(detail || "")
    return problemText()
  }

  function close() {
    // Secrets and in-progress edits do not outlive the panel.
    password = ""
    passwordTouched = false
    passwordRevealed = false
    passwordFetched = false
    notice = ""
    busy = false
    controller.hide()
  }

  Component.onCompleted: refresh()

  onOpenedChanged: {
    if (opened) {
      passwordFetched = false
      refresh()
      Qt.callLater(function() { if (opened) refresh() })
    }
  }

  Process {
    id: statusProc
    command: ["python3", "-B", root.scriptPath, "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyStatus(text)
    }
  }

  Process {
    id: pwProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (root.opened) root.password = String(text || "").trim()
    }
  }

  Process {
    id: actionProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = null
        try { parsed = JSON.parse(text) } catch (e) { parsed = null }
        if (parsed && parsed.ok === true) {
          root.applyStatus(JSON.stringify(parsed))
        } else if (parsed) {
          root.notice = root.actionError(parsed.error || "", parsed.detail || "")
        } else {
          root.notice = strings.t("panel.errStart").arg("")
        }
      }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.notice === "") {
          var t = String(text || "").trim()
          if (t !== "") root.notice = t.slice(0, 200)
        }
      }
    }
    onExited: function(exitCode) {
      root.busy = false
      if (exitCode !== 0 && root.notice === "") root.notice = strings.t("panel.errStart").arg("")
      if (root.opened) root.refresh()
    }
  }

  Timer {
    id: poll
    interval: 2500
    repeat: true
    running: root.opened
    onTriggered: if (!statusProc.running) statusProc.running = true
  }

  // The panel is summoned by hotkey/IPC; there is no bar button of its own
  // when the plugin is not placed on the bar, so the widget doubles as the
  // click target when it is.
  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.apActive ? "󰀂" : "󰑩"
    active: root.apActive
    tooltipText: root.apActive
      ? strings.t("bar.tooltipOn").arg(root.ap.ssid || "")
      : strings.t("bar.tooltip")

    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        if (root.apActive && !root.busy) {
          root.busy = true
          root.actionProc.command = ["python3", "-B", root.scriptPath, "stop"]
          root.actionProc.running = true
        }
        return
      }
      if (root.opened) root.close()
      else root.open()
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(360))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      blocked: ssidField.activeFocus || passwordField.activeFocus

      onMoveRequested: function(dx, dy) {
        if (dy !== 0) root.moveSection(dy)
        else if (dx !== 0 && root.focusSection === "band") root.cycleBand(dx)
      }
      onActivateRequested: root.activateSection()
      onReturnRequested: root.activateSection()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.moveSection(direction) }
      onTextKey: function(t, modifiers) {
        if (t === "g" && root.focusSection === "password" && root.fieldsEnabled)
          root.generatePassword()
      }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(10)

        // ---- header ----
        Column {
          width: parent.width
          spacing: Style.space(2)

          PanelSectionHeader {
            width: parent.width
            text: strings.t("panel.title")
          }

          Text {
            textFormat: Text.PlainText
            width: parent.width
            text: root.apActive
              ? strings.t("panel.on").arg(root.ap.ssid || "")
              : (root.statusLoaded ? strings.t("panel.off") : strings.t("panel.checking"))
            color: root.apActive ? Commons.Color.accent : Qt.darker(root.bar.foreground, 1.3)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
          }

          Text {
            visible: root.upstreamText() !== ""
            textFormat: Text.PlainText
            width: parent.width
            text: root.upstreamText()
            color: Qt.darker(root.bar.foreground, 1.6)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }
        }

        // ---- problem / notice ----
        Text {
          visible: !root.apActive && root.problem !== "" && root.statusLoaded
          textFormat: Text.PlainText
          width: parent.width
          text: root.problemText()
          wrapMode: Text.Wrap
          color: Commons.Color.urgent
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        Text {
          visible: !root.apActive && root.problem === "" && root.shareMode === "concurrent" && root.statusLoaded
          textFormat: Text.PlainText
          width: parent.width
          text: strings.t("panel.wifiShareReady")
          wrapMode: Text.Wrap
          color: Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        Text {
          visible: !root.apActive && root.problem === "" && root.ethernetReady && root.shareMode !== "concurrent" && root.statusLoaded
          textFormat: Text.PlainText
          width: parent.width
          text: strings.t("panel.ethernetReady")
          wrapMode: Text.Wrap
          color: Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        Text {
          visible: !root.apActive && root.candidateConnected && root.problem === "" && root.shareMode === "exclusive" && root.statusLoaded
          textFormat: Text.PlainText
          width: parent.width
          text: strings.t("panel.willDisconnect")
          wrapMode: Text.Wrap
          color: Qt.darker(root.bar.foreground, 1.4)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        Text {
          visible: root.notice !== ""
          textFormat: Text.PlainText
          width: parent.width
          text: root.notice
          wrapMode: Text.Wrap
          color: Commons.Color.urgent
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        // ---- SSID ----
        Column {
          width: parent.width
          spacing: Style.space(4)
          visible: !root.apActive

          PanelSectionHeader {
            width: parent.width
            text: strings.t("panel.ssid")
          }
          TextField {
            id: ssidField
            width: parent.width
            placeholderText: strings.t("panel.ssidPlaceholder")
            foreground: root.bar.foreground
            accent: Commons.Color.accent
            enabled: root.fieldsEnabled
            text: root.ssid
            hasCursor: root.cursorActive && root.focusSection === "ssid"
            onTextEdited: { root.ssid = text; root.ssidTouched = true }
            Keys.onEscapePressed: root.focusSection = "action"
            Keys.onReturnPressed: root.focusSection = "password"
            Keys.onEnterPressed: root.focusSection = "password"
          }
        }

        // ---- password ----
        Column {
          width: parent.width
          spacing: Style.space(4)
          visible: !root.apActive

          PanelSectionHeader {
            width: parent.width
            text: strings.t("panel.password")
          }
          RowLayout {
            width: parent.width
            spacing: Style.space(6)

            TextField {
              id: passwordField
              Layout.fillWidth: true
              placeholderText: strings.t("panel.passwordPlaceholder")
              foreground: root.bar.foreground
              accent: Commons.Color.accent
              enabled: root.fieldsEnabled
              password: true
              revealed: root.passwordRevealed
              text: root.password
              hasCursor: root.cursorActive && root.focusSection === "password"
              onTextEdited: { root.password = text; root.passwordTouched = true }
              Keys.onEscapePressed: root.focusSection = "ssid"
              Keys.onReturnPressed: root.focusSection = "band"
              Keys.onEnterPressed: root.focusSection = "band"
            }

            PanelActionButton {
              iconText: root.passwordRevealed ? "󰈉" : "󰈈"
              tooltipText: root.passwordRevealed ? strings.t("panel.hidePassword") : strings.t("panel.reveal")
              enabled: root.fieldsEnabled
              onClicked: root.passwordRevealed = !root.passwordRevealed
            }
            PanelActionButton {
              iconText: "󰝮"
              tooltipText: strings.t("panel.generate")
              enabled: root.fieldsEnabled
              onClicked: root.generatePassword()
            }
          }
        }

        // ---- band ----
        Column {
          width: parent.width
          spacing: Style.space(4)
          visible: !root.apActive

          PanelSectionHeader {
            width: parent.width
            text: strings.t("panel.band")
          }
          Button {
            id: bandButton
            text: root.bandLabel()
            bordered: true
            horizontalPadding: Style.spacing.controlPaddingX
            hasCursor: root.cursorActive && root.focusSection === "band"
            enabled: root.fieldsEnabled
            onClicked: root.cycleBand(1)
          }
        }

        // ---- clients ----
        Column {
          width: parent.width
          spacing: Style.space(4)
          visible: root.apActive

          PanelSectionHeader {
            width: parent.width
            text: strings.t("panel.clientsTitle")
          }
          Text {
            textFormat: Text.PlainText
            width: parent.width
            text: strings.tn("panel.clients", root.ap.clients ? root.ap.clients.length : 0)
              .arg(Commons.I18n.formatNumber(root.ap.clients ? root.ap.clients.length : 0))
            color: Qt.darker(root.bar.foreground, 1.3)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
          Text {
            visible: root.ap.clients && root.ap.clients.length > 0
            textFormat: Text.PlainText
            width: parent.width
            text: (root.ap.clients || []).join("  ")
            color: Qt.darker(root.bar.foreground, 1.6)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            wrapMode: Text.Wrap
          }
        }

        // ---- action ----
        Button {
          id: actionButton
          width: parent.width
          text: root.busy ? strings.t("panel.working")
            : root.apActive ? strings.t("panel.stop") : strings.t("panel.start")
          bordered: true
          enabled: root.apActive ? !root.busy : (root.statusLoaded && root.problem === "" && !root.busy)
          hasCursor: root.cursorActive && root.focusSection === "action"
          onClicked: root.toggleSharing()
        }
      }
    }
  }
}
