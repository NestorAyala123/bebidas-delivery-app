# Semana 6 — Estabilización: Ubicación y Servicios (Adriano)

Módulos revisados: `features/location` y `features/event_services`.

Objetivo de la semana: probar permisos GPS, distancias, mapa y servicios;
revisar la interfaz en tamaños de móvil y documentar las limitaciones.

---

## 1. Permisos GPS

### Configuración de plataforma

| Plataforma | Archivo | Configuración |
|---|---|---|
| Android | `android/app/src/main/AndroidManifest.xml` | `ACCESS_FINE_LOCATION` y `ACCESS_COARSE_LOCATION` |
| iOS | `ios/Runner/Info.plist` | `NSLocationWhenInUseUsageDescription` y `NSLocationAlwaysAndWhenInUseUsageDescription` |

La app solicita el permiso en el momento de usar la ubicación. No se pide
permiso en segundo plano para esta entrega.

### Matriz de estados probados

| Estado | Cómo se reproduce | Respuesta de la app | Prueba automatizada |
|---|---|---|---|
| Permiso concedido | Aceptar el diálogo del sistema | Mapa, posición y comercios cercanos | `geolocator_location_repository_test.dart`, `location_map_controller_test.dart`, `mapa_proximo_page_widget_test.dart` |
| Permiso denegado | Rechazar el diálogo | Mensaje claro + reintentar + ajustes + ubicación simulada | `geolocator_location_repository_test.dart`, `mapa_proximo_page_widget_test.dart` |
| Denegado permanentemente | Rechazar y marcar "no volver a preguntar" | Botón directo a ajustes de la app | `geolocator_location_repository_test.dart`, `mapa_proximo_page_widget_test.dart`, `seleccionar_destino_entrega_page_widget_test.dart` |
| GPS apagado | Desactivar ubicación del dispositivo | Aviso + abrir ajustes de ubicación + modo simulado | `geolocator_location_repository_test.dart`, `location_map_controller_test.dart` |
| Sin señal / timeout | Interior, túnel o modo avión | Reintentar, dirección manual o coordenadas de prueba | `geolocator_location_repository_test.dart`, `location_map_controller_test.dart`, `mapa_proximo_page_widget_test.dart` |
| Permiso concedido tras reintento | Denegar y luego aceptar | La pantalla se recupera sin reiniciar | `location_map_controller_test.dart` |

También se puede demostrar cada estado desde el menú superior de
`MapaProximoPage` (Solicitar GPS real, simular denegado, denegado permanente,
GPS apagado y ubicación de prueba).

---

## 2. Distancias y tarifas

- La distancia se calcula con la fórmula **Haversine** en
  `GeoCoordinates.distanceToInKm` (Dart puro, sin paquetes externos).
- `CalcularDistanciaEntregaUseCase` valida coordenadas `(0,0)`, distancias
  negativas, distancias mayores a 50 km y márgenes de precisión inválidos.
- Tiempo estimado: 10 minutos de preparación + 3 minutos por kilómetro.
- Tarifa referencial: base de USD 1.50 + USD 0.50 por kilómetro.
- El margen de precisión GPS se conserva en `DeliveryEstimate`. Una lectura
  mayor a 150 m se muestra como **aproximada**; una lectura precisa ya no se
  etiqueta erróneamente como aproximada.
- Los comercios se ordenan de menor a mayor distancia y se filtran por radio
  (2, 5 o 10 km).

Pruebas: `haversine_distance_test.dart`, `calcular_distancia_entrega_use_case_test.dart`,
`location_precision_test.dart`, `obtener_comercios_cercanos_use_case_test.dart`,
`nearby_stores_real_test.dart`.

---

## 3. Mapa

- `flutter_map` + OpenStreetMap con marcador de usuario, marcadores de comercios
  y selección de comercio.
- El mapa centra la posición al obtener una lectura válida y permite volver con
  el botón "Mi ubicación".
- Si el GPS no está disponible, se puede explorar con coordenadas simuladas o
  con una dirección manual de referencia.
- Los chips de coordenadas y cantidad de tiendas comparten el ancho disponible
  para no solaparse en pantallas de 320 px.

Pruebas: `mapa_proximo_page_widget_test.dart`,
`responsive_location_pages_test.dart`.

---

## 4. Servicios de eventos

