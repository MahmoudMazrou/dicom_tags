import 'dart:math' as math;
import 'dart:typed_data';

import '../dicom_element.dart';
import '../dicom_tag.dart';
import '../dicom_tags.dart';
import 'dicom_compression.dart';
import 'dicom_frame.dart';
import 'dicom_frame_decoder.dart';
import 'dicom_image_exception.dart';
import 'dicom_pixel_info.dart';
import 'dicom_window.dart';
import 'pixel_layout.dart';

export 'dicom_image_exception.dart';

const String _implicitLittleEndian = '1.2.840.10008.1.2';
const String _explicitBigEndian = '1.2.840.10008.1.2.2';
const int _itemTag = 0xFFFEE000;

/// One fragment of encapsulated pixel data.
class _Fragment {
  const _Fragment(this.itemOffset, this.start, this.length);

  /// Offset of the item header from the first fragment's item header, as used
  /// by offset tables.
  final int itemOffset;

  /// Start of the fragment bytes in the Pixel Data value.
  final int start;

  /// Fragment length in bytes.
  final int length;
}

/// The image in a DICOM dataset: pixel attributes, frames and rendering.
///
/// ```dart
/// final image = DicomImage.parse(bytes);
/// final rgba = image.renderRgba(0, window: DicomWindow.lung);
/// ```
class DicomImage {
  /// Wraps a dataset parsed with `stopBeforePixelData: false`.
  ///
  /// Throws [DicomImageException] when there is no Pixel Data or the image
  /// attributes (Rows, Columns, Bits Allocated, ...) are missing or invalid.
  DicomImage(this.tags) {
    final pixel = tags[DicomTag.pixelData];
    if (pixel == null) {
      throw DicomImageException(
        tags.hasPixelData
            ? 'Pixel Data was not read: parse with stopBeforePixelData: false'
            : 'The dataset has no Pixel Data (7FE0,0010)',
      );
    }
    _pixel = pixel;
    _rows = _positive(DicomTag.rows, 'Rows');
    _columns = _positive(DicomTag.columns, 'Columns');
    _bitsAllocated = _positive(DicomTag.bitsAllocated, 'Bits Allocated');
    _samples = _intOf(DicomTag.samplesPerPixel) ?? 1;
    if (_samples < 1) {
      throw DicomImageException('Samples per Pixel $_samples is invalid');
    }
    final photometric = _stringOf(DicomTag.photometricInterpretation);
    if (photometric == null || photometric.isEmpty) {
      throw const DicomImageException(
        'Photometric Interpretation (0028,0004) is missing',
      );
    }
    _photometric = photometric.toUpperCase();
    _bitsStored = _intOf(DicomTag.bitsStored) ?? _bitsAllocated;
    if (_bitsStored < 1 || _bitsStored > _bitsAllocated) {
      throw DicomImageException(
        'Bits Stored $_bitsStored does not fit Bits Allocated $_bitsAllocated',
      );
    }
    _highBit = _intOf(DicomTag.highBit) ?? _bitsStored - 1;
    if (_highBit < _bitsStored - 1 || _highBit >= _bitsAllocated) {
      throw DicomImageException(
        'High Bit $_highBit does not match Bits Stored $_bitsStored',
      );
    }
    _isSigned = (_intOf(DicomTag.pixelRepresentation) ?? 0) == 1;
    _planar = _intOf(DicomTag.planarConfiguration) == 1 ? 1 : 0;
    final frames = _intOf(DicomTag.numberOfFrames) ?? 1;
    if (frames < 1) {
      throw DicomImageException('Number of Frames $frames is invalid');
    }
    _frameCount = frames;
  }

  /// Parses [bytes] including Pixel Data and wraps the result.
  ///
  /// Throws [DicomParseException] when the bytes are not a valid dataset (this
  /// includes a Pixel Data element that is cut off) and [DicomImageException]
  /// as [DicomImage.new] does.
  factory DicomImage.parse(List<int> bytes) =>
      DicomImage(DicomTags.parse(bytes, stopBeforePixelData: false));

