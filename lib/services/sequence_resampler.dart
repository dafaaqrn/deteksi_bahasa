library;

/// Ubah sejumlah frame mentah (berapa pun) jadi TEPAT targetLength frame
/// dengan NEAREST-NEIGHBOR (ambil frame asli terdekat), BUKAN interpolasi.
/// Interpolasi linear antara frame "ada tangan" dan frame "kosong (0)"
/// menghasilkan tangan palsu yang koordinatnya terskala, sehingga merusak
/// anchor/scale di SequenceNormalizer.
class SequenceResampler {
  static List<List<double>> resample(List<List<double>> rawFrames, int targetLength) {
    final n = rawFrames.length;
    if (n == 0) {
      return List.generate(targetLength, (_) => List<double>.filled(126, 0.0));
    }
    if (n == 1 || targetLength == 1) {
      return List.generate(targetLength, (_) => List<double>.from(rawFrames[0]));
    }
    return List.generate(targetLength, (i) {
      final idx = (i * (n - 1) / (targetLength - 1)).round().clamp(0, n - 1);
      return List<double>.from(rawFrames[idx]);
    });
  }
}