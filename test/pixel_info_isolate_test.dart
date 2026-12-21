@TestOn('vm')
library;

import 'dart:isolate';
import 'dart:typed_data';

import 'package:test/test.dart';

import 'support/builder.dart';
import 'support/images.dart';
import 'support/rle_encoder.dart';

void main() {
  const enc = Enc.explicitLe;

  group('isolates', () {
    final image = encapsulatedImage(
      rleSyntax,
      encapsulatedPixelData([
        rleFrame([
          [10, 20, 30, 40],
        ], 2),
      ], enc),
    );

    test('info and a copied frame make the round trip', () async {
      final info = image.pixelInfo;
      final bytes = Uint8List.fromList(image.encodedFrame(0));
      final values = await Isolate.run(
        () => info.decode(bytes).values!.toList(),
      );
      expect(values, [10, 20, 30, 40]);
    });

    test('a palette image can be sent too', () async {
      final red = [for (var i = 0; i < 4; i++) i * 60];
      final palette = nativeImage(
        [0, 1, 2, 3],
        bitsAllocated: 8,
        photometric: 'PALETTE COLOR',
        vr: 'OB',
        extra: [
          paletteElements(
            enc,
            red: red,
            green: red,
            blue: red,
            first: 0,
            bits: 8,
          ),
        ],
      );
      final info = palette.pixelInfo;
      final bytes = Uint8List.fromList(palette.encodedFrame(0));
      final rgb = await Isolate.run(() => info.decode(bytes).rgb!.toList());
      expect(rgb.sublist(0, 6), [0, 0, 0, 60, 60, 60]);
    });
  });
}