  /// The parsed dataset.
  final DicomTags tags;

  late final DicomElement _pixel;
  late final int _rows;
  late final int _columns;
  late final int _samples;
  late final int _bitsAllocated;
  late final int _bitsStored;
  late final int _highBit;
  late final bool _isSigned;
  late final String _photometric;
  late final int _planar;
  late final int _frameCount;

  // ---- attribute helpers --------------------------------------------------

  Object? _first(int tag) {
    final values = tags[tag]?.values;
    return values == null || values.isEmpty ? null : values.first;
  }

  int? _intOf(int tag) {
    final v = _first(tag);
    return v is num && v.isFinite ? v.toInt() : null;
  }

  String? _stringOf(int tag) {
    final v = _first(tag);
    return v is String ? v : null;
  }

  int _positive(int tag, String name) {
    final v = _intOf(tag);
    if (v == null) {
      throw DicomImageException(
        '$name ${DicomElement.formatTag(tag)} is missing',
      );
    }
    if (v < 1) throw DicomImageException('$name $v is invalid');
    return v;
  }

  // ---- attributes ---------------------------------------------------------

  /// Rows `(0028,0010)`.
  int get rows => _rows;

  /// Columns `(0028,0011)`.
  int get columns => _columns;

  /// Samples per Pixel `(0028,0002)`: 1 for monochrome, 3 for color.
  int get samplesPerPixel => _samples;

  /// Bits Allocated `(0028,0100)`.
  int get bitsAllocated => _bitsAllocated;

  /// Bits Stored `(0028,0101)`.
  int get bitsStored => _bitsStored;

  /// High Bit `(0028,0102)`.
  int get highBit => _highBit;

  /// Whether stored values are signed (Pixel Representation `(0028,0103)` is
  /// 1).
  bool get isSigned => _isSigned;

  /// Photometric Interpretation `(0028,0004)`, such as `MONOCHROME2`, `RGB`
  /// or `YBR_FULL_422`.
  String get photometricInterpretation => _photometric;

  /// Planar Configuration `(0028,0006)`: 0 interleaved, 1 planar.
  int get planarConfiguration => _planar;

  /// Number of Frames `(0028,0008)`, 1 when absent.
  int get frameCount => _frameCount;

  /// Rescale Slope `(0028,1053)` of frame 0, 1 when absent. Enhanced images
  /// keep it in the functional groups; see [frameInfo].
  double get rescaleSlope => _paramsOf(0).slope;

  /// Rescale Intercept `(0028,1052)` of frame 0, 0 when absent.
  double get rescaleIntercept => _paramsOf(0).intercept;

  /// Rescale Type `(0028,1054)` of frame 0, such as `HU`, or `null`.
  String? get rescaleType => _paramsOf(0).type;

  /// Windows of frame 0 (Window Center/Width with their explanations),
  /// possibly empty. See [windowsOf].
  List<DicomWindow> get windows => windowsOf(0);

  /// VOI LUT Function `(0028,1056)` of frame 0.
  DicomVoiFunction get voiFunction => _paramsOf(0).function;

  /// Windows of frame [index]: from its Frame VOI LUT Sequence in the
  /// Per-Frame Functional Groups, else the Shared Functional Groups, else the
  /// top level of the dataset.
  List<DicomWindow> windowsOf(int index) {
    _checkIndex(index);
    return _paramsOf(index).windows;
  }

  /// [pixelInfo] with the rescale and VOI LUT function of frame [index]
  /// (Pixel Value Transformation and Frame VOI LUT sequences of the
  /// functional groups). The very same [pixelInfo] object when they do not
  /// differ from frame 0.
  DicomPixelInfo frameInfo(int index) {
    _checkIndex(index);
    final base = pixelInfo;
    return _frameInfos.putIfAbsent(index, () {
      final p = _paramsOf(index);
      if (p.slope == base.rescaleSlope &&
          p.intercept == base.rescaleIntercept &&
          p.function == base.voiFunction) {
        return base;
      }
      return base.withRescale(
        slope: p.slope,
        intercept: p.intercept,
        voiFunction: p.function,
      );
    });
  }

