import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../work_orders/presentation/screens/create_repair_request_screen.dart';
import '../../domain/enums/department_type.dart';
import '../../domain/enums/machine_status.dart';
import '../../domain/models/machine_model.dart';
import '../../domain/qr_payload.dart';
import '../cubit/machine_cubit.dart';
import '../cubit/machine_state.dart';
import '../widgets/scanner/scanned_machine_actions.dart';
import '../widgets/scanner/scanner_last_scanned_card.dart';
import '../widgets/scanner/scanner_manual_lookup_panel.dart';
import '../widgets/scanner/scanner_no_camera_fallback.dart';
import '../widgets/scanner/scanner_reticle_overlay.dart';
import 'machine_detail_screen.dart';

/// Screen allowing camera-based QR scanning and manual code lookup for cable
/// factory machinery.
class QrMachineScannerScreen extends StatefulWidget {
  final bool pickCodeOnly;

  const QrMachineScannerScreen({super.key, this.pickCodeOnly = false});

  @override
  State<QrMachineScannerScreen> createState() => _QrMachineScannerScreenState();
}

class _QrMachineScannerScreenState extends State<QrMachineScannerScreen>
    with SingleTickerProviderStateMixin {
  MobileScannerController? _scannerController;
  late final AnimationController _laserController;
  final TextEditingController _manualInputController = TextEditingController();

  bool _isProcessingCode = false;
  MachineModel? _lastScanned;
  bool _isTorchOn = false;

  bool get _isCameraSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    if (_isCameraSupported) {
      try {
        _scannerController = MobileScannerController(
          detectionSpeed: DetectionSpeed.normal,
          facing: CameraFacing.back,
          torchEnabled: false,
        );
      } catch (_) {
        _scannerController = null;
      }
    }

    _laserController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _scannerController?.dispose();
    _laserController.dispose();
    _manualInputController.dispose();
    super.dispose();
  }

  void _openMachineDetail(MachineModel machine) => _open(MachineDetailScreen(machineCode: machine.code));

  void _open(Widget screen) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => screen))
        .whenComplete(() {
          Future.delayed(const Duration(milliseconds: 600), () {
            if (mounted) setState(() => _isProcessingCode = false);
          });
        });
  }

  void _showUnknownMachineSheet(String rawCode) {
    showAppSheet<void>(
      context,
      title: context.tr('machine_qr_unknown_title'),
      body: (ctx) {
        final colors = CmmsColors.of(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(AppSpace.sm + 4),
              decoration: BoxDecoration(
                color: colors.danger.withValues(alpha: 0.10),
                borderRadius: AppRadius.mdAll,
                border: Border.all(
                  color: colors.danger.withValues(alpha: 0.30),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.qr_code_2_rounded,
                    color: colors.danger,
                    size: 22,
                  ),
                  const SizedBox(width: AppSpace.sm + 2),
                  Expanded(
                    child: Text(
                      ctx.trArgs('machine_qr_unknown_body', {'code': rawCode}),
                      style: AppText.body(ctx).copyWith(color: colors.ink),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.md),
            ScannerManualLookupPanel(
              manualInputController: _manualInputController,
              isProcessingCode: false,
              onCodeSubmitted: (code) {
                Navigator.of(ctx).pop();
                setState(() => _isProcessingCode = false);
                _handleCodeDetected(code);
              },
            ),
          ],
        );
      },
    ).whenComplete(() {
      Future.delayed(const Duration(milliseconds: 600), () {
        if (mounted) setState(() => _isProcessingCode = false);
      });
    });
  }

  void _handleCodeDetected(String rawCode) {
    if (_isProcessingCode) return;
    final parsed = parseMachineQr(rawCode);
    final trimmed = parsed ?? rawCode.trim();
    if (trimmed.isEmpty) return;

    setState(() => _isProcessingCode = true);

    final machineState = context.read<MachineCubit>().state;
    List<MachineModel> allMachines = [];
    if (machineState is MachineLoaded) {
      allMachines = machineState.allMachines;
    }

    final matched = parsed == null
        ? const MachineModel(
            id: '',
            code: '',
            name: '',
            department: DepartmentType.drawing,
            status: MachineStatus.running,
            subCategory: '',
          )
        : allMachines.firstWhere(
            (m) =>
                m.code.toLowerCase() == parsed.toLowerCase() ||
                m.id.toLowerCase() == parsed.toLowerCase(),
            orElse: () => const MachineModel(
              id: '',
              code: '',
              name: '',
              department: DepartmentType.drawing,
              status: MachineStatus.running,
              subCategory: '',
            ),
          );

    if (matched.code.isNotEmpty) {
      final currentUser = context.read<AuthCubit>().currentUser;
      if (currentUser != null &&
          !currentUser.canAccessFactory(matched.effectiveFactoryCode)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                context.isArabic
                    ? 'هذه الماكينة (${matched.code}) تابعة لمصنع آخر ولا تملك صلاحية الوصول إليها.'
                    : 'Machine ${matched.code} belongs to another factory outside your access.',
              ),
            ),
          );
        }
        setState(() => _isProcessingCode = false);
        return;
      }
      if (widget.pickCodeOnly) {
        Navigator.of(context).pop(matched.code);
        return;
      }
      setState(() => _lastScanned = matched);
      // An operator scans to report; the machine's page is one tap away below.
      final reports = currentUser?.role == UserRole.operator && canReportMachineBreakdown(currentUser, matched);
      reports ? _open(CreateRepairRequestScreen(initialMachine: matched)) : _openMachineDetail(matched);
    } else {
      _showUnknownMachineSheet(trimmed);
    }
  }

  Widget _buildCameraCard(BuildContext context, bool hasCamera) {
    final colors = CmmsColors.of(context);
    return Container(
      decoration: BoxDecoration(
        borderRadius: AppRadius.xlAll,
        color: CmmsColors.dark.surface,
        border: Border.all(color: colors.border),
      ),
      child: ClipRRect(
        borderRadius: AppRadius.xlAll,
        child: AspectRatio(
          aspectRatio: 1.05,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (hasCamera)
                MobileScanner(
                  controller: _scannerController!,
                  onDetect: (capture) {
                    final List<Barcode> barcodes = capture.barcodes;
                    for (final barcode in barcodes) {
                      final rawVal = barcode.rawValue;
                      if (rawVal != null && rawVal.isNotEmpty) {
                        _handleCodeDetected(rawVal);
                        break;
                      }
                    }
                  },
                  errorBuilder: (context, error) =>
                      const ScannerNoCameraFallback(),
                )
              else
                const ScannerNoCameraFallback(),
              ScannerReticleOverlay(laserController: _laserController),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final hasCamera = _isCameraSupported && _scannerController != null;
    MachineModel? last = _lastScanned;
    final machineState = context.watch<MachineCubit>().state;
    if (last != null && machineState is MachineLoaded) {
      for (final m in machineState.allMachines) {
        if (m.id == last!.id) {
          last = m;
          break;
        }
      }
    }

    return Scaffold(
      backgroundColor: colors.bg,
      body: Column(
        children: [
          ScreenHeader.compact(
            title: context.tr('qs_title'),
            actions: [
              if (hasCamera) ...[
                IconButton(
                  icon: Icon(
                    _isTorchOn
                        ? Icons.flash_on_rounded
                        : Icons.flash_off_rounded,
                    color: _isTorchOn ? colors.warning : colors.ink,
                  ),
                  tooltip: context.tr('flash_toggle_tooltip'),
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () async {
                    await _scannerController?.toggleTorch();
                    setState(() => _isTorchOn = !_isTorchOn);
                  },
                ),
                IconButton(
                  icon: Icon(
                    Icons.flip_camera_ios_rounded,
                    color: colors.ink,
                  ),
                  tooltip: context.tr('camera_toggle_tooltip'),
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () => _scannerController?.switchCamera(),
                ),
              ],
            ],
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.md,
                AppSpace.md,
                AppSpace.md,
                AppSpace.lg,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildCameraCard(context, hasCamera),
                  const SizedBox(height: AppSpace.md),
                  ScannerManualLookupPanel(
                    manualInputController: _manualInputController,
                    isProcessingCode: _isProcessingCode,
                    onCodeSubmitted: _handleCodeDetected,
                  ),
                  if (last != null) ...[
                    const SizedBox(height: AppSpace.lg),
                    SectionHeader(title: context.tr('qs_last_scanned')),
                    const SizedBox(height: AppSpace.sm),
                    ScannerLastScannedCard(
                      machine: last,
                      onTap: () => _openMachineDetail(last!),
                    ),
                    const SizedBox(height: AppSpace.sm + 4),
                    ScannedMachineActions(machine: last),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
