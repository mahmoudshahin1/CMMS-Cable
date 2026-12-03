import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../domain/enums/department_type.dart';
import '../../domain/enums/machine_status.dart';
import '../../domain/models/machine_model.dart';
import '../../domain/qr_payload.dart';
import '../cubit/machine_cubit.dart';
import '../cubit/machine_state.dart';
import 'machine_detail_screen.dart';
import '../widgets/scanner/scanned_machine_actions.dart';
import '../widgets/scanner/scanner_last_scanned_card.dart';
import '../widgets/scanner/scanner_manual_lookup_panel.dart';
import '../widgets/scanner/scanner_no_camera_fallback.dart';
import '../widgets/scanner/scanner_reticle_overlay.dart';
import '../../../../core/theme/c_palette.dart';
import '../../../../core/widgets/c_brand_header.dart';
import '../../../../core/widgets/c_kit.dart';

/// Screen allowing camera-based QR scanning and manual code lookup for cable factory machinery.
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

  void _openMachineDetail(MachineModel machine) {
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => MachineDetailScreen(machineCode: machine.code),
          ),
        )
        .whenComplete(() {
          Future.delayed(const Duration(milliseconds: 600), () {
            if (mounted) setState(() => _isProcessingCode = false);
          });
        });
  }

  void _showUnknownMachineSheet(String rawCode) {
    showCSheet<void>(
      context: context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const CIconTile(
                icon: Icons.qr_code_2_rounded,
                color: CPalette.critical,
                size: 44,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  ctx.tr('machine_qr_unknown_title'),
                  style: TextStyle(
                    color: cTitleColor(ctx),
                    fontSize: 16.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            ctx.trArgs('machine_qr_unknown_body', {'code': rawCode}),
            style: TextStyle(color: cMutedColor(ctx), fontSize: 13.5),
          ),
          const SizedBox(height: 14),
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
      ),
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
      if (widget.pickCodeOnly) {
        Navigator.of(context).pop(matched.code);
        return;
      }
      setState(() => _lastScanned = matched);
      _openMachineDetail(matched);
    } else {
      _showUnknownMachineSheet(trimmed);
    }
  }

  Widget _buildCameraCard(BuildContext context, bool hasCamera) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
        ),
        boxShadow: [
          BoxShadow(
            color: CPalette.blue.withValues(alpha: 0.22),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: AspectRatio(
          aspectRatio: 1.12,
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
      appBar: CAppBar(
        title: context.tr('qs_title'),
        actions: [
          if (hasCamera) ...[
            IconButton(
              icon: Icon(
                _isTorchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                color: _isTorchOn ? AppColors.idleAmber : Colors.white,
              ),
              tooltip: context.tr('flash_toggle_tooltip'),
              onPressed: () async {
                await _scannerController?.toggleTorch();
                setState(() => _isTorchOn = !_isTorchOn);
              },
            ),
            IconButton(
              icon: const Icon(
                Icons.flip_camera_ios_rounded,
                color: Colors.white,
              ),
              tooltip: context.tr('camera_toggle_tooltip'),
              onPressed: () => _scannerController?.switchCamera(),
            ),
          ],
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildCameraCard(context, hasCamera),
              const SizedBox(height: 18),
              ScannerManualLookupPanel(
                manualInputController: _manualInputController,
                isProcessingCode: _isProcessingCode,
                onCodeSubmitted: _handleCodeDetected,
              ),
              const SizedBox(height: 18),
              Text(
                context.tr('qs_last_scanned'),
                style: TextStyle(
                  color: cMutedColor(context),
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              ScannerLastScannedCard(
                machine: last,
                onTap: last == null ? null : () => _openMachineDetail(last!),
              ),
              const SizedBox(height: 12),
              if (last != null)
                ScannedMachineActions(machine: last, compact: true)
              else
                Opacity(
                  opacity: 0.5,
                  child: IgnorePointer(
                    child: ScannerButtonRow(
                      children: [
                        CGradientButton(
                          label: context.tr('qs_report_breakdown'),
                          icon: Icons.warning_amber_rounded,
                          onPressed: () {},
                        ),
                        CSoftButton(label: context.tr('qs_maint_log')),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