  final Map<int, DicomPixelInfo> _frameInfos = {};
  final Map<int, _FrameParams> _params = {};

  _FrameParams _paramsOf(int index) =>
      _params.putIfAbsent(index, () => _readParams(index));

  /// Rescale and VOI attributes of one frame: per-frame functional group
  /// first, then the shared one, then the top level.
  _FrameParams _readParams(int index) {
    final perFrame = tags.sequence(DicomTag.perFrameFunctionalGroupsSequence);
    final shared = tags.sequence(DicomTag.sharedFunctionalGroupsSequence);
    final groups = [
      if (index < perFrame.length) perFrame[index],
      if (shared.isNotEmpty) shared.first,
    ];

    DicomTags? itemOf(DicomTags group, int sequence) {
      final items = group.sequence(sequence);
      return items.isEmpty ? null : items.first;
    }

    var rescale = tags;
    for (final g in groups) {
      final item = itemOf(g, DicomTag.pixelValueTransformationSequence);
      if (item != null &&
          (item.contains(DicomTag.rescaleSlope) ||
              item.contains(DicomTag.rescaleIntercept))) {
        rescale = item;
        break;
      }
    }
    var voi = tags;
    for (final g in groups) {
      final item = itemOf(g, DicomTag.frameVoiLutSequence);
      if (item != null &&
          item.contains(DicomTag.windowCenter) &&
          item.contains(DicomTag.windowWidth)) {
        voi = item;
        break;
      }
    }

    final names = [
      for (final v
          in voi[DicomTag.windowCenterWidthExplanation]?.values ??
              const <Object?>[])
        if (v is String) v,
    ];
    final centers = _numbersOf(voi, DicomTag.windowCenter);
    final widths = _numbersOf(voi, DicomTag.windowWidth);
    final count = math.min(centers.length, widths.length);
    final function = voi[DicomTag.voiLutFunction] != null
        ? _stringIn(voi, DicomTag.voiLutFunction)
        : _stringIn(tags, DicomTag.voiLutFunction);
    return _FrameParams(
      _doubleIn(rescale, DicomTag.rescaleSlope) ?? 1,
      _doubleIn(rescale, DicomTag.rescaleIntercept) ?? 0,
      _stringIn(rescale, DicomTag.rescaleType),
      DicomVoiFunction.parse(function),
      [
        for (var i = 0; i < count; i++)
          DicomWindow(
            centers[i],
            widths[i],
            name: i < names.length && names[i].isNotEmpty ? names[i] : null,
          ),
      ],
    );
  }

  static Object? _firstIn(DicomTags t, int tag) {
    final values = t[tag]?.values;
    return values == null || values.isEmpty ? null : values.first;
  }

  static double? _doubleIn(DicomTags t, int tag) {
    final v = _firstIn(t, tag);
    return v is num && v.isFinite ? v.toDouble() : null;
  }

  static String? _stringIn(DicomTags t, int tag) {
    final v = _firstIn(t, tag);
    return v is String ? v : null;
  }

  static List<double> _numbersOf(DicomTags t, int tag) => [
    for (final v in t[tag]?.values ?? const <Object?>[])
      if (v is num && v.isFinite) v.toDouble(),
  ];

  /// Transfer Syntax UID, Implicit VR Little Endian when absent.
  String get transferSyntaxUid =>
      tags.transferSyntaxUid ?? _implicitLittleEndian;

  /// Pixel encoding from [transferSyntaxUid].
  DicomCompression get compression =>
      DicomCompression.fromTransferSyntax(tags.transferSyntaxUid);

