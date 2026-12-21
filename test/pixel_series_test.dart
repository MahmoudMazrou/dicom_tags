import 'package:dicom_tags/dicom_tags.dart';
import 'package:test/test.dart';

import 'support/builder.dart';

const _enc = Enc.explicitLe;

/// A dataset with the attributes the series grouping looks at.
DicomTags slice({
  String? uid = '1.2.3',
  int? series,
  int? instance,
  String? position,
  String? orientation = '1\\0\\0\\0\\1\\0',
  String? modality,
  String? description,
  String? sop,
}) =>
    DicomTags.parse(
      part10(
        '1.2.840.10008.1.2.1',
        concat([
          if (sop != null) strEl(0x00080018, 'UI', sop, _enc),
          if (modality != null) strEl(0x00080060, 'CS', modality, _enc),
          if (description != null) strEl(0x0008103E, 'LO', description, _enc),
          if (uid != null) strEl(0x0020000E, 'UI', uid, _enc),
          if (series != null) strEl(0x00200011, 'IS', '$series', _enc),
          if (instance != null) strEl(0x00200013, 'IS', '$instance', _enc),
          if (position != null) strEl(0x00200032, 'DS', position, _enc),
          if (orientation != null) strEl(0x00200037, 'DS', orientation, _enc),
        ]),
      ),
    );

List<String?> sops(DicomSeries s) => [
      for (final d in s.instances) d.sopInstanceUid,
    ];

