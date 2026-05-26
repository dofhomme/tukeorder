package app.web.groons.print_bluetooth_thermal

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothSocket
import java.io.IOException
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.BatteryManager
import android.os.Build
import android.util.Log
import android.widget.Toast
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import java.io.OutputStream
import java.util.UUID
import kotlinx.coroutines.GlobalScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.launch


private const val TAG = "====> print: "
private val SPP_UUID: UUID =
    UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
private var outputStream: OutputStream? = null
private var bluetoothSocket: BluetoothSocket? = null
private lateinit var mac: String

private fun closeBluetoothConnection() {
  try {
    outputStream?.close()
  } catch (_: Exception) {
  }
  try {
    bluetoothSocket?.close()
  } catch (_: Exception) {
  }
  outputStream = null
  bluetoothSocket = null
}

/** PrintTestPlugin */
class PrintBluetoothThermalPlugin: FlutterPlugin, MethodCallHandler {
  /// The MethodChannel that will the communication between Flutter and native Android
  ///
  /// This local reference serves to register the plugin with the Flutter Engine and unregister it
  /// when the Flutter Engine is detached from the Activity
  private lateinit var mContext: Context
  private lateinit var channel : MethodChannel
  private var state:Boolean = false

  //val pluginActivity: Activity = activity
  //private val application: Application = activity.application
  private val myPermissionCode = 34264
  private var activeResult: Result? = null
  private var permissionGranted: Boolean = false