  /// Whether frames are color (RGB, YBR or palette color).
  bool get isColor => !_photometric.startsWith('MONOCHROME');

  /// Whether frames can be decoded: the built-in codecs (uncompressed, RLE
  /// Lossless, JPEG Lossless) or a decoder in [DicomFrameDecoder.registered].
  /// Use [canDecodeWith] to check explicit decoders.
  bool get canDecode => canDecodeWith(null);

  /// Whether frames can be decoded with the built-in codecs or one of
  /// [decoders] (default [DicomFrameDecoder.registered]).
  bool canDecodeWith(List<DicomFrameDecoder>? decoders) =>
      pixelInfo.canDecodeWith(decoders);

  // ---- byte order ---------------------------------------------------------

  /// Whether native 16 and 32 bit words are big endian.
  late final bool _bigEndian = _detectBigEndian();

  bool _detectBigEndian() {
    final syntax = tags.transferSyntaxUid;
    if (syntax != null) return syntax == _explicitBigEndian;
    // A raw dataset: the parser guessed the byte order, so compare the bytes
    // of Rows with the value it decoded.
    final e = tags[DicomTag.rows];
    final v = e?.value;
    if (e == null || v is! int || e.rawBytes.length != 2) return false;
    final little = e.rawBytes[0] | (e.rawBytes[1] << 8);
    return little != v && ((e.rawBytes[0] << 8) | e.rawBytes[1]) == v;
  }

  // ---- pixel info ---------------------------------------------------------

  /// Everything needed to decode a frame, without the dataset: see
  /// [DicomPixelInfo]. Computed once.
  late final DicomPixelInfo pixelInfo = _buildPixelInfo();

  DicomPixelInfo _buildPixelInfo() {
    final padding = _first(DicomTag.pixelPaddingValue);
    final palette = _photometric == 'PALETTE COLOR' ? _readPalette() : null;
    return DicomPixelInfo(
      rows: _rows,
      columns: _columns,
      samplesPerPixel: _samples,
      bitsAllocated: _bitsAllocated,
      bitsStored: _bitsStored,
      highBit: _highBit,
      isSigned: _isSigned,
      photometricInterpretation: _photometric,
      planarConfiguration: _planar,
      rescaleSlope: rescaleSlope,
      rescaleIntercept: rescaleIntercept,
      voiFunction: voiFunction,
      paddingValue: padding is num && padding.isFinite ? padding.toInt() : null,
      transferSyntaxUid: transferSyntaxUid,
      isBigEndian: _bigEndian,
      paletteFirst: palette?.first ?? 0,
      paletteRed: palette?.red,
      paletteGreen: palette?.green,
      paletteBlue: palette?.blue,
    );
  }

  // ---- palette color ------------------------------------------------------

  PaletteLut? _readPalette() {
    final red = _readChannel(
      DicomTag.redPaletteColorLookupTableDescriptor,
      DicomTag.redPaletteColorLookupTableData,
    );
    final green = _readChannel(
      DicomTag.greenPaletteColorLookupTableDescriptor,
      DicomTag.greenPaletteColorLookupTableData,
    );
    final blue = _readChannel(
      DicomTag.bluePaletteColorLookupTableDescriptor,
      DicomTag.bluePaletteColorLookupTableData,
    );
    if (red == null || green == null || blue == null) return null;
    if (red.length != green.length || red.length != blue.length) {
      throw const DicomImageException('Palette lookup tables differ in length');
    }
    final descriptor = tags[DicomTag.redPaletteColorLookupTableDescriptor]!;
    final first = (descriptor.values[1] as num).toInt();
    return PaletteLut(first, red, green, blue);
  }

