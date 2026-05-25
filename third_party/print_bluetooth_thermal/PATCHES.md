# 本地补丁（相对 pub.dev 1.2.2）

1. `writebytes` / `writebytesChinese`：去掉每包前注入的 `\n`，避免 ESC/POS 指令被截断、只走空白纸。
2. `writebytes`：字节用 `(lista[i] and 0xFF).toByte()`，避免有符号截断。
3. Android 12+ 无 `BLUETOOTH_CONNECT` 时返回 `result.error`，避免 Flutter 侧永久等待。
