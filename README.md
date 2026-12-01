# 🍷 Bebidas Delivery App

<p align="center">
  <img src="https://img.shields.io/badge/Flutter-3.47+-02569B?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Dart-3.13+-0175C2?style=for-the-badge&logo=dart&logoColor=white" alt="Dart" />
  <img src="https://img.shields.io/badge/Architecture-Modular_Monolith-success?style=for-the-badge" alt="Architecture" />
  <img src="https://img.shields.io/badge/Team-5_Developers-orange?style=for-the-badge" alt="Team" />
  <img src="https://img.shields.io/badge/Tests-Flutter_Test-brightgreen?style=for-the-badge" alt="Flutter tests" />
</p>

---

## 📌 Visión del Proyecto

**Bebidas Delivery App** es una plataforma móvil multiplataforma desarrollada en **Flutter** para Android e iOS que conecta de forma ágil y colaborativa a cuatro actores fundamentales:

* 🛒 **Clientes:** Exploración de catálogo unitienda, cálculo de precios por volumen, gestión de envases retornables y negociación de tarifas de delivery en tiempo real.
* 🏪 **Licorerías y Comercios:** Gestión de disponibilidad, horarios, confirmación/rechazo de pedidos y modalidades de entrega (delivery propio, repartidor externo o retiro en local).
* 🛵 **Repartidores:** Visualización de solicitudes de pedidos confirmados, envío de ofertas y contraofertas, tracking y confirmación de entregas.
* 🎉 **Proveedores de Eventos:** Catálogo de servicios especializados (bartenders, barras móviles, hielo, sonido y catering).

---

## 🏛️ Arquitectura del Software: Monolito Modular

El proyecto implementa un **Monolito Modular dividido por funcionalidades**, donde cada módulo tiene una separación estricta de cuatro capas:

```
presentation  ──►  application  ──►  domain  ◄──  infrastructure
   (UI/State)        (Casos de Uso)   (Reglas Puras)   (Firebase/GPS)
```

```
lib/
├── app/                                 # Orquestador global de la aplicación
│   ├── app.dart                         # MaterialApp y configuración raíz
│   ├── router/                          # Enrutamiento modular desacoplado
│   ├── theme/                           # Estilos y tokens visuales (Material 3)
│   └── dependency_injection/            # Inyector de dependencias transversal
│
├── core/                                # Elementos transversales comunes (exclusivo)
│   ├── constants/                       # Constantes del sistema
│   ├── di/                              # Contratos para inyección modular (FeatureDiModule)
│   ├── errors/                          # Failures de dominio y Excepciones de infraestructura
│   ├── result/                          # Result<S, F> con sealed classes de Dart 3
│   └── router/                          # Contratos de rutas modulares (FeatureRouteModule)
│
└── features/                            # Módulos funcionales independientes
    ├── auth/ & users/ & chat/           # 👤 Identidad, perfiles y mensajería
    ├── stores/ & products/ & pricing/   # 🏬 Comercios, catálogo y precios por volumen
    ├── returnable_containers/           # 🍾 Envases retornables
    ├── cart/ & orders/                  # 🛒 Carrito unitienda y pedidos con precios congelados
    ├── location/ & event_services/      # 🗺️ GPS, distancias Haversine y servicios de eventos
    └── delivery/ & delivery_offers/     # 🛵 Negociación, despacho y calificaciones
```

> [!IMPORTANT]
> **Regla de oro de la capa `domain`:**
> Es **Dart puro**. Está estrictamente prohibido importar Firebase, Cloud Firestore, Flutter widgets, geolocator o paquetes externos dentro de cualquier carpeta `domain/`. Todo se comunica mediante contratos e interfaces.

---

## 👥 Equipo de Desarrollo y Distribución de Módulos

El desarrollo está organizado para que cada uno de los 5 desarrolladores sea dueño de un bloque funcional completo de extremo a extremo (de la UI a los datos), minimizando dependencias cruzadas:

| Integrante | Rama de Trabajo | Módulos Asignados | Responsabilidad Principal |
|---|---|---|---|
| **Nibia** | `feature/auth-users-chat` | `auth`, `users`, `chat` | Autenticación, sesión, roles (`client`, `store`, `driver`, `eventProvider`), perfiles y chat en tiempo real. |
| **Wendy** | `feature/stores-products` | `stores`, `products`, `pricing`, `returnable_containers` | Gestión de comercios, horarios, disponibilidad de productos, precios por cantidad (**RN04**) y cálculo de envases (**RN05**). |
| **David** | `feature/cart-orders` | `cart`, `orders` | Carrito unitienda (**RN07**), creación de pedidos, precios congelados históricos (**RN08**), confirmación y ciclo de vida (**RN01**). |
| **Adriano** | `feature/location-services` | `location`, `event_services` | Coordenadas, cálculo de distancias Haversine, soporte de mapas/GPS y catálogo de proveedores para eventos. |
| **Néstor** | `feature/delivery-offers` | `delivery`, `delivery_offers`, `ratings` | Modalidades de entrega (**RN02**), negociación de tarifas, cierre atómico de ofertas (**RN06**), alternativas (**RN03**) y calificaciones. |

---

## ⚖️ Reglas de Negocio Implementadas en Dominio

* **RN01:** El comercio debe confirmar el pedido antes de que el cliente o el sistema pueda solicitar un repartidor externo.
* **RN02:** El comercio puede ofrecer entrega propia, repartidor externo o retiro en tienda.
* **RN03:** Si no hay repartidores disponibles, el cliente puede: esperar, aumentar oferta, retirar en local, usar delivery propio o cancelar.
* **RN04:** Precios escalonados según volumen/cantidad de compra.
* **RN05:** En productos retornables, **únicamente se cobra la garantía por los envases faltantes** que el cliente no entregue vacíos.
* **RN06:** Al aceptar la oferta de un repartidor, **todas las demás ofertas pendientes se cierran automáticamente**.
* **RN07:** Un pedido/carrito solo puede contener productos de un único comercio.
* **RN08:** El precio pactado en el pedido queda **congelado históricamente**, inmutable ante futuras actualizaciones del catálogo.

---

## 🗓️ Semana 5 | Negociación y Cierre del Flujo

La Semana 5 conecta los módulos ya existentes en un flujo de compra y entrega completo, con datos en memoria listos para la demostración.

### 💬 Chat de texto y avisos en la app
* Bandeja de conversaciones (`/chat`) con último mensaje, hora y contador de no leídos.
* Chat uno a uno (`ChatPage`) para cliente ↔ comercio, cliente ↔ proveedor de eventos y cliente ↔ repartidor.
* `ChatLauncher` es el punto de entrada compartido: garantiza el hilo del contexto y lo abre desde el comercio, la ficha de servicio o la entrega.
* Aviso dentro de la app (`ChatNotificationService`) cuando entra un mensaje del interlocutor; los mensajes propios no generan aviso.
* Los mensajes simulados (`simulateIncoming`) permiten demostrar la notificación sin backend.

### 💲 Validación de precios, envío y disponibilidad
* Rangos de precio validados: cantidades positivas, escalones sin duplicados, precios mayores a cero y nunca superiores al precio base.
* Desglose de checkout (`PricingBreakdown`) con subtotal, envío y total; tarifa de envío por distancia con base mínima.
* Validación al confirmar la compra: comercio abierto, producto disponible, stock suficiente y un solo comercio por pedido (RN07).
* La validación ocurre en el momento del pago, no solo al agregar al carrito.

### 📦 Modalidad de entrega, estados y pago
* Modalidades: delivery de la tienda, repartidor externo o retiro en local (RN02). El retiro deja el envío en cero.
* Métodos de pago: efectivo o transferencia, registrados antes de confirmar el checkout.
* Ciclo del pedido: creado → confirmado → buscando repartidor → en camino → entregado, con validación de saltos.
* Alternativas cuando no hay repartidores (RN03): esperar, aumentar la tarifa, retirar en local, usar el delivery propio del comercio (si está disponible) o cancelar.
* Pantallas `CheckoutPage`, `MisPedidosPage` y `PedidoEstadoPage` con las acciones disponibles según el estado y la modalidad.

### 🗺️ Precisión GPS y chat con proveedores
* `LocationFix` transporta coordenadas y margen de precisión; las estimaciones marcan si la distancia es aproximada.
* La pantalla de destino muestra la precisión reportada y ofrece fallback manual ante timeout o falta de señal.
* Las fichas y consultas de servicios de eventos abren un chat real con el proveedor, con mensaje inicial contextual.