- Listado de fichas con búsqueda por texto y filtros por categoría.
- Detalle de la ficha con precio referencial, zona de cobertura, teléfono,
  disponibilidad, descripción y acciones de llamada/chat.
- Formulario de consulta con validaciones de fecha, invitados, presupuesto,
  ubicación, nombre y teléfono.
- Seguimiento en "Mis Consultas de Eventos" con filtros por estado y chat con
  el proveedor.

Pruebas: `listado_servicios_page_widget_test.dart`,
`publicar_ficha_page_widget_test.dart`, `solicitar_consulta_page_widget_test.dart`,
`mis_consultas_page_widget_test.dart`, `event_services_chat_link_test.dart`.

---

## 5. Revisión de interfaz en tamaños de móvil

Se probaron los anchos lógicos **320, 360, 390 y 414 px** (el mínimo de 320 px
corresponde a equipos Android pequeños). La revisión se automatizó con
`setSurfaceSize` y `tester.takeException()`, de modo que cualquier
`RenderFlex overflow` hace fallar la prueba.

| Pantalla | Ajuste realizado |
|---|---|
| `SeleccionarDestinoEntregaPage` | Nombre y teléfono se apilan bajo 420 px; la tarjeta de distancia/tarifa se apila bajo 350 px; el aviso del mapa usa `Expanded` con elipsis. |
| `MapaProximoPage` | Encabezado de lista con `Expanded`/`Flexible` y elipsis; chips de coordenadas y tiendas en una fila flexible; nombre del comercio en una línea con elipsis; hoja de detalle desplazable (`isScrollControlled`) con filas de horario/teléfono flexibles; espacio inferior en la lista para desplazar comercios sobre el FAB. |
| `DetalleFichaPage` | Precio referencial se apila bajo 360 px; botones "Llamar" y "Contactar Chat" se apilan bajo 420 px. |
| `ListadoServiciosPage` | Chips de ubicación/precio con elipsis para no desbordar la tarjeta. |
| `PublicarFichaPage` | Selector de categoría expandido y textos con elipsis. |
| `SolicitarConsultaPage` / `MisConsultasPage` | Verificadas sin desbordamientos en los cuatro anchos. |

Pruebas: `test/features/location/responsive_location_pages_test.dart` y
`test/features/event_services/responsive_event_pages_test.dart`.

---

## 6. Comandos y resultados

```bash
flutter analyze
# No issues found!

flutter test
# All tests passed! (213 pruebas)

flutter test test/features/location test/features/event_services
# Pruebas del módulo de Adriano
```

Para generar el APK de demostración:

```bash
flutter build apk --debug
# Salida: build/app/outputs/flutter-apk/app-debug.apk
```

---

## 7. Guion rápido de verificación manual

1. Abrir **Comercios Cercanos (GPS)** y conceder el permiso: debe aparecer el
   mapa con la posición y los comercios ordenados por distancia.
2. Repetir denegando el permiso: debe mostrarse el mensaje y las acciones de
   reintento, ajustes y ubicación simulada.
3. Simular "Denegado permanente": el botón principal debe abrir los ajustes.
4. Apagar el GPS del dispositivo: debe mostrarse la vista de GPS desactivado.
5. Simular timeout: probar reintento, dirección manual y coordenadas de prueba.
6. Abrir **Dirección y Punto de Entrega**, tocar el mapa y verificar que cambian
   distancia, tiempo y tarifa referencial.
7. Abrir **Servicios para Eventos**, filtrar, entrar a una ficha, solicitar una
   consulta y abrir el chat del proveedor.
8. Repetir los recorridos en un equipo de 320 px de ancho (o con el emulador)
   y confirmar que no hay textos cortados ni filas desbordadas.

---

## 8. Limitaciones conocidas

- El mapa no incluye navegación giro a giro ni geocodificación inversa en
  tiempo real.
- Los comercios cercanos son datos locales de demostración; no provienen de una
  API pública de comercios.
- La dirección manual usa coordenadas de referencia: no convierte el texto
  escrito en una ubicación exacta.
- Las rutas y tiempos son estimaciones sin tráfico, cierres viales ni validación
  real de calles.
- El cálculo de tarifa es referencial y no reemplaza la negociación con el
  repartidor.
- La app solicita ubicación solo en primer plano; no hay seguimiento continuo en
  segundo plano.
- Las pruebas de interfaz usan tamaños lógicos de pantalla; la verificación
  final en dispositivos físicos (Android/iOS) queda como paso de demostración.
