package app.medium.companion

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothHidDevice
import android.bluetooth.BluetoothHidDeviceAppSdpSettings
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.Intent
import android.content.pm.PackageManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** The phone as an ordinary Bluetooth gamepad, for when there is no common Wi-Fi. Some makers switch this part of Android off. */
@SuppressLint("MissingPermission")   // everything here runs only after `allowed`
object Hid {
    enum class State { Off, Starting, Ready, Missing }
    var state by mutableStateOf(State.Off); private set
    var connected by mutableStateOf<BluetoothDevice?>(null); private set
    var known by mutableStateOf<List<BluetoothDevice>>(emptyList()); private set
    private var hid: BluetoothHidDevice? = null
    private val adapter: BluetoothAdapter? get() = App.now.getSystemService(BluetoothManager::class.java)?.adapter
    val needs = arrayOf(Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_ADVERTISE)
    val allowed get() = needs.all { App.now.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }
    val isOn get() = adapter?.isEnabled == true
    fun name(d: BluetoothDevice): String = d.name ?: d.address

    /** Sixteen buttons, a hat, two sticks (X/Y, Z/Rz) and two triggers (brake, accelerator), one byte each. */
    private val shape = intArrayOf(0x05, 0x01, 0x09, 0x05, 0xA1, 0x01, 0x85, 0x01,
        0x05, 0x09, 0x19, 0x01, 0x29, 0x10, 0x15, 0x00, 0x25, 0x01, 0x75, 0x01, 0x95, 0x10, 0x81, 0x02,
        0x05, 0x01, 0x09, 0x39, 0x15, 0x00, 0x25, 0x07, 0x35, 0x00, 0x46, 0x3B, 0x01, 0x65, 0x14, 0x75, 0x04, 0x95, 0x01, 0x81, 0x42, 0x65, 0x00, 0x75, 0x04, 0x95, 0x01, 0x81, 0x03,
        0x09, 0x30, 0x09, 0x31, 0x09, 0x32, 0x09, 0x35, 0x15, 0x81, 0x25, 0x7F, 0x35, 0x00, 0x45, 0x00, 0x75, 0x08, 0x95, 0x04, 0x81, 0x02,
        0x05, 0x02, 0x09, 0xC5, 0x09, 0xC4, 0x15, 0x00, 0x26, 0xFF, 0x00, 0x75, 0x08, 0x95, 0x02, 0x81, 0x02, 0xC0).map { it.toByte() }.toByteArray()

    /** Button order of Android's and Linux' gamepads: A B - X Y - LB RB LT RT Back Start Guide LS RS. */
    private val order = listOf(Btn.A to 0, Btn.B to 1, Btn.X to 3, Btn.Y to 4, Btn.LB to 6, Btn.RB to 7, Btn.BACK to 10, Btn.START to 11, Btn.GUIDE to 12, Btn.LS to 13, Btn.RS to 14)
    fun report(s: PadState): ByteArray {
        var b = 0
        for ((bit, n) in order) if (s.buttons and bit != 0) b = b or (1 shl n)
        if (s.lt > 100) b = b or (1 shl 8); if (s.rt > 100) b = b or (1 shl 9)
        val x = (if (s.buttons and Btn.RIGHT != 0) 1 else 0) - (if (s.buttons and Btn.LEFT != 0) 1 else 0); val y = (if (s.buttons and Btn.DOWN != 0) 1 else 0) - (if (s.buttons and Btn.UP != 0) 1 else 0)
        val hat = when (x to y) { 0 to -1 -> 0; 1 to -1 -> 1; 1 to 0 -> 2; 1 to 1 -> 3; 0 to 1 -> 4; -1 to 1 -> 5; -1 to 0 -> 6; -1 to -1 -> 7; else -> 8 }
        fun a(v: Float) = (v.coerceIn(-1f, 1f) * 127).toInt().toByte()
        return byteArrayOf(b.toByte(), (b shr 8).toByte(), hat.toByte(), a(s.lx), a(-s.ly), a(s.rx), a(-s.ry), s.lt.toByte(), s.rt.toByte())
    }

    private val calls = object : BluetoothHidDevice.Callback() {
        override fun onAppStatusChanged(d: BluetoothDevice?, registered: Boolean) = ui { state = if (registered) State.Ready else State.Off; renew() }
        override fun onConnectionStateChanged(d: BluetoothDevice, s: Int) = ui { if (s == BluetoothProfile.STATE_CONNECTED) connected = d else if (s == BluetoothProfile.STATE_DISCONNECTED && connected == d) connected = null; renew() }
        override fun onGetReport(d: BluetoothDevice, type: Byte, id: Byte, size: Int) { hid?.replyReport(d, type, id, report(PadState())) }
    }
    fun renew() { known = if (allowed && isOn) adapter?.bondedDevices.orEmpty().filter { it.bluetoothClass?.majorDeviceClass == android.bluetooth.BluetoothClass.Device.Major.COMPUTER }.sortedBy(::name) else emptyList() }

