# A Mitas

Aplicación móvil en **Flutter (Dart 3)** y micro-web estática complementaria (`/web_guest`) para dividir cuentas de restaurantes y compras mediante una foto del ticket, con **coste de servidor 0 € para siempre**, **sin cuentas de usuario** y **100 % enfocada en privacidad y experiencia instantánea en mesa**.

## Modos de uso

1. **Un solo móvil (100 % Offline):**
   - Captura o selección del ticket → OCR local con Google ML Kit + parser español por coordenadas (`SpanishReceiptParserStrategy`) → lista editable de platos.
   - Comensales rápidos sin registro, asignación táctil a 1 pulgar o reparto `1/N` y `perUnit` al céntimo exacto (`Money` en `int cents`).
   - Barra fija superior de cuadre (*"Faltan X,XX € por asignar"* → `0,00 €`), deslizador de propina/descuento proporcional, exportación en 1 toque a tarjeta PNG (`RepaintBoundary`) o texto WhatsApp (`share_plus`) e historial offline en SQLite (`Drift`).
2. **Mesa Colaborativa P2P sin servidores (QR + Enlace):**
   - Micro-web ultraligera (`/web_guest`) desplegada en GitHub Pages: `https://pelayolt.github.io/Amitas/`.
   - Ticket comprimido en el fragmento `#room=...&key=...&data=...` (GZip + Base64URL) que nunca viaja a ningún servidor y pinta en < 1 segundo.
   - Túnel directo WebRTC (`RTCDataChannel`) en estrella con señalización efímera cifrada **AES-256-GCM** + firmas **BIP-340 Schnorr** sobre relays públicos Nostr (kind `24071`), `wakelock_plus`, cola optimista `pendingActions`, reconexión en `AppLifecycleState.resumed`, recuperación de perfiles (`CLAIM_PROFILE`) y **fallback silencioso a los 4 segundos** a modo local + WhatsApp.

## Arquitectura

Clean Architecture organizada por *features* (`Feature-First`), con **BLoC/Cubit + GetIt**, `Result<T, Failure>` y `domain/` + `core/{error,result,money}` **100 % Dart puro**:

```text
lib/
├── core/          # theme, error, result, di, money (int cents)
└── features/
    ├── receipt_scanner/
    ├── bill_splitter/
    ├── p2p_session/
    ├── summary_export/
    └── history/
web_guest/         # Micro-web HTML5 + CSS3 + ES6 vanilla para GitHub Pages
```

## Comandos rápidos

```bash
flutter pub get
dart analyze --fatal-infos
flutter test
node --test test/web_guest/*.test.mjs
flutter run
```