### 🧭 Semana 6 | Estabilización: Ubicación y Servicios (Adriano)
* Permisos GPS verificados: `ACCESS_FINE_LOCATION`/`ACCESS_COARSE_LOCATION` en Android y descripciones de ubicación en iOS.
* Se probaron concesión, denegación inicial, denegación permanente, GPS apagado y timeout; cada estado ofrece una acción compatible (reintentar, abrir ajustes, dirección manual o modo simulado).
* Las distancias usan Haversine, se ordenan y filtran por radio, y las tarifas se muestran como referencia. El margen de precisión se conserva en las estimaciones y una lectura precisa ya no se marca como aproximada.
* Los mapas usan OpenStreetMap con Flutter Map, marcadores de usuario/comercios y datos simulados cuando el GPS no está disponible.
* Interfaz revisada en anchos de 320, 360, 390 y 414 px: campos de contacto y tarjetas de estimación se apilan, los chips del mapa comparten el ancho disponible y los textos largos usan elipsis.
* Servicios de eventos verificados: listado con filtros, detalle de ficha, formulario de consulta, seguimiento y chat con el proveedor.

#### Evidencias de la Semana 6
* `test/features/location/responsive_location_pages_test.dart` — mapa y destino en 320/360/390/414 px.
* `test/features/event_services/responsive_event_pages_test.dart` — listado, detalle, consulta, seguimiento y publicación en tamaños de móvil.
* `test/features/location/geolocator_location_repository_test.dart` — permisos reales del plugin, GPS apagado y timeout.
* `test/features/location/location_map_controller_test.dart` — estados de permiso, GPS apagado, timeout, reintento y filtros.
* `test/features/location/location_precision_test.dart` — precisión GPS y etiquetas de distancia.
* Documento completo: [`docs/SEMANA_6_ADRIANO.md`](docs/SEMANA_6_ADRIANO.md).

#### Limitaciones conocidas
* El mapa no incluye navegación turn-by-turn ni geocodificación inversa en tiempo real.
* Los comercios cercanos son datos locales de demostración, no resultados de una API pública.
* La dirección manual usa coordenadas de referencia y no convierte automáticamente la dirección escrita en una ubicación exacta.
* Las rutas y tiempos son estimaciones sin tráfico, cierres viales ni validación real de calles.
* La tarifa es referencial y la ubicación se solicita solo en primer plano.

### 🤝 Negociación de ofertas y cierre de entrega
* El cliente propone una tarifa y el sistema calcula la tarifa referencial por distancia.
* Los repartidores envían ofertas y contraofertas; la pantalla compara monto, repartidor y estado.
* Selección única y atómica (RN06): al aceptar una oferta, todas las demás pendientes se cierran en la misma operación.
* Estados de la entrega: solicitada → asignada → en camino → entregada, además de cancelación.
* Historial de entregas (`/entregas/historial`) con entregas completadas, canceladas y calificación pendiente.
* Calificación de 1 a 5 estrellas con comentario opcional, actualizando el promedio del repartidor.
* Chat directo con el repartidor desde la negociación y desde el historial.

### 🧭 Rutas nuevas de la Semana 5

| Ruta | Pantalla |
|---|---|
| `/chat` | Bandeja de conversaciones y avisos |
| `/pedidos` | Mis pedidos y estados |
| `/entregas/negociacion` | Negociación de la entrega (requiere `req-demo-01` como argumento) |
| `/entregas/historial` | Historial y calificaciones |

La pantalla de bienvenida incluye accesos directos a chat, pedidos, negociación e historial para facilitar la demostración.

### 🎬 Guion de demostración

1. **Dos repartidores, una sola asignación:** abrir *Negociar entrega* (`req-demo-01`), registrar o simular dos ofertas, compararlas y aceptar una. Verificar que la otra queda cerrada y que la entrega pasa a asignada.
2. **Ciclo de la entrega:** avanzar en camino → entregada, abrir el historial y calificar al repartidor con estrellas y comentario.
3. **Sin repartidores:** en *Mis pedidos*, abrir un pedido confirmado sin repartidor y probar esperar, aumentar tarifa, retiro en local, delivery propio (según disponibilidad) y cancelar (RN03).
4. **Chat y avisos:** abrir *Chat y avisos*, entrar a una conversación, enviar un mensaje y simular uno entrante para ver el aviso en la app.
5. **Eventos:** abrir una ficha o una consulta de servicio y usar el botón de chat para conversar con el proveedor.

---

## 🏪 Catálogo de comercios y productos

- Los comercios guardan nombre, dirección, contacto, URL opcional de imagen,
  horarios por día y un estado abierto/cerrado que se cambia manualmente. Los
  horarios se conservan como texto informativo; no cambian el estado automáticamente.
