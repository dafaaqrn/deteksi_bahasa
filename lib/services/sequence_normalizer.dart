/// Mereplikasi persis normalize_sequence_frames() di preprocess.py.
/// KRUSIAL: anchor (titik pusat) + skala dihitung SEKALI dari frame valid
/// PERTAMA di sequence, lalu dipakai ke SEMUA 30 frame -- bukan dihitung
/// ulang per frame. Kalau ini salah (dihitung ulang tiap frame), trajectory
/// gerakan tangan akan hilang dan model akan salah terus-menerus walau
/// akurasi di Python tinggi (lihat catatan bug normalisasi per-frame).
library;

import 'dart:math' as math;
import 'hand_keypoint_extractor.dart';

class Point3 {
  final double x, y, z;
  const Point3(this.x, this.y, this.z);

  Point3 operator -(Point3 other) => Point3(x - other.x, y - other.y, z - other.z);
  double get norm => math.sqrt(x * x + y * y + z * z);
}

class _AnchorScale {
  final Point3 anchor;
  final double scale;
  const _AnchorScale(this.anchor, this.scale);
}

class SequenceNormalizer {
  static const int perHand = HandKeypointExtractor.featuresPerHand; // 63

  /// Cek apakah slot tangan (63 angka) semuanya nol (= tangan tidak terdeteksi).
  static bool _isHandPresent(List<double> frame, int handIndex) {
    final start = handIndex * perHand;
    for (int i = start; i < start + perHand; i++) {
      if (frame[i] != 0.0) return true;
    }
    return false;
  }

  static List<Point3> _landmarksOf(List<double> frame, int handIndex) {
    final start = handIndex * perHand;
    final points = <Point3>[];
    for (int i = 0; i < HandKeypointExtractor.landmarksPerHand; i++) {
      final base = start + i * 3;
      points.add(Point3(frame[base], frame[base + 1], frame[base + 2]));
    }
    return points;
  }

  /// Hitung anchor (rata-rata wrist dari tangan yg terdeteksi) + skala
  /// (jarak terjauh dari anchor ke landmark manapun) dari SATU frame.
  /// Return null kalau tidak ada tangan terdeteksi sama sekali di frame ini.
  static _AnchorScale? _computeAnchorScale(List<double> frame) {
    final present = [0, 1].where((i) => _isHandPresent(frame, i)).toList();
    if (present.isEmpty) return null;

    final wrists = present.map((i) => _landmarksOf(frame, i)[0]).toList();
    final anchor = Point3(
      wrists.map((p) => p.x).reduce((a, b) => a + b) / wrists.length,
      wrists.map((p) => p.y).reduce((a, b) => a + b) / wrists.length,
      wrists.map((p) => p.z).reduce((a, b) => a + b) / wrists.length,
    );

    double maxDist = 0.0;
    for (final handIdx in present) {
      for (final p in _landmarksOf(frame, handIdx)) {
        final d = (p - anchor).norm;
        if (d > maxDist) maxDist = d;
      }
    }
    final scale = maxDist < 1e-6 ? 1.0 : maxDist;

    return _AnchorScale(anchor, scale);
  }

  /// Normalisasi SATU SEQUENCE (list of 30 frame, masing-masing 126 angka).
  /// Anchor+skala dari frame valid pertama dipakai ke SEMUA frame.
  static List<List<double>> normalize(List<List<double>> frames) {
    _AnchorScale? anchorScale;
    for (final frame in frames) {
      final result = _computeAnchorScale(frame);
      if (result != null) {
        anchorScale = result;
        break;
      }
    }

    if (anchorScale == null) {
      return frames; // tidak ada tangan terdeteksi sama sekali di seluruh sequence
    }

    final anchor = anchorScale.anchor;
    final scale = anchorScale.scale;

    return frames.map((frame) {
      final result = List<double>.from(frame);
      for (final handIdx in [0, 1]) {
        if (!_isHandPresent(frame, handIdx)) continue;
        final start = handIdx * perHand;
        for (int i = 0; i < HandKeypointExtractor.landmarksPerHand; i++) {
          final base = start + i * 3;
          result[base] = (frame[base] - anchor.x) / scale;
          result[base + 1] = (frame[base + 1] - anchor.y) / scale;
          result[base + 2] = (frame[base + 2] - anchor.z) / scale;
        }
      }
      return result;
    }).toList();
  }
}