  /// One palette channel scaled to 8 bits, or `null` when absent.
  Uint8List? _readChannel(int descriptorTag, int dataTag) {
    final descriptor = tags[descriptorTag]?.values;
    final data = tags[dataTag]?.rawBytes;
    if (descriptor == null || data == null || data.isEmpty) return null;
    if (descriptor.length != 3 || descriptor.any((v) => v is! num)) {
      throw const DicomImageException('Palette descriptor is invalid');
    }
    final declared = (descriptor[0] as num).toInt();
    final entries = declared == 0 ? 65536 : declared;
    final bits = (descriptor[2] as num).toInt();
    if (entries < 1 || bits < 1 || bits > 16) {
      throw const DicomImageException('Palette descriptor is invalid');
    }
    final out = Uint8List(entries);
    final endian = _bigEndian ? Endian.big : Endian.little;
    if (bits <= 8 && data.length < entries * 2) {
      // Packed bytes.
      if (data.length < entries) {
        throw const DicomImageException('Palette data is too short');
      }
      out.setRange(0, entries, data);
      return out;
    }
    if (data.length < entries * 2) {
      throw const DicomImageException('Palette data is too short');
    }
    final words = ByteData.sublistView(data);
    var largest = 0;
    for (var i = 0; i < entries; i++) {
      largest = math.max(largest, words.getUint16(i * 2, endian));
    }
    // 8-bit entries in 16-bit words keep the value in the low byte; anything
    // wider is scaled down.
    final scaleDown = bits > 8 || largest > 255;
    for (var i = 0; i < entries; i++) {
      final v = words.getUint16(i * 2, endian);
      out[i] = scaleDown ? v >> 8 : v;
    }
    return out;
  }

  // ---- frames -------------------------------------------------------------

  void _checkIndex(int index) {
    RangeError.checkValueInInterval(index, 0, _frameCount - 1, 'index');
  }

  /// The still-encoded bytes of frame [index]: a slice of native pixel data,
  /// or the joined fragments of an encapsulated frame (a complete JPEG,
  /// JPEG-LS or JPEG 2000 codestream, or an RLE segment set).
  ///
  /// A native frame, or a frame in a single fragment, is a view of the
  /// dataset's bytes, not a copy: copy it with `Uint8List.fromList` before
  /// sending it to another isolate, or the whole file is copied with it. Throws [DicomImageException] when the frame
  /// cannot be located and [RangeError] when [index] is not a frame.
  Uint8List encodedFrame(int index) {
    _checkIndex(index);
    if (compression.isEncapsulated) return _encapsulatedFrame(index);
    final layout = pixelLayout(pixelInfo)..checkSupported();
    final size = layout.frameBytes;
    final start = index * size;
    final raw = _nativeBytes;
    if (start + size > raw.length) {
      throw DicomImageException(
        'Pixel data is truncated: frame $index needs bytes $start to '
        '${start + size}, found ${raw.length}',
      );
    }
    return Uint8List.sublistView(raw, start, start + size);
  }

  /// Native pixel data in byte order of the samples. 8-bit samples in an `OW`
  /// element of a Big Endian dataset arrive with every pair of bytes swapped
  /// (PS3.5 A.3), which is undone here.
  late final Uint8List _nativeBytes = _pixelBytes();

  Uint8List _pixelBytes() {
    final raw = _pixel.rawBytes;
    if (!_bigEndian || _bitsAllocated != 8 || _pixel.vr != 'OW') return raw;
    final out = Uint8List(raw.length);
    for (var i = 0; i + 1 < raw.length; i += 2) {
      out[i] = raw[i + 1];
      out[i + 1] = raw[i];
    }
    if (raw.length.isOdd) out[raw.length - 1] = raw[raw.length - 1];
    return out;
  }

  late final List<_Fragment> _fragments = _readFragments();

  /// Basic Offset Table bytes; read together with [_fragments].
  Uint8List _offsetTable = Uint8List(0);