- Cada producto pertenece a un comercio y puede tener una URL opcional de imagen,
  precio base, disponibilidad y precios escalonados. El catálogo filtra por
  comercio y, por defecto, muestra solo productos disponibles; la consulta completa
  también incluye productos agotados. El estado abierto/cerrado no oculta el
  catálogo por sí solo; se valida antes de aceptar una compra.
- El precio por cantidad usa el umbral más alto alcanzado (incluido el límite) y
  conserva el precio base si no se alcanza ninguno. Los umbrales deben ser mayores
  que uno y no pueden duplicarse entre reglas y escalones.
- Para productos retornables, `ContainerFeeCalculator` cobra solo los envases
  faltantes.
- Las imágenes se proporcionan como URL. Si no pueden cargarse, la interfaz de
  gestión muestra un icono de respaldo.

### Integración pendiente para carrito y pedidos

Las reglas de precio por cantidad y garantía ya están implementadas en sus módulos,
pero el flujo actual de compra todavía no las invoca. Al integrar o revisar carrito
y pedidos:

1. Al calcular el precio de un producto para la cantidad solicitada, llamar a
   `product.getUnitPriceForQuantity(quantity)`.
2. Al crear cada `OrderItem`, guardar ese precio como `frozenUnitPrice` para
   conservar el precio acordado (RN08).
3. Para cada producto retornable, llamar a
   `const ContainerFeeCalculator().calculateMissingFee(...)` con la cantidad de
   envases requeridos, los envases devueltos por el cliente y el depósito unitario.
   Sumar las tarifas resultantes y asignarlas a `Order.missingContainersFee`.
   Los productos no retornables no deben generar esta tarifa.
4. Añadir una prueba de integración que compruebe el precio escalonado congelado
   y la garantía por envases faltantes en el total del pedido.

Esta integración requiere que el flujo de pedidos tenga la cantidad devuelta por
producto; no se debe inferir ni reemplazar contratos compartidos sin coordinarlo
con las personas responsables de esos módulos. No es un fallo de los cálculos
unitarios del módulo de comercios/productos.

---

## 🚀 Flujo de Git y Prevención de Conflictos

```mermaid
gitGraph
   commit id: "Initial Commit"
   branch develop
   checkout develop
   commit id: "Estructura Base y Contratos"
   branch feature/auth-users-chat
   branch feature/stores-products
   branch feature/cart-orders
   branch feature/location-services
   branch feature/delivery-offers
   checkout feature/cart-orders
   commit id: "Dominio Carrito & Órdenes"
   checkout develop
   merge feature/cart-orders
```

1. **Rutas Desacopladas:** Cada desarrollador añade sus vistas en su propio `FeatureRouteModule`. Nadie edita el archivo central `app_router.dart`.
2. **Inyección Desacoplada:** Cada desarrollador registra sus servicios en su propio `FeatureDiModule`.
3. **Contratos Públicos entre Módulos:** Para consultar pedidos desde delivery, se consume `OrderDeliveryContract` en lugar de la infraestructura de `orders`.

---

## 🧪 Pruebas Unitarias y Verificación

Las pruebas del dominio se ejecutan de forma instantánea sin necesidad de emuladores ni base de datos:

```bash
# Ejecutar todas las pruebas unitarias
flutter test

# Ejecutar análisis estático de código
flutter analyze
```