void main() {
  group('DicomSeries.group', () {
    test('no datasets, no series', () {
      expect(DicomSeries.group(const []), isEmpty);
    });

    test('groups by Series Instance UID', () {
      final all = DicomSeries.group([
        slice(uid: 'A', sop: 'a1', instance: 1),
        slice(uid: 'B', sop: 'b1', instance: 1),
        slice(uid: 'A', sop: 'a2', instance: 2),
      ]);
      expect(all.length, 2);
      expect(all[0].seriesInstanceUid, 'A');
      expect(sops(all[0]), ['a1', 'a2']);
      expect(all[1].seriesInstanceUid, 'B');
      expect(sops(all[1]), ['b1']);
    });

    test('sorts axial slices by position along the normal', () {
      // Row (1,0,0) x column (0,1,0) = (0,0,1): the z coordinate counts.
      final series = DicomSeries.group([
        slice(sop: 'z30', position: '0\\0\\30', instance: 1),
        slice(sop: 'z10', position: '0\\0\\10', instance: 3),
        slice(sop: 'z20', position: '5\\5\\20', instance: 2),
        slice(sop: 'z-5', position: '0\\0\\-5', instance: 4),
      ]).single;
      expect(sops(series), ['z-5', 'z10', 'z20', 'z30']);
    });

    test('sorts along an oblique normal', () {
      // Row (0,1,0) x column (0,0,-1) = (-1,0,0): the position counts as -x.
      final series = DicomSeries.group([
        for (final x in [10, 30, 20, 0])
          slice(
            sop: 'x$x',
            orientation: '0\\1\\0\\0\\0\\-1',
            position: '$x\\100\\-100',
          ),
      ]).single;
      expect(sops(series), ['x30', 'x20', 'x10', 'x0']);
    });

    test('uses a normal that is not along an axis', () {
      // Row (1,0,0), column (0,0.6,0.8): normal (0,-0.8,0.6).
      final series = DicomSeries.group([
        slice(
          sop: 'b',
          orientation: '1\\0\\0\\0\\0.6\\0.8',
          position: '0\\0\\10', // 6
        ),
        slice(
          sop: 'a',
          orientation: '1\\0\\0\\0\\0.6\\0.8',
          position: '0\\5\\0', // -4
        ),
        slice(
          sop: 'c',
          orientation: '1\\0\\0\\0\\0.6\\0.8',
          position: '9\\-10\\10', // 14
        ),
      ]).single;
      expect(sops(series), ['a', 'b', 'c']);
    });

    test('equal positions fall back to Instance Number', () {
      final series = DicomSeries.group([
        slice(sop: 'third', position: '0\\0\\5', instance: 3),
        slice(sop: 'first', position: '0\\0\\5', instance: 1),
        slice(sop: 'second', position: '0\\0\\5', instance: 2),
      ]).single;
      expect(sops(series), ['first', 'second', 'third']);
    });

    test('no positions: Instance Number decides', () {
      final series = DicomSeries.group([
        slice(sop: 'c', instance: 12, orientation: null),
        slice(sop: 'a', instance: 2, orientation: null),
        slice(sop: 'b', instance: 10, orientation: null),
      ]).single;
      expect(sops(series), ['a', 'b', 'c']);
    });

    test('positions without orientation are not used', () {
      final series = DicomSeries.group([
        slice(sop: 'b', instance: 2, position: '0\\0\\1', orientation: null),
        slice(sop: 'a', instance: 1, position: '0\\0\\9', orientation: null),
      ]).single;
      expect(sops(series), ['a', 'b']);
    });

    test('if one slice has no position, Instance Number is used for all', () {
      final series = DicomSeries.group([
        slice(sop: 'b', instance: 2, position: '0\\0\\1'),
        slice(sop: 'a', instance: 1),
        slice(sop: 'c', instance: 3, position: '0\\0\\-5'),
      ]).single;
      expect(sops(series), ['a', 'b', 'c']);
    });

    test('no positions and no numbers: input order', () {
      final series = DicomSeries.group([
        slice(sop: 'x', orientation: null),
        slice(sop: 'y', orientation: null),
        slice(sop: 'z', orientation: null),
      ]).single;
      expect(sops(series), ['x', 'y', 'z']);
    });

    test('numbered slices come before unnumbered ones', () {
      final series = DicomSeries.group([
        slice(sop: 'u1', orientation: null),
        slice(sop: 'n2', instance: 2, orientation: null),
        slice(sop: 'u2', orientation: null),
        slice(sop: 'n1', instance: 1, orientation: null),
      ]).single;
      expect(sops(series), ['n1', 'n2', 'u1', 'u2']);
    });

    test('equal positions and numbers keep the input order', () {
      final series = DicomSeries.group([
        for (var i = 0; i < 20; i++)
          slice(sop: 's$i', instance: 1, position: '0\\0\\1'),
      ]).single;
      expect(sops(series), [for (var i = 0; i < 20; i++) 's$i']);
    });

    test('series are ordered by Series Number, then input order', () {
      final all = DicomSeries.group([
        slice(uid: 'C', series: 3),
        slice(uid: 'N1'),
        slice(uid: 'A', series: 1),
        slice(uid: 'N2'),
        slice(uid: 'B', series: 2),
        slice(uid: 'A', series: 1),
        slice(uid: 'D', series: 2),
      ]);
      expect([
        for (final s in all) s.seriesInstanceUid
      ], [
        'A', 'B', 'D', 'C', 'N1', 'N2', //
      ]);
      expect(all.first.instances.length, 2);
    });

    test('series without a UID are grouped together', () {
      final all = DicomSeries.group([
        slice(uid: null, instance: 2, sop: 'b', orientation: null),
        slice(uid: 'A', sop: 'a'),
        slice(uid: null, instance: 1, sop: 'c', orientation: null),
      ]);
      expect(all.length, 2);
      final unnamed = all.firstWhere((s) => s.seriesInstanceUid == null);
      expect(sops(unnamed), ['c', 'b']);
    });

    test('series details come from the first instance', () {
      final s = DicomSeries.group([
        slice(
          series: 7,
          modality: 'CT',
          description: 'Chest',
          position: '0\\0\\2',
        ),
        slice(
          series: 7,
          modality: 'CT',
          description: 'Chest',
          position: '0\\0\\1',
        ),
      ]).single;
      expect(s.seriesNumber, 7);
      expect(s.modality, 'CT');
      expect(s.description, 'Chest');
      expect(s.seriesInstanceUid, '1.2.3');
    });

    test('details are null when the files have none', () {
      final s = DicomSeries.group([slice()]).single;
      expect(s.seriesNumber, isNull);
      expect(s.modality, isNull);
      expect(s.description, isNull);
    });

    test('degenerate orientation (parallel direction cosines) is ignored', () {
      final series = DicomSeries.group([
        slice(
          sop: 'b',
          instance: 2,
          orientation: '1\\0\\0\\1\\0\\0',
          position: '0\\0\\1',
        ),
        slice(
          sop: 'a',
          instance: 1,
          orientation: '1\\0\\0\\1\\0\\0',
          position: '0\\0\\9',
        ),
      ]).single;
      expect(sops(series), ['a', 'b']);
    });

    test('a large series sorts quickly', () {
      final input = [
        for (var i = 0; i < 400; i++)
          slice(sop: 'i$i', position: '0\\0\\${(i * 7919) % 400}'),
      ];
      final series = DicomSeries.group(input).single;
      expect(series.instances.length, 400);
      final z = [
        for (final d in series.instances)
          (d[DicomTag.imagePositionPatient]!.value as List)[2] as double,
      ];
      expect(z, [...z]..sort());
    });

    test('the instance list cannot be changed', () {
      final s = DicomSeries.group([slice()]).single;
      expect(() => s.instances.clear(), throwsUnsupportedError);
    });
  });
}
