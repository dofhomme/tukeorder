# 本地补丁（相对 pub.dev 1.2.2）

1. **writebytes**：去掉每包前注入的 `\n`；支持 `ByteArray` / `List`；字节 `and 0xFF`；IO 线程写入、512B 分包 + 20ms 间隔；失败时完整关闭 Socket（避免后续假连接）。
2. **connectionstatus**：不再向打印机写空格探测，只查 `BluetoothSocket.isConnected`，避免误断开与破坏 ESC/POS 状态。
3. **connect**：先关闭旧连接；在 IO 线程执行；`createRfcommSocket(1)` 兜底；MAC 为空立即返回。
4. **disconnect**：关闭 Socket + OutputStream。
5. **权限**：无 `BLUETOOTH_CONNECT` 时 `result.error`。