    fun start() {
        if (!allowed || !isOn || state == State.Ready || state == State.Starting) { renew(); return }
        state = State.Starting
        val ok = adapter?.getProfileProxy(App.now, object : BluetoothProfile.ServiceListener {
            override fun onServiceConnected(p: Int, proxy: BluetoothProfile) {
                hid = proxy as BluetoothHidDevice
                val s = BluetoothHidDeviceAppSdpSettings("Medium", "Medium controller", "Medium", 0x08, shape)   // 0x08: gamepad
                if (!proxy.registerApp(s, null, null, App.now.mainExecutor, calls)) ui { state = State.Missing }
            }
            override fun onServiceDisconnected(p: Int) = ui { hid = null; state = State.Off; connected = null }
        }, BluetoothProfile.HID_DEVICE) == true
        if (!ok) state = State.Missing
        renew()
    }
    fun stop() { hid?.let { h -> connected?.let { h.disconnect(it) }; h.unregisterApp(); adapter?.closeProfileProxy(BluetoothProfile.HID_DEVICE, h) }; hid = null; connected = null; state = State.Off }
    fun connect(d: BluetoothDevice) { hid?.connect(d) }
    fun send(s: PadState) { connected?.let { hid?.sendReport(it, 1, report(s)) } }
}

/** The page before the controller: over Wi-Fi with Medium, or over Bluetooth with anything. */
@Composable fun PadPage() = Column(Modifier.fillMaxSize()) {
    Head("Controller")
    val here = Link.state == Link.State.Connected; val home = Link.home; val c = Hid.connected
    Column(Modifier.fillMaxSize().fade().verticalScroll(rememberScrollState()).padding(start = 20.dp, end = 20.dp, bottom = 180.dp), Arrangement.spacedBy(24.dp)) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp).padding(top = 14.dp, bottom = 10.dp), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
            Icon("gamecontroller", 124.dp, modifier = Modifier.sway())
            Words(if (here) t("Ready for ${home?.name}", "Bereit für ${home?.name}") else if (c != null) t("Ready for ${Hid.name(c)}", "Bereit für ${Hid.name(c)}") else if (home != null) t("Looking for ${home.name}", "Suche ${home.name}") else t("Your phone as a controller", "Dein Handy als Controller"), 23.sp, 700, center = true, even = true)
            Words(if (here) t("For Medium itself and for games that know Xbox controllers.", "Für Medium selbst und für Spiele, die Xbox-Controller kennen.")
                  else if (home != null) t("Medium has to be open there, in the same Wi-Fi.", "Medium muss dort offen sein, im selben WLAN.")
                  else t("Connect it to Medium on your computer, then play from the sofa.", "Verbinde es mit Medium auf deinem Computer, dann spielst du vom Sofa aus."), 15.sp, color = Quiet, center = true, even = true)
            Box(Modifier.padding(top = 10.dp)) {
                if (here || c != null) Main(t("Start controller", "Controller starten"), "gamecontroller.fill") { Nav.playing = true }
                else if (home == null) Main(t("Connect a computer", "Computer verbinden"), "display") { Nav.connecting = true }
            }
        }
        if (here && home?.platform == "windows") Panel { Inside { Words(t("On Windows, games need the free ViGEmBus driver for this. Medium shows how; without it the phone controls Medium only.", "Unter Windows brauchen Spiele dafür den kostenlosen Treiber ViGEmBus. Medium zeigt, wie; ohne ihn steuert das Handy nur Medium."), 14.sp, color = Quiet) } }
        Panel { Setting("hand.draw", t("Buttons tick", "Tasten ticken"), t("A short tap in your hand with every press", "Ein kurzes Tippen in der Hand bei jedem Druck"), on = Nav.buzz) { Nav.buzz = !Nav.buzz; Keep.buzz = Nav.buzz } }
        val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { if (Hid.allowed) Hid.start() }
        val turnOn = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { Hid.start() }
        val show = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { }
        Panel("Bluetooth") {
            if (Hid.state == Hid.State.Missing) Inside { Words(t("This phone does not allow it: its maker switched this part of Android off.", "Dieses Handy erlaubt es nicht: Der Hersteller hat diesen Teil von Android abgeschaltet."), 15.sp) }
            else {
                val on = Hid.state == Hid.State.Ready
                Setting("network", t("Use Bluetooth", "Bluetooth nutzen"), t("Works without Wi-Fi, as an ordinary gamepad. Not every game takes it, and it cannot shake.", "Geht ohne WLAN, als gewöhnliches Gamepad. Nicht jedes Spiel nimmt es, und es vibriert nicht."), on = on) {
                    if (on) Hid.stop() else if (!Hid.allowed) ask.launch(Hid.needs) else if (!Hid.isOn) turnOn.launch(Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE)) else Hid.start()
                }
                if (on) {
                    for (d in Hid.known) Setting("display", Hid.name(d), if (d == c) t("Connected", "Verbunden") else "", end = if (d == c) "checkmark" else "chevron.right") { if (d != c) Hid.connect(d) }
                    Setting("plus", t("Pair a new computer", "Neuen Computer koppeln")) { show.launch(Intent(BluetoothAdapter.ACTION_REQUEST_DISCOVERABLE).putExtra(BluetoothAdapter.EXTRA_DISCOVERABLE_DURATION, 120)); Shelf.note = t("Now look for this phone in the computer's Bluetooth settings.", "Such dieses Handy jetzt in den Bluetooth-Einstellungen des Computers.") }
                }
            }
        }
    }
}
