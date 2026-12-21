import 'dart:math' as math;

import '../dicom_tag.dart';
import '../dicom_tags.dart';

/// Instances of one series, sorted for scrolling through slices.
class DicomSeries {
  /// Creates a series from already sorted [instances].
  const DicomSeries({
    required this.seriesInstanceUid,
    required this.instances,
    this.seriesNumber,
    this.modality,
    this.description,
  });

  /// Series Instance UID `(0020,000E)`, or `null` when the files have none.
  final String? seriesInstanceUid;

  /// Series Number `(0020,0011)`.
  final int? seriesNumber;

  /// Modality `(0008,0060)`.
  final String? modality;

  /// Series Description `(0008,103E)`.
  final String? description;

  /// Instances in display order.
  final List<DicomTags> instances;

  /// Groups [datasets] by Series Instance UID and sorts each series by slice
  /// position along the image normal (Image Position and Orientation), then
  /// Instance Number, then input order. Series are ordered by Series Number,
  /// then input order.
  static List<DicomSeries> group(Iterable<DicomTags> datasets) {
    final order = <String?>[]; // series keys by first appearance
    final byUid = <String?, List<_Entry>>{};
    var index = 0;
    for (final d in datasets) {
      final uid = d.seriesInstanceUid;
      final list = byUid.putIfAbsent(uid, () {
        order.add(uid);
        return [];
      });
      list.add(_Entry(d, index++));
    }

    final built = <_Built>[];
    for (var position = 0; position < order.length; position++) {
      final entries = byUid[order[position]]!;
      _sortSlices(entries);
      final first = entries.first.tags;
      built.add(
        _Built(
          position,
          _intValue(first, DicomTag.seriesNumber),
          DicomSeries(
            seriesInstanceUid: order[position],
            seriesNumber: _intValue(first, DicomTag.seriesNumber),
            modality: first.modality,
            description: _stringValue(first, DicomTag.seriesDescription),
            instances: List.unmodifiable([for (final e in entries) e.tags]),
          ),
        ),
      );
    }
    built.sort((a, b) {
      final an = a.number;
      final bn = b.number;
      if (an != null && bn != null && an != bn) return an.compareTo(bn);
      if ((an == null) != (bn == null)) return an == null ? 1 : -1;
      return a.position.compareTo(b.position);
    });
    return [for (final b in built) b.series];
  }

  /// Sorts by position along the slice normal when every instance has one,
  /// then by Instance Number, then by input order.
  static void _sortSlices(List<_Entry> entries) {
    _Vec? normal;
    for (final e in entries) {
      normal = _normal(e.tags);
      if (normal != null) break;
    }
    if (normal != null) {
      var all = true;
      for (final e in entries) {
        final p = _vector(e.tags, DicomTag.imagePositionPatient, 3);
        if (p == null) {
          all = false;
          break;
        }
        e.distance = normal.dot(_Vec(p[0], p[1], p[2]));
      }
      if (!all) {
        for (final e in entries) {
          e.distance = null;
        }
      }
    }
    for (final e in entries) {
      e.number = _intValue(e.tags, DicomTag.instanceNumber);
    }
    entries.sort((a, b) {
      final ad = a.distance;
      final bd = b.distance;
      if (ad != null && bd != null && ad != bd) return ad.compareTo(bd);
      final an = a.number;
      final bn = b.number;
      if (an != null && bn != null && an != bn) return an.compareTo(bn);
      if ((an == null) != (bn == null)) return an == null ? 1 : -1;
      return a.index.compareTo(b.index);
    });
  }

  /// Slice normal: the cross product of the row and column direction cosines.
  static _Vec? _normal(DicomTags d) {
    final o = _vector(d, DicomTag.imageOrientationPatient, 6);
    if (o == null) return null;
    final row = _Vec(o[0], o[1], o[2]);
    final column = _Vec(o[3], o[4], o[5]);
    final n = row.cross(column);
    return n.length > 1e-6 ? n : null;
  }

  static List<double>? _vector(DicomTags d, int tag, int count) {
    final values = d[tag]?.values;
    if (values == null || values.length != count) return null;
    final out = <double>[];
    for (final v in values) {
      if (v is! num || !v.isFinite) return null;
      out.add(v.toDouble());
    }
    return out;
  }

  static int? _intValue(DicomTags d, int tag) {
    final values = d[tag]?.values;
    if (values == null || values.isEmpty) return null;
    final v = values.first;
    return v is num && v.isFinite ? v.toInt() : null;
  }

  static String? _stringValue(DicomTags d, int tag) {
    final values = d[tag]?.values;
    if (values == null || values.isEmpty) return null;
    final v = values.first;
    return v is String ? v : null;
  }
}

class _Entry {
  _Entry(this.tags, this.index);

  final DicomTags tags;
  final int index;
  double? distance;
  int? number;
}

class _Built {
  const _Built(this.position, this.number, this.series);

  final int position;
  final int? number;
  final DicomSeries series;
}

class _Vec {
  const _Vec(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;

  double dot(_Vec o) => x * o.x + y * o.y + z * o.z;

  _Vec cross(_Vec o) =>
      _Vec(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);

  double get length => math.sqrt(x * x + y * y + z * z);
}
