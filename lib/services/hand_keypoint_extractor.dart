library;

import 'package:hand_landmarker/hand_landmarker.dart';

/// Mereplikasi extract_keypoints() di collect_data.py.
///
/// PENTING: plugin hand_landmarker mengembalikan koordinat dalam orientasi
/// SENSOR MENTAH (landscape), tidak diputar ke orientasi layar portrait.
/// Dari tes 4 posisi di HP (kamera depan):
///   x_layar = 1 - y_mentah   (kanan layar -> besar)
///   y_layar = 1 - x_mentah   (atas layar  -> kecil)
/// Hasilnya sudah berupa tampilan "cermin" seperti preview, sama dengan
/// data training (cv2.flip di collect_data.py), jadi tidak perlu mirror lagi.
class HandKeypointExtractor {
  static const int landmarksPerHand = 21;
  static const int coordsPerLandmark = 3;
  static const int featuresPerHand = landmarksPerHand * coordsPerLandmark;
  static const int totalFeatures = featuresPerHand * 2;

  /// [imageWidth]/[imageHeight] = ukuran frame dalam orientasi LAYAR
  /// (portrait), dipakai untuk koreksi rasio aspek seperti
  /// apply_aspect_correction() di preprocess.py.
  static List<double> extract(
    List<Hand> hands, {
    required double imageWidth,
    required double imageHeight,
  }) {
    final slotA = List<double>.filled(featuresPerHand, 0.0);
    final slotB = List<double>.filled(featuresPerHand, 0.0);

    if (hands.isEmpty) {
      return [...slotA, ...slotB];
    }

    double screenX(Landmark lm) => 1.0 - lm.y;
    double screenY(Landmark lm) => 1.0 - lm.x;

    final handsWithWristX = hands.map((hand) {
      final wristX = screenX(hand.landmarks[0]);
      final coords = <double>[];
      for (final lm in hand.landmarks) {
        coords.addAll([
          screenX(lm) * imageWidth,
          screenY(lm) * imageHeight,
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