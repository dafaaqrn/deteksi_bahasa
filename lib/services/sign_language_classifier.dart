library;

import 'dart:convert';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter/services.dart' show rootBundle;
import 'package:tflite_flutter/tflite_flutter.dart';

class ClassificationResult {
  final String label;
  final double confidence;
  const ClassificationResult(this.label, this.confidence);

  @override
  String toString() => '$label (${(confidence * 100).toStringAsFixed(1)}%)';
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

  /// Jalankan inferensi mentah, return SEMUA skor (belum di-argmax), supaya
  /// bisa dipakai baik untuk top-1 (classify) maupun top-K (classifyTopK).
  List<double> _runRaw(List<List<double>> normalizedFrames) {
    if (!_isLoaded) {
      throw StateError('Panggil load() dulu sebelum classify().');
    }
    if (normalizedFrames.length != _sequenceLength) {
      throw ArgumentError(
        'Jumlah frame (${normalizedFrames.length}) harus $_sequenceLength',
      );
    }

    final input = [normalizedFrames];
    final output = [List<double>.filled(_classes.length, 0.0)];
    _interpreter.run(input, output);
    return output[0];
  }

  /// normalizedFrames: hasil dari SequenceNormalizer.normalize(), harus
  /// berisi TEPAT _sequenceLength frame, masing-masing _numFeatures angka.
  /// Return prediksi JUARA 1 saja.
  ClassificationResult classify(List<List<double>> normalizedFrames) {
    final scores = _runRaw(normalizedFrames);

    int bestIdx = 0;
    double bestScore = scores[0];
    for (int i = 1; i < scores.length; i++) {
      if (scores[i] > bestScore) {
        bestScore = scores[i];
        bestIdx = i;
      }
    }

    final result = ClassificationResult(_classes[bestIdx], bestScore);

    if (kDebugMode) {
      debugPrint('[SignLanguageClassifier] Top-3: '
          '${classifyTopK(normalizedFrames, k: 3, precomputedScores: scores).join(", ")}');
    }

    return result;
  }

  /// Ambil K prediksi teratas, diurutkan dari confidence tertinggi.
  /// Berguna untuk DIAGNOSIS: kalau jawaban yang benar muncul di top-3
  /// dengan confidence dekat dengan juara 1, berarti modelnya "hampir benar"
  /// (indikasi arah sudah tepat, cuma perlu tuning), bukan salah total.
  List<ClassificationResult> classifyTopK(
    List<List<double>> normalizedFrames, {
    int k = 3,
    List<double>? precomputedScores,
  }) {
    final scores = precomputedScores ?? _runRaw(normalizedFrames);

    final indexed = List<MapEntry<int, double>>.generate(
      scores.length,
      (i) => MapEntry(i, scores[i]),
    )..sort((a, b) => b.value.compareTo(a.value));

    return indexed
        .take(k)
        .map((e) => ClassificationResult(_classes[e.key], e.value))
        .toList();
  }

  void dispose() {
    if (_isLoaded) _interpreter.close();
  }
}