import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/app/theme/app_theme.dart';
import 'package:bebidas_delivery_app/core/widgets/bd_widgets.dart';

void main() {
  group('Design System Tokens', () {
    test('color palette matches Figma design tokens', () {
      expect(AppColors.primary, const Color(0xFF124D3B));
      expect(AppColors.accent, const Color(0xFFB94A16));
      expect(AppColors.background, const Color(0xFFF4F6F5));
      expect(AppColors.surface, const Color(0xFFFFFFFF));
      expect(AppColors.textPrimary, const Color(0xFF172C25));
    });

    test('typography hierarchy uses Inter with expected sizes and weights', () {
      expect(AppTypography.fontFamily, 'Inter');
      expect(AppTypography.title.fontSize, 20);
      expect(AppTypography.title.fontWeight, FontWeight.w600);
      expect(AppTypography.body.fontSize, 14);
      expect(AppTypography.body.fontWeight, FontWeight.w400);
      expect(AppTypography.helper.fontSize, 12);
      expect(AppTypography.helper.fontWeight, FontWeight.w400);
      expect(AppTypography.priceSmall.fontSize, 14);
      expect(AppTypography.priceLarge.fontSize, 18);
      expect(AppTypography.price.fontWeight, FontWeight.w700);
    });

    test('spacing, radii, and sizes follow scale', () {
      expect(AppSpacing.xs, 4);
      expect(AppSpacing.sm, 8);
      expect(AppSpacing.md, 12);
      expect(AppSpacing.lg, 16);
      expect(AppSpacing.screenMargin, 20);
      expect(AppSpacing.xl, 24);
      expect(AppSpacing.xxl, 32);

      expect(AppRadius.field, 8);
      expect(AppRadius.card, 12);
      expect(AppRadius.button, 12);
      expect(AppSizes.buttonHeight, 48);
      expect(AppSizes.fieldHeight, 48);
      expect(AppSizes.iconSm, 20);
      expect(AppSizes.iconMd, 24);
    });

    test('AppTheme.lightTheme wires Figma palette and fontFamily', () {
      final theme = AppTheme.lightTheme;
      expect(theme.colorScheme.primary, AppColors.primary);
      expect(theme.colorScheme.secondary, AppColors.accent);
      expect(theme.scaffoldBackgroundColor, AppColors.background);
      expect(theme.colorScheme.surface, AppColors.surface);
      expect(theme.textTheme.titleLarge?.fontFamily, 'Inter');
    });
  });

  group('Shared UI Components', () {
    testWidgets('buttons enforce 48px height and handle loading/disabled', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  BdPrimaryButton(
                    label: 'Confirmar pedido',
                    onPressed: () => taps++,
                  ),
                  const SizedBox(height: 8),
                  BdAccentButton(
                    label: 'Agregar · \$3.00',
                    onPressed: () => taps++,
                  ),
                  const SizedBox(height: 8),
                  const BdPrimaryButton(
                    label: 'Cargando',
                    isLoading: true,
                    onPressed: null,
                  ),
                  const SizedBox(height: 8),
                  BdSecondaryButton(
                    label: 'Seguir comprando',
                    onPressed: () => taps++,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      final primaryBox = tester.getSize(find.byType(BdPrimaryButton).first);
      expect(primaryBox.height, greaterThanOrEqualTo(48));

      await tester.tap(find.text('Confirmar pedido'));
      await tester.tap(find.text('Agregar · \$3.00'));
      await tester.tap(find.text('Seguir comprando'));
      expect(taps, 3);
    });

    testWidgets(
      'BdPasswordField toggles visibility and shows Spanish tooltip',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(20),
                child: BdPasswordField(
                  fieldKey: const Key('pwd'),
                  controller: controller,
                ),
              ),
            ),
          ),
        );

        final editable = find.byType(TextField);
        expect(tester.widget<TextField>(editable).obscureText, isTrue);

        await tester.tap(find.byTooltip('Mostrar contraseña'));
        await tester.pump();
        expect(tester.widget<TextField>(editable).obscureText, isFalse);
        expect(find.byTooltip('Ocultar contraseña'), findsOneWidget);
      },
    );

    testWidgets('BdQuantityControl respects min/max bounds and callbacks', (
      tester,
    ) async {
      int? lastValue;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: BdQuantityControl(
              quantity: 2,
              minQuantity: 1,
              maxQuantity: 3,
              breakdownText: '2 × \$2.50 + 2 depósitos de \$0.50',
              onChanged: (v) => lastValue = v,
            ),
          ),
        ),
      );

      expect(find.text('2'), findsOneWidget);
      expect(find.text('2 × \$2.50 + 2 depósitos de \$0.50'), findsOneWidget);

      await tester.tap(find.byTooltip('Aumentar cantidad'));
      expect(lastValue, 3);

      await tester.tap(find.byTooltip('Disminuir cantidad'));
      expect(lastValue, 1);
    });

    testWidgets('BdRatingControl updates score on tap', (tester) async {
      int selected = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: BdRatingControl(
                score: selected,
                label: 'Comercio',
                useStarKeys: true,
                onChanged: (v) => setState(() => selected = v),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('rating-star-4')));
      await tester.pump();
      expect(selected, 4);
      expect(find.text('Comercio · 4 de 5'), findsOneWidget);
    });

    testWidgets('BdBottomBar renders all 3 role variants without overflow', (
      tester,
    ) async {
      for (final role in BdRoleNavKind.values) {
        var tappedIndex = -1;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              bottomNavigationBar: BdBottomBar(
                items: BdBottomBar.itemsForRole(role),
                currentIndex: 0,
                onTap: (i) => tappedIndex = i,
              ),
            ),
          ),
        );

        await tester.tap(find.text(BdBottomBar.itemsForRole(role).last.label));
        expect(tappedIndex, BdBottomBar.itemsForRole(role).length - 1);
      }
    });

    testWidgets('BdConfirmationDialog shows and returns true on confirm', (
      tester,
    ) async {
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await BdConfirmationDialog.show(
                      context,
                      title: 'Cambios guardados',
                      message: 'El producto ya aparece actualizado.',
                      cancelLabel: 'Cancelar',
                    );
                  },
                  child: const Text('Abrir'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Cambios guardados'), findsOneWidget);

      await tester.tap(find.text('Entendido'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });

    testWidgets('all shared cards & states adapt to 320x568 with 1.35x text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 568),
              textScaler: TextScaler.linear(1.35),
            ),
            child: Scaffold(
              appBar: const BdTopBar(
                eyebrow: 'BD · SISTEMA VISUAL',
                title: 'Componentes compartidos',
                unreadNotifications: 3,
              ),
              bottomNavigationBar: BdBottomBar(
                items: BdBottomBar.itemsForRole(BdRoleNavKind.client),
                currentIndex: 0,
                onTap: (_) {},
              ),
              body: ListView(
                padding: AppSpacing.screenPadding,
                children: const [
                  BdAvatar(name: 'Lucía Fernández'),
                  SizedBox(height: AppSpacing.md),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      BdStatusBadge(
                        label: 'Pendiente',
                        tone: BdStatusTone.pending,
                      ),
                      BdStatusBadge(
                        label: 'Aceptado',
                        tone: BdStatusTone.accepted,
                      ),
                      BdStatusBadge(
                        label: 'En camino',
                        tone: BdStatusTone.inTransit,
                      ),
                      BdStatusBadge(
                        label: 'Entregado',
                        tone: BdStatusTone.delivered,
                      ),
                      BdStatusBadge(
                        label: 'Cancelado',
                        tone: BdStatusTone.canceled,
                      ),
                    ],
                  ),
                  SizedBox(height: AppSpacing.md),
                  BdStoreCard(
                    name: 'Licorería Central de Manta con nombre muy largo',
                    subtitle: 'Av. 4 de Noviembre · 0.8 km',
                    metaText: '★ 4.8 · 25–35 min · Abierto',
                    isOpen: true,
                    leadingGraphic: Icon(
                      Icons.storefront_outlined,
                      size: 32,
                      color: AppColors.primary,
                    ),
                  ),
                  SizedBox(height: AppSpacing.md),
                  BdProductCard(
                    name: 'Cerveza Club Premium Retornable 330 ml',
                    priceText: '\$2.50',
                    availabilityText: 'Disponible',
                    depositText: '+ \$0.50/envase',
                  ),
                  SizedBox(height: AppSpacing.md),
                  BdOrderCard(
                    code: '#ORD-1048',
                    dateText: '15 oct · 18:32',
                    storeName: 'Licorería Central',
                    statusLabel: 'Solicitud pendiente',
                    statusTone: BdStatusTone.pending,
                    totalLabel: 'Total de referencia',
                    totalText: '\$18.50',
                  ),
                  SizedBox(height: AppSpacing.md),
                  BdDeliveryOfferCard(
                    code: '#REQ-1048',
                    statusLabel: 'Comercio aceptó',
                    statusTone: BdStatusTone.accepted,
                    title: 'Licorería Central',
                    routeText: 'Av. 4 de Noviembre → Calle 12 y Av. 24',
                    distanceText: '2.4 km',
                    fareText: '\$2.50',
                    footnoteText: 'Pendiente de selección',
                  ),
                  SizedBox(height: AppSpacing.md),
                  BdNotificationCard(
                    title: 'Tu pedido está en camino',
                    message: 'El repartidor retiró el pedido #ORD-1048.',
                    metadata: 'Cliente · hace 2 min',
                    isUnread: true,
                  ),
                  SizedBox(height: AppSpacing.md),
                  BdFeedbackBanner(
                    title: 'No pudimos guardar',
                    message: 'Revisa tu conexión e inténtalo nuevamente.',
                    tone: BdFeedbackTone.error,
                  ),
                  SizedBox(height: AppSpacing.md),
                  BdEmptyState(
                    icon: Icons.shopping_bag_outlined,
                    title: 'Tu carrito está vacío',
                    message: 'Selecciona bebidas de un solo comercio.',
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
