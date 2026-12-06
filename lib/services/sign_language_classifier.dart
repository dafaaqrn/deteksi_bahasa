library;

import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'package:tflite_flutter/tflite_flutter.dart';

class ClassificationResult {
  final String label;
  final double confidence;
  const ClassificationResult(this.label, this.confidence);
}

class SignLanguageClassifier {
  late final Interpreter _interpreter;
  late final List<String> _classes;
  late final int _sequenceLength;
  late final int _numFeatures;
  bool _isLoaded = false;

  /// Path aset HARUS sama dengan yang didaftarkan di pubspec.yaml.
  Future<void> load({
    String modelPath = 'assets/models/model.tflite',
    String labelsPath = 'assets/models/labels.json',
  }) async {
    _interpreter = await Interpreter.fromAsset(modelPath);

    final labelsRaw = await rootBundle.loadString(labelsPath);
    final labelsJson = json.decode(labelsRaw) as Map<String, dynamic>;
    _classes = List<String>.from(labelsJson['classes'] as List);
    _sequenceLength = labelsJson['sequence_length'] as int;
    _numFeatures = labelsJson['num_features'] as int;

    final mode = labelsJson['normalize_mode'];
    assert(
      mode == 'sequence',
      'labels.json punya normalize_mode="$mode" -- kode Flutter ini ditulis '
      'untuk mode "sequence". Kalau model dilatih ulang dengan mode lain, '
      'SequenceNormalizer juga harus diubah supaya cocok.',
    );

    _isLoaded = true;
  }

  /// normalizedFrames: hasil dari SequenceNormalizer.normalize(), harus
  /// berisi TEPAT _sequenceLength frame, masing-masing _numFeatures angka.
  ClassificationResult classify(List<List<double>> normalizedFrames) {
    if (!_isLoaded) {
      throw StateError('Panggil load() dulu sebelum classify().');
    }
    if (normalizedFrames.length != _sequenceLength) {
      throw ArgumentError(
        'Jumlah frame (${normalizedFrames.length}) harus $_sequenceLength',
      );
    }

    // Input shape: [1, sequenceLength, numFeatures]
    final input = [normalizedFrames];
    // Output shape: [1, numClasses]
    final output = [List<double>.filled(_classes.length, 0.0)];

    _interpreter.run(input, output);

    final scores = output[0];
    int bestIdx = 0;
    double bestScore = scores[0];
    for (int i = 1; i < scores.length; i++) {
      if (scores[i] > bestScore) {
        bestScore = scores[i];
        bestIdx = i;
      }
    }

    return ClassificationResult(_classes[bestIdx], bestScore);
  }

  void dispose() {
    if (_isLoaded) _interpreter.close();
  }
}