  List<_Fragment> _readFragments() {
    final raw = _pixel.rawBytes;
    final data = ByteData.sublistView(raw);
    final fragments = <_Fragment>[];
    var p = 0;
    var base = -1;
    while (p < raw.length) {
      if (raw.length - p < 8) {
        throw const DicomImageException(
          'Pixel data fragment header is cut off',
        );
      }
      final tag =
          (data.getUint16(p, Endian.little) << 16) |
          data.getUint16(p + 2, Endian.little);
      final length = data.getUint32(p + 4, Endian.little);
      if (tag != _itemTag) {
        throw const DicomImageException('Pixel data is not encapsulated');
      }
      if (length > raw.length - p - 8) {
        throw const DicomImageException('Pixel data fragment is truncated');
      }
      if (base < 0) {
        _offsetTable = Uint8List.sublistView(raw, p + 8, p + 8 + length);
        base = p + 8 + length;
      } else {
        fragments.add(_Fragment(p - base, p + 8, length));
      }
      p += 8 + length;
    }
    if (base < 0 || fragments.isEmpty) {
      throw const DicomImageException('Pixel data has no fragments');
    }
    return fragments;
  }

  /// Index of the first fragment of every frame, plus the fragment count.
  late final List<int> _frameStarts = _findFrameStarts();

  List<int> _findFrameStarts() {
    final fragments = _fragments; // also fills the offset table
    final frames = _frameCount;

    List<int>? fromOffsets(List<int> offsets) {
      if (offsets.length != frames) return null;
      final byOffset = {
        for (var i = 0; i < fragments.length; i++) fragments[i].itemOffset: i,
      };
      final starts = <int>[];
      for (final o in offsets) {
        final i = byOffset[o];
        if (i == null || (starts.isEmpty ? i != 0 : i <= starts.last)) {
          return null;
        }
        starts.add(i);
      }
      return [...starts, fragments.length];
    }

    final table = _offsetTable; // set by _readFragments above
    if (table.length == frames * 4) {
      final d = ByteData.sublistView(table);
      final starts = fromOffsets([
        for (var i = 0; i < frames; i++) d.getUint32(i * 4, Endian.little),
      ]);
      if (starts != null) return starts;
    }

    final extended = tags[DicomTag.extendedOffsetTable]?.rawBytes;
    if (extended != null && extended.length == frames * 8) {
      final d = ByteData.sublistView(extended);
      final starts = fromOffsets([
        for (var i = 0; i < frames; i++)
          // Two 32-bit reads: exact on the web too.
          d.getUint32(i * 8 + 4, Endian.little) * 4294967296 +
              d.getUint32(i * 8, Endian.little),
      ]);
      if (starts != null) return starts;
    }

    if (fragments.length == frames) {
      return [for (var i = 0; i <= frames; i++) i];
    }
    if (frames == 1) return [0, fragments.length];

    final starts = <int>[0];
    for (var i = 1; i < fragments.length; i++) {
      if (_beginsFrame(fragments[i])) starts.add(i);
    }
    if (starts.length != frames) {
      throw DicomImageException(
        'Cannot split ${fragments.length} fragments into $frames frames '
        '(no usable offset table)',
      );
    }
    return [...starts, fragments.length];
  }

  /// Whether [f] starts with a codestream or frame header.
  bool _beginsFrame(_Fragment f) {
    final raw = _pixel.rawBytes;
    final s = f.start;
    final n = f.length;
    if (n >= 2 && raw[s] == 0xFF && raw[s + 1] == 0xD8) return true; // SOI
    if (n >= 4 &&
        raw[s] == 0xFF &&
        raw[s + 1] == 0x4F &&
        raw[s + 2] == 0xFF &&
        raw[s + 3] == 0x51) {
      return true; // JPEG 2000 codestream: SOC, SIZ
    }
    const jp2 = [0, 0, 0, 0x0C, 0x6A, 0x50, 0x20, 0x20, 0x0D, 0x0A, 0x87, 0x0A];
    if (n >= jp2.length) {
      var same = true;
      for (var i = 0; i < jp2.length && same; i++) {
        same = raw[s + i] == jp2[i];
      }
      if (same) return true; // JP2 signature box
    }
    if (compression == DicomCompression.rle && n >= 64) {
      final d = ByteData.sublistView(raw, s, s + 8);
      return d.getUint32(0, Endian.little) ==
              _samples * (_bitsAllocated ~/ 8) &&
          d.getUint32(4, Endian.little) == 64;
    }
    return false;
  }

