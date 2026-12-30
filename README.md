# Xpulse Rides (iOS)

Aplicación iOS construida **desde cero** en **SwiftUI (iOS 17+)** para planear rutas en moto, recibir indicaciones GPS paso a paso, conectar tableros Bluetooth Low Energy (BLE) compatibles, grabar trayectos automáticamente y llevar el historial de viajes con estadísticas y estimación de combustible.

> **Nota legal y de independencia:** Este proyecto es completamente original y no reutiliza código, activos gráficos, esquemas ni protocolos propietarios de otras aplicaciones. Antes de publicar en el App Store, recuerda revisar el uso comercial de marcas registradas (por ejemplo, "Xpulse" pertenece a Hero MotoCorp).

## Funciones incluidas

- **Planeación de rutas con varias paradas:** Búsqueda de lugares y armado de recorridos tramo por tramo usando `MapKit` (`MKDirections`), reordenamiento de paradas y vista previa antes de guardar o rodar.
- **Lugares cercanos (POIs):** Filtros rápidos en el mapa para gasolineras, comida, cajeros y farmacias (`MKLocalSearch`).
- **Navegación GPS paso a paso:** Indicaciones visuales y de voz en español (`AVSpeechSynthesizer`), distancia al siguiente giro, ETA, velocidad actual y soporte de ubicación en segundo plano (`CoreLocation`).
- **Conexión BLE con tablero + Modo Simulador:** Gestor `CoreBluetooth` con *State Restoration* y una capa de protocolo desacoplada (`DashboardFrameEncoder`) para conectar un adaptador o tablero compatible, además de un **Simulador integrado** para probar toda la app sin hardware físico.
- **Biblioteca local (offline-first):** Rutas guardadas con favoritos, búsqueda, detalle y trazado almacenado en el teléfono. *(Las teselas de **OpenStreetMap** ya visitadas se almacenan en caché local para uso sin conexión).*
- **Registro automático de trayectos:** Graba rutas guiadas y trayectos libres automáticamente cuando el tablero (real o simulado) está conectado.
- **Estadísticas y estimación de combustible:** Duración, distancia, velocidad promedio/máxima, desnivel positivo, estimación referencial en litros (y costo opcional según precio local) y **exportación GPX**.
- **Cuenta y sincronización en la nube (opcional):** *Sign in with Apple*, correo/contraseña y sincronización mediante `supabase/migrations/202612290001_initial_schema.sql` con políticas RLS por usuario.

## Estructura del proyecto

```text
XpulseRides/
├── project.yml                         # Configuración de XcodeGen
├── .github/workflows/ios-build.yml     # CI en macOS para compilar y ejecutar pruebas
├── supabase/migrations/                # Esquema PostgreSQL/Supabase propio con RLS
├── XpulseRides/
│   ├── App/                            # AppState, AppConfig, Info.plist, Entitlements
│   ├── Assets.xcassets/                # AppIcon original, AccentColor (#F97316) y LaunchBackground
│   ├── Models/                         # GeoPoint, Route, Trip, Dashboard, Account
│   ├── Services/                       # OpenStreetMap (MKTileOverlay), MapKit Routing, CoreLocation, CoreBluetooth, TTS, Auth, Sync, LocalStore
│   ├── Utilities/                      # Formatters (métrico/es_CO) y Theme
│   └── Views/                          # Mapa OSM, Rutas, Historial, Moto, Cuenta y Ajustes
└── XpulseRidesTests/                   # Pruebas unitarias XCTest
```

## Cómo compilar y ejecutar en Mac (Xcode)

1. Instala [XcodeGen](https://github.com/yonaskolb/XcodeGen) si no lo tienes:
   ```bash
   brew install xcodegen
   ```
2. Genera el proyecto de Xcode dentro de la carpeta `XpulseRides/`:
   ```bash
   cd XpulseRides
   xcodegen generate
   open XpulseRides.xcodeproj
   ```
3. En Xcode, selecciona tu *Team* en **Signing & Capabilities** (y cambia `PRODUCT_BUNDLE_IDENTIFIER` en `project.yml` si quieres instalarlo en tu iPhone o subirlo a TestFlight).
4. Ejecuta la app (`Cmd + R`) o las pruebas unitarias (`Cmd + U`).

## Compilar sin Mac (GitHub Actions)

El archivo `.github/workflows/ios-build.yml` genera el proyecto con `xcodegen`, compila en `macos-15-intel` (sin firma), verifica que el `Info.plist` compilado conserve todos los permisos y la pantalla completa, ejecuta las pruebas unitarias en el simulador de iOS y genera `XpulseRides-unsigned.ipa`.

## Cómo emparejar con una Xpulse 200 o tablero BLE

Xpulse Rides incluye:
- **Perfil `Xpulse 200 (Auto-detección GATT)`:** escanea sin filtrar UUIDs, recupera dispositivos ya emparejados en iOS, destaca dispositivos cuyo nombre coincide con `Xpulse`/`Hero`/`HMCL`, auto-descubre todos los servicios y características GATT, y permite asignar las características `TX` y `Notify` con un toque desde **Mi Moto**.
- **Perfiles rápidos adicionales:** `Genérico / ESP32 (XR v1)` (`TemplateDashboardEncoder`, trama `"XR"` v1 con CRC-8) y `Nordic UART (NUS)`.
- **Nota sobre el protocolo propietario:** El formato binario propietario de navegación paso a paso del tablero de fábrica de Hero MotoCorp (RideGuide) no está documentado públicamente. La app permite emparejarse, inspeccionar/guardar UUIDs reales y registrar tramas TX/RX; para mostrar flechas nativas en el LCD original se requiere además un codificador (`DashboardFrameEncoder`) que coincida con dicho formato propietario.

## Configurar cuentas y sincronización con Supabase (opcional)

1. Crea tu propio proyecto en [Supabase](https://supabase.com/).
2. Ejecuta `supabase/migrations/202612290001_initial_schema.sql` en el SQL Editor.
3. En `XpulseRides/App/AppConfig.swift`, completa `supabaseURL` y `supabaseAnonKey`.
4. Si más adelante agregas Google Sign-In con el SDK oficial `GoogleSignIn-iOS`, conserva **Sign in with Apple** (ya integrado) para cumplir las directrices de revisión del App Store.

## Notas de publicación en iOS

- En iOS **no** se permiten auto-actualizadores tipo APK desde GitHub Releases; distribuye actualizaciones mediante **TestFlight**, **App Store** o firma personal desde Xcode.
- El permiso de ubicación *Always* y los modos en segundo plano (`location` y `bluetooth-central`) ya están declarados en `Info.plist`.
