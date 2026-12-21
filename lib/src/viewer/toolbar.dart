import 'package:dicom_tags/dicom_tags.dart';
import 'package:flutter/material.dart';

import 'viewer_controller.dart';

/// Controls for a [DicomViewerController]: tool selection, window presets,
/// invert, reset, play/pause and a frame slider.
///
/// Built from plain Material widgets, so it follows the app's [Theme]. The
/// frame controls only appear for images with more than one frame.
class DicomViewerToolbar extends StatelessWidget {
  /// Creates a toolbar bound to [controller].
  const DicomViewerToolbar({super.key, required this.controller});

  /// The controller to read and drive.
  final DicomViewerController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final ready = controller.renderedImage != null;
        final isColor = controller.image?.isColor ?? false;
        final count = controller.frameCount;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  SegmentedButton<DicomViewerTool>(
                    showSelectedIcon: false,
                    emptySelectionAllowed: false,
                    selected: {controller.tool},
                    onSelectionChanged: ready
                        ? (selection) => controller.setTool(selection.first)
                        : null,
                    segments: [
                      const ButtonSegment(
                        value: DicomViewerTool.pan,
                        icon: Icon(Icons.pan_tool_outlined),
                        tooltip: 'Pan and zoom',
                      ),
                      ButtonSegment(
                        value: DicomViewerTool.windowLevel,
                        icon: const Icon(Icons.contrast),
                        tooltip: 'Window and level',
                        enabled: !isColor,
                      ),
                      const ButtonSegment(
                        value: DicomViewerTool.probe,
                        icon: Icon(Icons.colorize),
                        tooltip: 'Probe value',
                      ),
                    ],
                  ),
                  _PresetsButton(
                    controller: controller,
                    enabled: ready && !isColor,
                  ),
                  IconButton(
                    tooltip: 'Invert',
                    isSelected: controller.invert,
                    icon: const Icon(Icons.invert_colors_outlined),
                    selectedIcon: const Icon(Icons.invert_colors),
                    onPressed: ready ? controller.toggleInvert : null,
                  ),
                  IconButton(
                    tooltip: 'Reset view',
                    icon: const Icon(Icons.restart_alt),
                    onPressed: ready ? controller.resetView : null,
                  ),
                  if (count > 1)
                    IconButton(
                      tooltip: controller.isPlaying ? 'Pause' : 'Play',
                      icon: Icon(
                        controller.isPlaying ? Icons.pause : Icons.play_arrow,
                      ),
                      onPressed: ready ? controller.togglePlay : null,
                    ),
                ],
              ),
              if (count > 1)
                Row(
                  children: [
                    Expanded(
                      child: Slider(
                        min: 0,
                        max: (count - 1).toDouble(),
                        divisions: count - 1,
                        value: controller.frameIndex
                            .clamp(0, count - 1)
                            .toDouble(),
                        label: '${controller.frameIndex + 1}',
                        semanticFormatterCallback: (value) =>
                            'Frame ${value.round() + 1} of $count',
                        onChanged: ready
                            ? (value) => controller.setFrame(value.round())
                            : null,
                      ),
                    ),
                    Text('${controller.frameIndex + 1}/$count'),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}

class _PresetsButton extends StatelessWidget {
  const _PresetsButton({required this.controller, required this.enabled});

  final DicomViewerController controller;
  final bool enabled;

  static String _number(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  static String _label(DicomWindow w) {
    final values = 'C ${_number(w.center)}, W ${_number(w.width)}';
    return w.name == null ? values : '${w.name} ($values)';
  }

  @override
  Widget build(BuildContext context) {
    final presets = controller.presets;
    final fileCount = controller.frameWindows.length;
    final current = controller.window;
    return PopupMenuButton<DicomWindow>(
      tooltip: 'Window presets',
      icon: const Icon(Icons.tune),
      enabled: enabled && presets.isNotEmpty,
      onSelected: controller.applyPreset,
      itemBuilder: (context) => [
        for (var i = 0; i < presets.length; i++) ...[
          if (i == fileCount && i > 0) const PopupMenuDivider(),
          CheckedPopupMenuItem<DicomWindow>(
            value: presets[i],
            checked:
                current != null &&
                current.center == presets[i].center &&
                current.width == presets[i].width,
            child: Text(_label(presets[i])),
          ),
        ],
      ],
    );
  }
}
