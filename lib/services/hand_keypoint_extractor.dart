/// Mereplikasi persis extract_keypoints() di collect_data.py (Python).
/// Tangan diurutkan berdasarkan posisi X wrist (landmark index 0), BUKAN
/// handedness -- karena package hand_landmarker Flutter tidak menyediakan
/// info kiri/kanan, dan model dilatih dengan asumsi ini.
///
/// PENTING -- mirrorX: collect_data.py memanggil cv2.flip(frame, 1) SEBELUM
/// landmark diekstrak, jadi seluruh data training merepresentasikan
/// pandangan "cermin" (mirror), bukan gambar mentah sensor kamera. Package
/// hand_landmarker Flutter memproses CameraImage MENTAH (tidak di-mirror),
/// jadi untuk kamera depan, koordinat X setiap landmark HARUS di-flip
/// (1.0 - x) supaya orientasinya cocok dengan yang dipelajari model.
/// Tanpa ini, gerakan kanan-kiri akan terbaca terbalik oleh model.
library;

import 'package:hand_landmarker/hand_landmarker.dart';

class HandKeypointExtractor {
  static const int landmarksPerHand = 21;
  static const int coordsPerLandmark = 3; // x, y, z
  static const int featuresPerHand = landmarksPerHand * coordsPerLandmark; // 63
  static const int totalFeatures = featuresPerHand * 2; // 126

  /// [mirrorX] harus true kalau sumber gambar adalah kamera depan (selfie),
  /// SAMA seperti kondisi training (webcam laptop + cv2.flip). Set false
  /// kalau pakai kamera belakang (meski catatan: model tidak pernah dilatih
  /// dengan kondisi kamera belakang sama sekali, jadi akurasinya tidak
  /// terjamin di kondisi itu).
  static List<double> extract(List<Hand> hands, {required bool mirrorX}) {
    final slotA = List<double>.filled(featuresPerHand, 0.0);
    final slotB = List<double>.filled(featuresPerHand, 0.0);

    if (hands.isEmpty) {
      return [...slotA, ...slotB];
    }

    double mirror(double x) => mirrorX ? (1.0 - x) : x;

    final handsWithWristX = hands.map((hand) {
      final wristX = mirror(hand.landmarks[0].x); // landmark 0 = wrist
      final coords = <double>[];
      for (final lm in hand.landmarks) {
        coords.addAll([mirror(lm.x), lm.y, lm.z]);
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