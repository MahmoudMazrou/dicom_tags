import 'package:dicom_tags_viewer/dicom_tags_viewer.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'decoders.dart';
import 'samples.dart';

void main() {
  // Registers the JPEG 2000 decoder before any image is decoded.
  appDecoders;
  runApp(const ExampleApp());
}

/// Demo app: public sample images that open in the viewer.
class ExampleApp extends StatelessWidget {
  /// Creates the app.
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'dicom_tags_viewer example',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blueGrey),
        useMaterial3: true,
      ),
      home: const GalleryPage(),
    );
  }
}

String _size(int bytes) => bytes >= 1024 * 1024
    ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB'
    : '${(bytes / 1024).toStringAsFixed(0)} KB';

/// Grid of public samples, downloaded when tapped.
class GalleryPage extends StatefulWidget {
  /// Creates the page.
  const GalleryPage({super.key});

  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  final http.Client _client = http.Client();
  final List<SampleItem> _samples = publicSamples();
  final List<SampleItem> _opened = [];

  @override
  void dispose() {
    _client.close();
    for (final item in [..._samples, ..._opened]) {
      item.dispose();
    }
    super.dispose();
  }

  Future<void> _openFiles() async {
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty) return;
    final files = [for (final file in picked) await file.readAsBytes()];
    if (!mounted) return;
    setState(() {
      _opened.add(
        SampleItem.local(
          title: files.length == 1 ? picked.first.name : 'Opened series',
          detail: '${files.length} file${files.length == 1 ? '' : 's'}',
          files: files,
        ),
      );
    });
  }

  void _downloadAll() {
    for (final item in _samples) {
      item.download(_client);
    }
  }

  void _show(SampleItem item) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => ViewerPage(item: item)));
  }

  void _about() {
    showAboutDialog(
      context: context,
      applicationName: 'dicom_tags_viewer example',
      children: const [
        Text(
          'The public samples are downloaded when you tap a card and are not '
          'bundled with the app. Nothing is uploaded.',
        ),
        SizedBox(height: 12),
        Text(sampleCredit),
      ],
    );
  }

  Widget _grid(List<SampleItem> items) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      sliver: SliverGrid.builder(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 220,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.8,
        ),
        itemCount: items.length,
        itemBuilder: (context, index) => _SampleCard(
          item: items[index],
          onTap: () {
            final item = items[index];
            if (item.isReady) {
              _show(item);
            } else {
              item.download(_client);
            }
          },
          onRetry: () => items[index].download(_client),
        ),
      ),
    );
  }

  Widget _header(String text) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
    sliver: SliverToBoxAdapter(
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('DICOM viewer example'),
        actions: [
          IconButton(
            tooltip: 'Download all samples',
            icon: const Icon(Icons.download),
            onPressed: _downloadAll,
          ),
          IconButton(
            tooltip: 'Open file',
            icon: const Icon(Icons.folder_open),
            onPressed: _openFiles,
          ),
          IconButton(
            tooltip: 'About',
            icon: const Icon(Icons.info_outline),
            onPressed: _about,
          ),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          _header('Public samples'),
          _grid(_samples),
          if (_opened.isNotEmpty) ...[_header('Opened files'), _grid(_opened)],
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverToBoxAdapter(
              child: Text(
                sampleCredit,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SampleCard extends StatelessWidget {
  const _SampleCard({
    required this.item,
    required this.onTap,
    required this.onRetry,
  });

  final SampleItem item;
  final VoidCallback onTap;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: item,
      builder: (context, _) {
        final files = item.files;
        final Widget preview;
        String status = item.detail;
        if (files != null) {
          preview = files.length == 1
              ? DicomThumbnail(
                  bytes: files.first,
                  semanticLabel: item.title,
                  decoders: appDecoders,
                )
              : DicomThumbnail.series(
                  files: files,
                  semanticLabel: item.title,
                  decoders: appDecoders,
                );
          if (item.url != null) {
            status = '${_size(files.first.length)}, $status';
          }
        } else if (item.isLoading) {
          final total = item.total;
          preview = Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(
                  value: total == null || total == 0
                      ? null
                      : item.received / total,
                ),
                const SizedBox(height: 8),
                Text(
                  total == null
                      ? _size(item.received)
                      : '${_size(item.received)} / ${_size(total)}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          );
        } else if (item.error != null) {
          preview = Center(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.cloud_off, color: theme.colorScheme.error),
                  const SizedBox(height: 4),
                  Text(
                    'Download failed. Check your connection.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall,
                  ),
                  TextButton(onPressed: onRetry, child: const Text('Retry')),
                ],
              ),
            ),
          );
        } else {
          preview = Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_download_outlined, size: 32),
                const SizedBox(height: 4),
                Text('Tap to download', style: theme.textTheme.bodySmall),
              ],
            ),
          );
        }
        return Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: item.error != null ? null : onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: preview),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(
                        status,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Full-screen viewer with the toolbar.
class ViewerPage extends StatefulWidget {
  /// Creates the page for [item].
  const ViewerPage({super.key, required this.item});

  /// What to show.
  final SampleItem item;

  @override
  State<ViewerPage> createState() => _ViewerPageState();
}

class _ViewerPageState extends State<ViewerPage> {
  final DicomViewerController _controller = DicomViewerController(
    decoders: appDecoders,
  );

  @override
  void initState() {
    super.initState();
    final files = widget.item.files!;
    if (files.length == 1) {
      _controller.loadBytes(files.first);
    } else {
      _controller.loadSeries(files);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.item.title)),
      body: Column(
        children: [
          Expanded(
            child: DicomViewer(
              controller: _controller,
              autofocus: true,
              semanticLabel: widget.item.title,
            ),
          ),
          SafeArea(
            top: false,
            child: DicomViewerToolbar(controller: _controller),
          ),
        ],
      ),
    );
  }
}