  Uint8List _encapsulatedFrame(int index) {
    final starts = _frameStarts;
    final first = starts[index];
    final last = starts[index + 1];
    final raw = _pixel.rawBytes;
    final fragments = _fragments;
    if (last - first == 1) {
      final f = fragments[first];
      return Uint8List.sublistView(raw, f.start, f.start + f.length);
    }
    final out = BytesBuilder(copy: false);
    for (var i = first; i < last; i++) {
      final f = fragments[i];
      out.add(Uint8List.sublistView(raw, f.start, f.start + f.length));
    }
    return out.takeBytes();
  }

  /// Decodes frame [index]. Throws [DicomImageException] when [canDecode] is
  /// false or the data is invalid, and [RangeError] when [index] is not a
  /// frame.
  ///
  /// Color frames are always RGB: `YBR_FULL` and `YBR_FULL_422` are converted
  /// and palette color is looked up. Color samples wider than 8 bits keep their
  /// 8 most significant stored bits.
  ///
  /// Pass [decoders] to use other decoders than
  /// [DicomFrameDecoder.registered] for syntaxes the package does not decode
  /// itself.
  DicomFrame decodeFrame(int index, {List<DicomFrameDecoder>? decoders}) {
    _checkIndex(index);
    final info = frameInfo(index);
    // Without a decoder there is nothing to fetch; decode explains why.
    return info.decode(
      info.canDecodeWith(decoders) ? encodedFrame(index) : Uint8List(0),
      decoders: decoders,
    );
  }

  /// Builds a frame from pixels decoded elsewhere (a platform JPEG 2000 or
  /// JPEG decoder): native layout, little endian, samples interleaved.
  ///
  /// The arguments override the dataset's attributes when the decoder output
  /// differs (for example 8-bit RGB from a lossy JPEG).
  DicomFrame frameFromPixels(
    Uint8List pixels, {
    int? bitsAllocated,
    int? samplesPerPixel,
    bool? isSigned,
    String? photometricInterpretation,
  }) {
    final layout = pixelLayout(
      pixelInfo,
      bitsAllocated: bitsAllocated,
      samples: samplesPerPixel,
      isSigned: isSigned,
      photometric: photometricInterpretation,
      planar: 0,
      bigEndian: false,
    )..checkSupported();
    return layout.build(pixels);
  }

  /// The first window stored in the file, or the frame's
  /// [DicomFrame.autoWindow].
  ///
  /// Pass [index] (default 0) to take the window of another frame of an
  /// enhanced image.
  DicomWindow defaultWindow(DicomFrame frame, {int? index}) {
    final stored = windowsOf(index ?? 0);
    return stored.isNotEmpty ? stored.first : frame.autoWindow;
  }

  /// Decodes frame [index] and renders it to 8-bit RGBA with [window] (or
  /// [defaultWindow]) and [invert].
  Uint8List renderRgba(
    int index, {
    DicomWindow? window,
    bool invert = false,
    List<DicomFrameDecoder>? decoders,
  }) {
    final frame = decodeFrame(index, decoders: decoders);
    return frame.toRgba(
      window: window ?? defaultWindow(frame, index: index),
      invert: invert,
    );
  }
}

/// Rescale and VOI attributes that can differ from frame to frame.
class _FrameParams {
  const _FrameParams(
    this.slope,
    this.intercept,
    this.type,
    this.function,
    this.windows,
  );

  final double slope;
  final double intercept;
  final String? type;
  final DicomVoiFunction function;
  final List<DicomWindow> windows;
}
