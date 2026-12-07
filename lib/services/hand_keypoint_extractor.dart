library;

import 'package:hand_landmarker/hand_landmarker.dart';

class HandKeypointExtractor {
  static const int landmarksPerHand = 21;
  static const int coordsPerLandmark = 3;
  static const int featuresPerHand = landmarksPerHand * coordsPerLandmark;
  static const int totalFeatures = featuresPerHand * 2;

  static List<double> extract(List<Hand> hands, {required bool mirrorX}) {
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