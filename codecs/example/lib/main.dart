import 'dart:ui' as ui;

import 'package:dicom_tags_codecs/dicom_tags_codecs.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'decode.dart';

void main() => runApp(const ExampleApp());

const samples = {
  'Gray 12 bit, JPEG 2000 lossless': 'assets/dicom_gray12.dcm',
  'RGB, YBR_RCT, JPEG 2000 lossless': 'assets/dicom_rgb8_rct.dcm',
  'Gray 8 bit, High-Throughput JPEG 2000': 'assets/dicom_ht_gray8.dcm',
};

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'dicom_tags_codecs',
    theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
    home: const ViewerPage(),
  );
}

class ViewerPage extends StatefulWidget {
  const ViewerPage({super.key});

  @override
  State<ViewerPage> createState() => _ViewerPageState();
}

class _ViewerPageState extends State<ViewerPage> {
  Uint8List? _file;
  String _name = '';
  int _frame = 0;
  RenderedFrame? _rendered;
  ui.Image? _image;
  String? _error;
  bool _busy = false;

  Future<void> _openFile() async {
    final picked = await openFile();
    if (picked == null) return;
    _load(await picked.readAsBytes(), picked.name);
  }

  Future<void> _openSample(String asset) async {
    final data = await rootBundle.load(asset);
    _load(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      asset.split('/').last,
    );
  }

  void _load(Uint8List file, String name) {
    _file = file;
    _name = name;
    _frame = 0;
    _show();
  }

  Future<void> _show() async {
    final file = _file;
    if (file == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final rendered = await renderFrameInIsolate(file, _frame);
      final buffer = await ui.ImmutableBuffer.fromUint8List(rendered.rgba);
      final descriptor = ui.ImageDescriptor.raw(
        buffer,
        width: rendered.width,
        height: rendered.height,
        pixelFormat: ui.PixelFormat.rgba8888,
      );
      final codec = await descriptor.instantiateCodec();
      final frame = await codec.getNextFrame();
      if (!mounted) return;
      setState(() {
        _rendered = rendered;
        _image = frame.image;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rendered = _rendered;
    return Scaffold(
      appBar: AppBar(title: const Text('JPEG 2000 DICOM viewer')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: const Key('open'),
                    onPressed: _busy ? null : _openFile,
                    icon: const Icon(Icons.folder_open),
                    label: const Text('Open DICOM file'),
                  ),
                  for (final entry in samples.entries)
                    OutlinedButton(
                      onPressed: _busy ? null : () => _openSample(entry.value),
                      child: Text(entry.key),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'OpenJPEG ${isJpeg2000Supported ? openJpegVersion : '(not supported on this platform)'}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Container(
                  color: Colors.black,
                  alignment: Alignment.center,
                  child: _image == null
                      ? const Text(
                          'Open a file or a sample',
                          style: TextStyle(color: Colors.white70),
                        )
                      : RawImage(
                          key: const Key('frame'),
                          image: _image,
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.medium,
                        ),
                ),
              ),
              if (rendered != null && rendered.frameCount > 1)
                Slider(
                  value: _frame.toDouble(),
                  min: 0,
                  max: rendered.frameCount - 1,
                  divisions: rendered.frameCount - 1,
                  label: '${_frame + 1}',
                  onChanged: _busy
                      ? null
                      : (v) {
                          _frame = v.round();
                          _show();
                        },
                ),
              if (_busy) const LinearProgressIndicator(),
              if (_error != null)
                Text(_error!, style: const TextStyle(color: Colors.red)),
              if (rendered != null)
                Text(
                  '$_name, frame ${_frame + 1} of ${rendered.frameCount}\n'
                  '${rendered.description}\n'
                  'decoded and rendered in '
                  '${(rendered.decodeMicros / 1000).toStringAsFixed(1)} ms',
                  key: const Key('info'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
