# MP211 Print para iOS (SwiftUI + CoreBluetooth)

Equivalente de la app Android: editor de tickets por bloques (texto, imagen, QR, código de barras, tabla, línea, espacio, dibujo),
fuentes, tablas con autocompletado al 100 %, plantillas guardadas, sets, impresión vertical u horizontal y envío ESC/POS (GS v 0).
El JSON del ticket es el mismo que el de Android (Copiar/Pegar JSON sirve para pasar plantillas entre apps).

## Importante: Bluetooth en iOS
iOS NO permite Bluetooth clásico (SPP). Solo se puede hablar con la impresora por BLE (o por MFi, que no aplica a la MP211).
Antes de entregar la app a un cliente, comprueba que su MP211 sea BLE:
1. Instala "nRF Connect" (gratis) en el iPhone y escanea con la impresora encendida.
2. Si aparece con nombre y, al conectar, tiene un servicio con una característica "Write" o "Write Without Response"
   (suelen ser FFE0/FFE1, 18F0/2AF1 o 49535343-...), esta app funciona.
3. Si no aparece, la MP211 es solo Bluetooth clásico y NO se puede usar desde iPhone con ninguna app; habría que usar
   otro modelo con BLE o el modelo con WiFi/red (TCP 9100), que se puede agregar después.
La pestaña Impresora tiene un diagnóstico que lista los servicios y características BLE de lo que conectes.

## Compilar (necesitas Mac con Xcode 15+)
Opción A (recomendada, con XcodeGen):
    brew install xcodegen
    cd MP211Print && xcodegen generate && open MP211Print.xcodeproj
Opción B (a mano): Xcode > New Project > iOS App (SwiftUI, nombre MP211Print, iOS 16+), borra ContentView/App que crea,
arrastra la carpeta Sources y en Info agrega la clave `NSBluetoothAlwaysUsageDescription` con un texto de motivo.

Luego: Signing & Capabilities > tu Team > corre en un iPhone real (el simulador no tiene Bluetooth).
Para dárselo a un cliente: TestFlight o App Store con tu cuenta de desarrollador (99 USD/año).

## Uso
1. Pestaña Impresora > Buscar impresoras > toca la tuya. Se reconecta sola la próxima vez. Elige papel 58/80 mm.
2. Imprimir prueba.
3. Editor: arma el ticket, orientación vertical/horizontal, Imprimir.
4. Plantillas: guardar, cargar, agregar, imprimir; Sets: marca plantillas en orden y se imprimen una tras otra.

## Diferencias con Android
- Fuentes: se usan las del sistema iOS (Arial, Times New Roman, Courier New, Verdana, Impact...). Calibri no existe en iOS: se usa Avenir Next.
- Los dibujos a mano se conservan e imprimen, pero se dibujan en Android.
- iOS no puede quedar como servidor local en segundo plano, así que no hay puente HTTP/RawBT; se imprime desde la propia app.
- Estado: código escrito sin compilar (no hay Xcode aquí). Si Xcode marca algún error al primer build, mándame el texto.
