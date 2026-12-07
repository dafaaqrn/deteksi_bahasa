/// Mengubah rekaman mentah (sejumlah frame APA SAJA, tergantung device) jadi
/// TEPAT 30 timestep lewat interpolasi linear per fitur.
///
/// KENAPA INI PERLU: throughput deteksi landmark di HP nggak stabil dan bisa
/// JAUH lebih lambat dari asumsi training (30 frame @ "1 detik" di
/// collect_data.py). Kalau kita tetap menunggu PERSIS 30 frame mentah,
/// device lambat bisa makan >2.5 detik buat itu -- jauh melebihi durasi
/// gestur asli (~1 detik), sehingga sequence didominasi kondisi DIAM
/// setelah gestur selesai, bukan gerakan gestur itu sendiri. Solusinya:
/// rekam dalam JENDELA WAKTU TETAP (match training), lalu resample linear
/// ke 30 titik waktu merata -- berapa pun jumlah frame mentah yang berhasil
/// ditangkap device dalam waktu itu.
library;

class SequenceResampler {
  static List<List<double>> resample(List<List<double>> rawFrames, int targetLength) {
    final n = rawFrames.length;

    if (n == targetLength) return rawFrames;

    if (n == 0) {
      // Tidak ada frame sama sekali (misal kamera gagal total selama window).
      return List.generate(targetLength, (_) => List<double>.filled(126, 0.0));
    }

    if (n == 1) {
      return List.generate(targetLength, (_) => List<double>.from(rawFrames[0]));
    }

    final numFeatures = rawFrames[0].length;
    final result = <List<double>>[];

    for (int i = 0; i < targetLength; i++) {
      // Posisi waktu i (0..targetLength-1) dipetakan ke posisi di rawFrames (0..n-1)
      final t = i * (n - 1) / (targetLength - 1);
      final idxLow = t.floor();
      final idxHigh = t.ceil().clamp(0, n - 1);
      final frac = t - idxLow;

      final frame = List<double>.filled(numFeatures, 0.0);
      for (int f = 0; f < numFeatures; f++) {
        final a = rawFrames[idxLow][f];
        final b = rawFrames[idxHigh][f];
        frame[f] = a + (b - a) * frac; // interpolasi linear
      }
      result.add(frame);
    }

    return result;
  }
}