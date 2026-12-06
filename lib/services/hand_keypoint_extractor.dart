/// Mereplikasi persis extract_keypoints() di collect_data.py (Python).
/// Tangan diurutkan berdasarkan posisi X wrist (landmark index 0), BUKAN
/// handedness -- karena package hand_landmarker Flutter tidak menyediakan
/// info kiri/kanan, dan model dilatih dengan asumsi ini.
library;

import 'package:hand_landmarker/hand_landmarker.dart';

class HandKeypointExtractor {
  static const int landmarksPerHand = 21;
  static const int coordsPerLandmark = 3; // x, y, z
  static const int featuresPerHand = landmarksPerHand * coordsPerLandmark; // 63
  static const int totalFeatures = featuresPerHand * 2; // 126

  /// Ubah hasil deteksi 1 frame (List<Hand>, bisa 0/1/2 tangan) jadi vector
  /// 126 angka: slot pertama (index 0-62) = tangan dengan wrist X terkecil
  /// (paling kiri di layar), slot kedua (63-125) = wrist X terbesar.
  /// Tangan yang tidak ada diisi nol -- SAMA PERSIS seperti versi Python.
  static List<double> extract(List<Hand> hands) {
    final slotA = List<double>.filled(featuresPerHand, 0.0);
    final slotB = List<double>.filled(featuresPerHand, 0.0);

    if (hands.isEmpty) {
      return [...slotA, ...slotB];
    }

    // Pasangkan tiap Hand dengan wrist-X-nya, lalu urutkan kiri -> kanan.
    final handsWithWristX = hands.map((hand) {
      final wristX = hand.landmarks[0].x; // landmark 0 = wrist
      final coords = <double>[];
      for (final lm in hand.landmarks) {
        coords.addAll([lm.x, lm.y, lm.z]);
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