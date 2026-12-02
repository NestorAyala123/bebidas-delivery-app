import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../domain/entities/driver_status.dart';
import '../../domain/use_cases/get_driver_availability_use_case.dart';
import '../../domain/use_cases/set_driver_availability_use_case.dart';

/// Pantalla para consultar y alternar el estado operativo del repartidor (`DRIVER-01`).
class DriverAvailabilityPage extends StatefulWidget {
  final String driverId;
  final GetDriverAvailabilityUseCase getAvailabilityUseCase;
  final SetDriverAvailabilityUseCase setAvailabilityUseCase;

  const DriverAvailabilityPage({
    super.key,
    this.driverId = 'driver-1',
    required this.getAvailabilityUseCase,
    required this.setAvailabilityUseCase,
  });

  @override
  State<DriverAvailabilityPage> createState() => _DriverAvailabilityPageState();
}

class _DriverAvailabilityPageState extends State<DriverAvailabilityPage> {
  DriverStatus? _currentStatus;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadAvailability();
  }

  Future<void> _loadAvailability() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final result = await widget.getAvailabilityUseCase(widget.driverId);

    if (!mounted) return;

    if (result.isSuccess) {
      setState(() {
        _currentStatus = result.dataOrNull;
        _isLoading = false;
      });
    } else {
      setState(() {
        _errorMessage =
            result.failureOrNull?.message ??
            'Error al consultar disponibilidad';
        _isLoading = false;
      });
    }
  }

  Future<void> _setStatus(DriverStatus targetStatus) async {
    if (_isLoading) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final result = await widget.setAvailabilityUseCase(
      driverId: widget.driverId,
      status: targetStatus,
    );

    if (!mounted) return;

    if (result.isSuccess) {
      setState(() {
        _currentStatus = targetStatus;
        _isLoading = false;
      });
    } else {
      setState(() {
        _errorMessage =
            result.failureOrNull?.message ??
            'Error al actualizar disponibilidad';
        _isLoading = false;
      });
    }
  }

  Future<void> _toggleAvailability() {
    final targetStatus = _currentStatus == DriverStatus.available
        ? DriverStatus.busy
        : DriverStatus.available;
    return _setStatus(targetStatus);
  }

  @override
  Widget build(BuildContext context) {
    final statusLabel = switch (_currentStatus) {
      DriverStatus.available => 'Disponible',
      DriverStatus.busy => 'Ocupado',
      DriverStatus.offline => 'Desconectado',
      null => 'Desconocido',
    };
    final statusTone = switch (_currentStatus) {
      DriverStatus.available => BdStatusTone.delivered,
      DriverStatus.busy => BdStatusTone.pending,
      DriverStatus.offline || null => BdStatusTone.neutral,
    };

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const BdTopBar(
        eyebrow: 'DRIVER-01 · DISPONIBILIDAD',
        title: 'Disponibilidad del Repartidor',
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: AppSpacing.screenPadding,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_errorMessage != null) ...[
                    BdFeedbackBanner(
                      message: _errorMessage!,
                      tone: BdFeedbackTone.error,
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  BdCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Repartidor: ${widget.driverId}',
                          style: AppTypography.helper,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        if (_isLoading && _currentStatus == null)
                          const Center(child: CircularProgressIndicator())
                        else ...[
                          Center(
                            child: BdStatusBadge(
                              label: statusLabel,
                              tone: statusTone,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          BdPrimaryButton(
                            label: _currentStatus == DriverStatus.available
                                ? 'Cambiar a Ocupado'
                                : 'Cambiar a Disponible',
                            icon: _currentStatus == DriverStatus.available
                                ? Icons.pause_circle_outline
                                : Icons.play_circle_outline,
                            isLoading: _isLoading,
                            onPressed: _toggleAvailability,
                          ),
                          if (_currentStatus != DriverStatus.offline) ...[
                            const SizedBox(height: AppSpacing.sm),
                            BdSecondaryButton(
                              label: 'Desconectar turno',
                              icon: Icons.power_settings_new_outlined,
                              onPressed: _isLoading
                                  ? null
                                  : () => _setStatus(DriverStatus.offline),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