### Cobertura de pruebas (Semanas 2, 5 y 6):
- ✅ `test/features/orders/order_business_rules_test.dart` (RN01, RN07, RN08)
- ✅ `test/features/products/pricing_rules_test.dart` (RN04)
- ✅ `test/features/returnable_containers/returnable_container_test.dart` (RN05)
- ✅ `test/features/delivery_offers/delivery_offers_rules_test.dart` (RN06, RN03)
- ✅ `test/features/location/haversine_distance_test.dart` (Cálculo Haversine)
- ✅ `test/features/location/obtener_ubicacion_actual_use_case_test.dart` (Permisos GPS y Ubicación Actual)
- ✅ `test/features/location/obtener_comercios_cercanos_use_case_test.dart` (Comercios ordenados por distancia)
- ✅ `test/features/location/location_map_controller_test.dart` (Estados: denegado, concedido, simulado)
- ✅ `test/features/location/mapa_proximo_page_widget_test.dart` (Visualización de mapa, marcadores y denegación de permisos)
- ✅ `test/features/location/nearby_stores_real_test.dart` (Comercios reales, distancias aproximadas y filtros de radio)
- ✅ `test/features/event_services/publicar_ficha_use_case_test.dart` (Validaciones y reglas de negocio al publicar ficha)
- ✅ `test/features/event_services/in_memory_ficha_servicio_repository_test.dart` (Persistencia y consulta de proveedores de eventos)
- ✅ `test/features/event_services/event_services_controller_test.dart` (Gestión de estado, filtrado y publicación)
- ✅ `test/features/event_services/listado_servicios_page_widget_test.dart` (Consulta interactiva de fichas y filtros por categoría)
- ✅ `test/features/event_services/publicar_ficha_page_widget_test.dart` (Formulario de publicación y validación de campos)
- ✅ `test/features/chat/chat_controller_test.dart` (Carga, envío, no leídos y aviso de mensaje entrante)
- ✅ `test/features/chat/in_memory_chat_repository_test.dart` (Hilos por contexto, persistencia y validaciones)
- ✅ `test/features/chat/chat_notification_service_test.dart` (Avisos solo para mensajes del interlocutor)
- ✅ `test/features/chat/chat_page_widget_test.dart` (Historial y envío de mensajes de texto)
- ✅ `test/features/pricing/pricing_checkout_test.dart` (Tarifa de envío y validación de escalones de precio)
- ✅ `test/features/products/purchase_availability_test.dart` (Comercio abierto, stock y disponibilidad al comprar)
- ✅ `test/features/orders/order_flow_service_test.dart` (Modalidades, pago, estados y alternativas sin repartidores)
- ✅ `test/features/orders/order_flow_controller_test.dart` (Checkout y resolución de ausencia de repartidores)
- ✅ `test/features/location/location_precision_test.dart` (Margen GPS y estimaciones aproximadas)
- ✅ `test/features/location/geolocator_location_repository_test.dart` (Permisos, GPS apagado y timeout del plugin real)
- ✅ `test/features/location/seleccionar_destino_entrega_page_widget_test.dart` (Destino, precisión y fallback manual)
- ✅ `test/features/location/responsive_location_pages_test.dart` (Mapa y destino en 320/360/390/414 px)
- ✅ `test/features/event_services/event_services_chat_link_test.dart` (Chat real con el proveedor desde la ficha)
- ✅ `test/features/event_services/mis_consultas_page_widget_test.dart` (Consulta y chat desde la bandeja de eventos)
- ✅ `test/features/event_services/responsive_event_pages_test.dart` (Pantallas de eventos en tamaños de móvil)
- ✅ `test/features/delivery_offers/delivery_negotiation_domain_test.dart` (Comparación de ofertas, estados y selección única)
- ✅ `test/features/delivery_offers/delivery_negotiation_controller_test.dart` (Propuesta, selección, cancelación, historial y calificación)
- ✅ `test/features/delivery_offers/negociacion_entrega_page_widget_test.dart` (Dos ofertas, una asignación y cierre de la otra)
- ✅ `test/widget_test.dart` (Smoke test de arranque de la app)

---

## 🧾 Flujo de pedidos (Semana 4)

- El cliente selecciona retiro en local, delivery propio o repartidor externo al crear el pedido.
- El comercio entra a **Gestionar pedidos del comercio** para aceptar o rechazar pedidos y registrar preparación, retiro y entrega.
- El cliente consulta los cambios en su historial y puede cancelar mientras el pedido aún no haya sido retirado ni esté en camino.
- Los pedidos rechazados no pueden avanzar ni generar despacho. La elegibilidad del repartidor externo se habilita solo después de la confirmación; la creación de su solicitud pertenece al módulo de delivery.

El prototipo usa almacenamiento en memoria: los datos se pierden al cerrar la aplicación. Para la demo, el ID de sesión del comercio debe coincidir con el `storeId` de los pedidos.

Para Semana 5, cada pedido conserva el método de pago elegido (efectivo o transferencia). Si el seguimiento marca **Sin repartidores disponibles**, el cliente puede retomar la búsqueda, cancelar o elegir retiro/delivery propio solo si el comercio está abierto y ofrece esa modalidad. El aumento de tarifa se delega al flujo de negociación de delivery.

## 💻 Puesta en Marcha Local

```bash
# 1. Clonar el repositorio
git clone https://github.com/NestorAyala123/bebidas-delivery-app.git

# 2. Instalar dependencias
flutter pub get

# 3. Correr la aplicación
flutter run
```
