library;

import 'package:hand_landmarker/hand_landmarker.dart';

class HandKeypointExtractor {
  static const int landmarksPerHand = 21;
  static const int coordsPerLandmark = 3;
  static const int featuresPerHand = landmarksPerHand * coordsPerLandmark;
  static const int totalFeatures = featuresPerHand * 2;

  /// [imageWidth] dan [imageHeight] HARUS resolusi asli frame kamera yang
  /// menghasilkan [hands] ini (bukan ukuran layar/preview widget) --
  /// dipakai untuk koreksi rasio aspek, mereplikasi persis
  /// apply_aspect_correction() di preprocess.py sisi Python. Training
  /// pakai webcam 640x480 (4:3) secara tetap; di sini kita pakai resolusi
  /// ASLI kamera HP (bisa beda-beda per device/preset), karena skala
  /// absolut akan hilang lagi di SequenceNormalizer -- yang perlu dikoreksi
  /// cuma rasio x:y relatif dalam frame itu sendiri.
  static List<double> extract(
    List<Hand> hands, {
    required bool mirrorX,
    required double imageWidth,
    required double imageHeight,
  }) {
    final slotA = List<double>.filled(featuresPerHand, 0.0);
    final slotB = List<double>.filled(featuresPerHand, 0.0);

    if (hands.isEmpty) {
      return [...slotA, ...slotB];
    }

    double mirror(double x) => mirrorX ? (1.0 - x) : x;

    final handsWithWristX = hands.map((hand) {
      final wristX = mirror(hand.landmarks[0].x);
      final coords = <double>[];
      for (final lm in hand.landmarks) {
        // Koreksi aspek: kalikan x dengan lebar, y dengan tinggi frame asli
        // SEBELUM apa pun lagi -- persis urutan di preprocess.py.
        coords.addAll([
          mirror(lm.x) * imageWidth,
          lm.y * imageHeight,
          lm.z,
        ]);
      }
      return (wristX: wristX, coords: coords);
    }).toList()
      ..sort((a, b) => a.wristX.compareTo(b.wristX));

    if (handsWithWristX.isNotEmpty) {
      for (int i = 0; i < featuresPerHand; i++) {
        slotA[i] = handsWithWristX[0].coords[i];
      }
    }
    if (handsWithWristX.length >= 2) {
      for (int i = 0; i < featuresPerHand; i++) {
        slotB[i] = handsWithWristX[1].coords[i];
      }
    }

    return [...slotA, ...slotB];
  }
}