  override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
    channel = MethodChannel(flutterPluginBinding.binaryMessenger, "groons.web.app/print")
    channel.setMethodCallHandler(this)
    this.mContext = flutterPluginBinding.applicationContext
  }

  override fun onMethodCall(call: MethodCall, result: Result) {
    var sdkversion:Int = Build.VERSION.SDK_INT;
    var androidVersion:String = android.os.Build.VERSION.RELEASE;
    activeResult = result
    permissionGranted = ContextCompat.checkSelfPermission(mContext,Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED
    if(call.method == "ispermissionbluetoothgranted"){
      var permission: Boolean = true;
      if(sdkversion >= 31){
        permission = permissionGranted;
      }
      //solicitar el permiso si no esta consedido
      if(!permission){
        val REQUEST_BLUETOOTH_CONNECT = 1
        /*if (ContextCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH) != PackageManager.PERMISSION_GRANTED) {
           ActivityCompat.requestPermissions(mContext, arrayOf(Manifest.permission.BLUETOOTH), REQUEST_BLUETOOTH_CONNECT)
        }*/
        /*val activity = registrar?.activity()
        if (activity != null) {
            if (ContextCompat.checkSelfPermission(activity, Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED) {
                ActivityCompat.requestPermissions(activity, arrayOf(Manifest.permission.BLUETOOTH_CONNECT), REQUEST_BLUETOOTH_CONNECT)
            }
            mensajeToast("Aceptar el permiso")
        }else{
          mensajeToast("No hay activity")
        }*/
      }

      result.success(permission)
    }else if ( !permissionGranted && sdkversion >= 31) {
      Log.i("warning","permission bluetooth granted is false, check in settings that the permission of nearby devices is activated")
      result.error("PERMISSION", "BLUETOOTH_CONNECT not granted", null)
      return;
    }else if (call.method == "getPlatformVersion") {
      result.success("Android $androidVersion")
    }else if (call.method == "getBatteryLevel") {
      val batteryLevel = getBatteryLevel()
      if (batteryLevel != -1) {
        result.success(batteryLevel)
      } else {
        result.error("UNAVAILABLE", "Battery level not available.", null)
      }
    }else if (call.method == "bluetoothenabled") {
      var state:Boolean = false
      val bluetoothAdapter = BluetoothAdapter.getDefaultAdapter()
      if (bluetoothAdapter != null && bluetoothAdapter.isEnabled) {
        state = true
      }
      result.success(state)
    }else if (call.method == "connectionstatus") {
      // 勿向打印机写探测字节（会破坏 ESC/POS 状态并误判断开）
      val connected = bluetoothSocket?.isConnected == true && outputStream != null
      result.success(connected)
    } else if (call.method == "connect") {
      val macimpresora = call.arguments?.toString()?.trim() ?: ""
      if (macimpresora.isEmpty()) {
        result.success(false)
        return
      }
      mac = macimpresora
      GlobalScope.launch(Dispatchers.IO) {
        try {
          closeBluetoothConnection()
          val stream = openBluetoothStream()
          outputStream = stream
          state = stream != null
          withContext(Dispatchers.Main) { result.success(state) }
        } catch (e: Exception) {
          Log.e(TAG, "connect failed: ${e.message}", e)
          closeBluetoothConnection()
          state = false
          withContext(Dispatchers.Main) { result.success(false) }
        }
      }
    }else if (call.method == "writebytes") {
      val bytes: ByteArray = when (val args = call.arguments) {
        is ByteArray -> args
        is List<*> -> ByteArray(args.size) { i ->
          ((args[i] as Number).toInt() and 0xFF).toByte()
        }
        else -> {
          result.success(false)
          return
        }
      }

      val stream = outputStream
      val socket = bluetoothSocket
      if (stream == null || socket?.isConnected != true) {
        result.success(false)
        return
      }
      GlobalScope.launch(Dispatchers.IO) {
        try {
          val chunkSize = 512
          var offset = 0
          while (offset < bytes.size) {
            val end = minOf(offset + chunkSize, bytes.size)
            stream.write(bytes, offset, end - offset)
            stream.flush()
            offset = end
            if (offset < bytes.size) {
              Thread.sleep(20)
            }
          }
          withContext(Dispatchers.Main) { result.success(true) }
        } catch (e: Exception) {
          Log.e(TAG, "writebytes failed: ${e.message}", e)
          closeBluetoothConnection()
          withContext(Dispatchers.Main) { result.success(false) }
        }
      }
    }else if (call.method == "printstring") {
      var stringllego: String = call.arguments.toString()
      //var lista = stringllego.split("*")
      //println("lista ${lista.toString()}")
      if(outputStream != null) {
        try{
          var size:Int = 0
          var texto:String = ""
          var linea = stringllego.split("///")
          //Log.d(TAG, "lista llego: ${linea.size}")
          if(linea.size>1) {
            size = linea[0].toInt()
            texto = linea[1]
            if (size < 1 || size > 5) size = 2
          }else{
            size = 2
            texto = stringllego
            //Log.d(TAG, "lista llego 2 texto: ${texto} size: $size")
          }

          //Log.d(TAG, "print text kt: ${texto} size: $size")
          val charset = Charsets.UTF_8
          val byteArray = texto.toByteArray(charset)

          outputStream?.run {
            write(setBytes.size[0])
            write(setBytes.cancelar_chino)
            write(setBytes.caracteres_escape)
            write(setBytes.size[size])
            write(texto.toByteArray(charset("ISO-8859-1")))
            result.success(true)
          }
        }catch (e: Exception){
          result.success(false)
          outputStream = null
          //mensajeToast("Dispositivo fue desconectado, reconecte")
        }
      }else{
        result.success("false")
      }
    }else if (call.method == "writebytesChinese") {
      var lista: List<Int> = call.arguments as List<Int>
      val bytes = ByteArray(lista.size) { i -> (lista[i] and 0xFF).toByte() }
      if(outputStream != null) {
        try{
          outputStream?.run {
            write(bytes)
            result.success(true)
          }
        }catch (e: Exception){
          result.success(false)
          outputStream = null
          //mensajeToast("Dispositivo fue desconectado, reconecte")
          // Log.d(TAG, "state print: ${e.message}")
          /*var ex:String = e.message.toString()
          if(ex=="Broken pipe"){
            Log.d(TAG, "Dispositivo fue desconectado reconecte: ")
            mensajeToast("Dispositivo fue desconectado, reconecte")
          }*/
        }
      }else{
        result.success(false)
      }
    }else if (call.method == "pairedbluetooths") {
      var lista:List<String> = dispositivosVinculados()

      result.success(lista)
    }else if(call.method == "disconnect"){
      closeBluetoothConnection()
      state = false
      result.success(true)
    }else {
      result.notImplemented()
    }
  }


  private fun getBatteryLevel(): Int {
    val batteryLevel: Int
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
      val batteryManager = mContext?.getSystemService(Context.BATTERY_SERVICE) as BatteryManager
      batteryLevel = batteryManager.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
    } else {
      val intent = ContextWrapper(mContext?.applicationContext).registerReceiver(null, IntentFilter(
        Intent.ACTION_BATTERY_CHANGED)
      )
      batteryLevel = intent!!.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) * 100 / intent.getIntExtra(
        BatteryManager.EXTRA_SCALE, -1)
    }

    return batteryLevel
  }

  /** 经典蓝牙 SPP；部分机型 createRfcommSocketToServiceRecord 失败时用 channel 1 兜底。 */
  private fun openBluetoothStream(): OutputStream? {
    val bluetoothAdapter = BluetoothAdapter.getDefaultAdapter()
    if (bluetoothAdapter == null || !bluetoothAdapter.isEnabled) {
      Log.d(TAG, "Bluetooth adapter unavailable or off")
      return null
    }
    val device = bluetoothAdapter.getRemoteDevice(mac)
    bluetoothAdapter.cancelDiscovery()

    var socket: BluetoothSocket? = null
    try {
      socket = device.createRfcommSocketToServiceRecord(SPP_UUID)
      socket.connect()
    } catch (primary: IOException) {
      Log.w(TAG, "SPP UUID connect failed: ${primary.message}, try rfcomm channel 1")
      try {
        val fallback = device.javaClass.getMethod(
          "createRfcommSocket",
          Int::class.javaPrimitiveType,
        )
        socket = fallback.invoke(device, 1) as BluetoothSocket
        socket.connect()
      } catch (fallback: Exception) {
        Log.e(TAG, "rfcomm fallback failed: ${fallback.message}", fallback)
        try {
          socket?.close()
        } catch (_: Exception) {
        }
        return null
      }
    }

    if (socket?.isConnected != true) {
      try {
        socket?.close()
      } catch (_: Exception) {
      }
      return null
    }
    bluetoothSocket = socket
    state = true
    return socket.outputStream
  }

  private fun dispositivosVinculados():List<String>{

    val listItems: MutableList<String> = mutableListOf()

    val bluetoothAdapter: BluetoothAdapter? = BluetoothAdapter.getDefaultAdapter()
    if (bluetoothAdapter == null) {
      //lblmsj.setText("Esta aplicacion necesita de un telefono con bluetooth")
    }
    //si no esta prendido
    if (bluetoothAdapter?.isEnabled == false) {
      //val enableBtIntent = Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE)
      //startActivityForResult(enableBtIntent, REQUEST_ENABLE_BT)
      //mensajeToast("Bluetooth off")
    }
    //buscar bluetooth
    //Log.d(TAG, "buscando dispositivos: ")
    val pairedDevices: Set<BluetoothDevice>? = bluetoothAdapter?.bondedDevices
    pairedDevices?.forEach { device ->
      val deviceName = device.name
      val deviceHardwareAddress = device.address
      listItems.add("$deviceName#$deviceHardwareAddress")
      //Log.d(TAG, "dispositivo: ${device.name}")
    }

    return listItems;
  }

  private fun mensajeToast(mensaje: String){
    Toast.makeText(mContext, mensaje, Toast.LENGTH_SHORT).show()
  }

  class setBytes(){
    companion object {
      //val info = "This is info"
      //fun getMoreInfo():String { return "This is more fun" }

      val enter = "\n".toByteArray()
      val resetear_impresora = byteArrayOf(0x1b, 0x40, 0x0a)
      val cancelar_chino = byteArrayOf(0x1C, 0x2E)
      val caracteres_escape = byteArrayOf(0x1B, 0x74, 0x10)

      val size = arrayOf(
        byteArrayOf(0x1d, 0x21, 0x00), // La fuente no se agranda 0
        byteArrayOf(0x1b, 0x4d, 0x01), // Fuente ASCII comprimida 1
        byteArrayOf(0x1b, 0x4d, 0x00), //Fuente estándar ASCII    2
        byteArrayOf(0x1d, 0x21, 0x11), // Altura doblada 3
        byteArrayOf(0x1d, 0x21, 0x22), // Altura doblada 4
        byteArrayOf(0x1d, 0x21, 0x33) // Altura doblada 5
      )


      //codigos en desuso
      const val HT: Byte = 9
      const val LF: Byte = 10
      const val CR: Byte = 13
      const val ESC: Byte = 27
      const val DLE: Byte = 16
      const val GS: Byte = 29
      const val FS: Byte = 28
      const val STX: Byte = 2
      const val US: Byte = 31
      const val CAN: Byte = 24
      const val CLR: Byte = 12
      const val EOT: Byte = 4
      val INIT = byteArrayOf(27, 64)
      var FEED_LINE = byteArrayOf(10)
      var SELECT_FONT_A = byteArrayOf(20, 33, 0)
      var SET_BAR_CODE_HEIGHT = byteArrayOf(29, 104, 100)
      var PRINT_BAR_CODE_1 = byteArrayOf(29, 107, 2)
      var SEND_NULL_BYTE = byteArrayOf(0)
      var SELECT_PRINT_SHEET = byteArrayOf(27, 99, 48, 2)
      var FEED_PAPER_AND_CUT = byteArrayOf(29, 86, 66, 0)
      var SELECT_CYRILLIC_CHARACTER_CODE_TABLE = byteArrayOf(27, 116, 17)
      var SELECT_BIT_IMAGE_MODE = byteArrayOf(27, 42, 33, -128, 0)
      var SET_LINE_SPACING_24 = byteArrayOf(27, 51, 24)
      var SET_LINE_SPACING_30 = byteArrayOf(27, 51, 30)
      var TRANSMIT_DLE_PRINTER_STATUS = byteArrayOf(16, 4, 1)
      var TRANSMIT_DLE_OFFLINE_PRINTER_STATUS = byteArrayOf(16, 4, 2)
      var TRANSMIT_DLE_ERROR_STATUS = byteArrayOf(16, 4, 3)
      var TRANSMIT_DLE_ROLL_PAPER_SENSOR_STATUS = byteArrayOf(16, 4, 4)
      val ESC_FONT_COLOR_DEFAULT = byteArrayOf(27, 114, 0)
      val FS_FONT_ALIGN = byteArrayOf(28, 33, 1, 27, 33, 1)
      val ESC_ALIGN_LEFT = byteArrayOf(27, 97, 0)
      val ESC_ALIGN_RIGHT = byteArrayOf(27, 97, 2)
      val ESC_ALIGN_CENTER = byteArrayOf(27, 97, 1)
      val ESC_CANCEL_BOLD = byteArrayOf(27, 69, 0)
      val ESC_HORIZONTAL_CENTERS = byteArrayOf(27, 68, 20, 28, 0)
      val ESC_CANCLE_HORIZONTAL_CENTERS = byteArrayOf(27, 68, 0)
      val ESC_ENTER = byteArrayOf(27, 74, 64)
      val PRINTE_TEST = byteArrayOf(29, 40, 65)
    }
  }


  override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    channel.setMethodCallHandler(null)
    closeBluetoothConnection()
    state = false
  }
}
