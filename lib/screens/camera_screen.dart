import 'dart:async';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:hand_landmarker/hand_landmarker.dart';
import '../services/detection_log_service.dart';
import '../services/hand_keypoint_extractor.dart';
import '../services/sequence_normalizer.dart';
import '../services/sign_language_classifier.dart';
import '../services/sequence_resampler.dart';
import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;

enum _CaptureState { idle, countdown, recording, processing, result }

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  int _selectedCameraIndex = 0;
  bool _isInitialized = false;
  bool _isSwitchingCamera = false;
  String? _errorMessage;

  HandLandmarkerPlugin? _plugin;
  StreamSubscription<List<Hand>>? _landmarkSubscription;

  final SignLanguageClassifier _classifier = SignLanguageClassifier();
  bool _isModelLoaded = false;

  static const int sequenceLength = 30;
  static const int countdownSeconds = 3;
  static const int recordDurationMs = 1770; // match asumsi training: "30 frame ~ 1 detik"
  // Sama seperti MIN_DETECTION_RATIO di collect_data.py: kalau tangan
  // terdeteksi di kurang dari separuh frame, sequence ditolak (konsisten
  // dengan distribusi data yang dipakai melatih model).
  static const double minDetectionRatio = 0.5;
  static const double minConfidence = 0.6;

  final List<List<double>> _frameBuffer = [];
  int _framesWithHandDetected = 0;
  Timer? _countdownTimer;
  Timer? _resultTimer;
  Timer? _recordingTimer;

  // Resolusi ASLI frame kamera (bukan ukuran widget preview), diisi tiap
  // kali startImageStream menerima frame baru. Dipakai untuk koreksi rasio
  // aspek di HandKeypointExtractor -- lihat catatan di
  // hand_keypoint_extractor.dart soal kenapa ini penting.
  double? _lastImageWidth;
  double? _lastImageHeight;

  final ValueNotifier<int> _handCountNotifier = ValueNotifier(0);
  final ValueNotifier<String> _wristDebugNotifier = ValueNotifier('-');
  final ValueNotifier<_CaptureState> _captureStateNotifier =
      ValueNotifier(_CaptureState.idle);
  final ValueNotifier<int> _bufferProgressNotifier = ValueNotifier(0);
  final ValueNotifier<int> _countdownValueNotifier = ValueNotifier(countdownSeconds);
  final ValueNotifier<ClassificationResult?> _resultNotifier = ValueNotifier(null);
  final ValueNotifier<String?> _captureErrorNotifier = ValueNotifier(null);

  @override
  void initState() {
    super.initState();
    _initCamera();
    _loadModel();
  }

  Future<void> _loadModel() async {
    try {
      await _classifier.load();
      if (!mounted) return;
      setState(() => _isModelLoaded = true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Gagal memuat model deteksi: $e');
    }
  }

  Future<void> _initCamera() async {
    try {
      _cameras = await availableCameras();

      if (_cameras.isEmpty) {
        setState(() {
          _errorMessage = 'Tidak ada kamera yang ditemukan di perangkat ini.';
        });
        return;
      }

      _selectedCameraIndex = _cameras.indexWhere(
        (camera) => camera.lensDirection == CameraLensDirection.front,
      );
      if (_selectedCameraIndex == -1) _selectedCameraIndex = 0;

      await _startCamera(_selectedCameraIndex);
    } catch (e) {
      setState(() {
        _errorMessage = 'Gagal mengakses kamera: $e';
      });
    }
  }

  Future<void> _startCamera(int index) async {
    if (_isSwitchingCamera) return;
    _isSwitchingCamera = true;

    try {
      _resetCapture();
      await _landmarkSubscription?.cancel();
      _landmarkSubscription = null;
      await _controller?.stopImageStream();
      await _controller?.dispose();
      _plugin?.dispose();
      _plugin = null;

      setState(() {
        _controller = null;
        _isInitialized = false;
      });

      _lastImageWidth = null;
      _lastImageHeight = null;

      final newController = CameraController(
        _cameras[index],
        ResolutionPreset.medium,
        enableAudio: false,
      );

      await newController.initialize();

      final newPlugin = HandLandmarkerPlugin.create(
        numHands: 2,
        minHandDetectionConfidence: 0.6,
        delegate: HandLandmarkerDelegate.cpu,
      );

      _landmarkSubscription = newPlugin.landmarkStream.listen(_onLandmarksDetected);

      await newController.startImageStream((image) {
  final rot = newController.description.sensorOrientation;
  final rotated = rot == 90 || rot == 270; // frame diputar ke portrait
  _lastImageWidth = (rotated ? image.height : image.width).toDouble();
  _lastImageHeight = (rotated ? image.width : image.height).toDouble();
  newPlugin.processFrame(image, rot);
});

      if (!mounted) return;
      setState(() {
        _controller = newController;
        _plugin = newPlugin;
        _isInitialized = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Gagal inisialisasi kamera: $e';
      });
    } finally {
      _isSwitchingCamera = false;
    }
  }

  /// Dipanggil tiap frame kamera diproses oleh hand_landmarker, TERLEPAS
  /// dari state capture -- supaya indikator "tangan terdeteksi" di layar
  /// tetap hidup walau sedang idle. Tapi HANYA menambah ke buffer kalau
  /// state == recording.
  void _onLandmarksDetected(List<Hand> hands) {
    _handCountNotifier.value = hands.length;

    if (hands.isNotEmpty) {
  final w = hands.first.landmarks[0];
  _wristDebugNotifier.value =
      'x=${(1 - w.y).toStringAsFixed(2)}  y=${(1 - w.x).toStringAsFixed(2)}';
} else {
  _wristDebugNotifier.value = '-';
}

    if (_captureStateNotifier.value == _CaptureState.recording) {
      debugPrint('[DEBUG TES] Jumlah tangan: ${hands.length}');
    }

    if (_captureStateNotifier.value != _CaptureState.recording) return;

    final imageWidth = _lastImageWidth;
    final imageHeight = _lastImageHeight;
    // Kalau ukuran frame belum sempat terisi (seharusnya tidak terjadi
    // setelah stream jalan, tapi dijaga untuk keamanan), lewati frame ini
    // daripada mengirim koreksi aspek yang salah ke model.
    if (imageWidth == null || imageHeight == null) return;

    final isFrontCamera =
        _controller?.description.lensDirection == CameraLensDirection.front;
    final featureVector = HandKeypointExtractor.extract(
      hands,
      imageWidth: imageWidth,
      imageHeight: imageHeight,
    );
    _frameBuffer.add(featureVector);
    if (hands.isNotEmpty) _framesWithHandDetected++;
    _bufferProgressNotifier.value = _frameBuffer.length;
  }

  void _startDetection() {
    if (!_isInitialized || !_isModelLoaded) return;
    if (_captureStateNotifier.value != _CaptureState.idle) return;

    _captureErrorNotifier.value = null;
    _resultNotifier.value = null;
    _countdownValueNotifier.value = countdownSeconds;
    _captureStateNotifier.value = _CaptureState.countdown;

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final remaining = _countdownValueNotifier.value - 1;
      if (remaining <= 0) {
        timer.cancel();
        _countdownValueNotifier.value = 0;
        _beginRecording();
      } else {
        _countdownValueNotifier.value = remaining;
      }
    });
  }

  DateTime? _recordingStartTime;

  void _beginRecording() {
    _frameBuffer.clear();
    _framesWithHandDetected = 0;
    _bufferProgressNotifier.value = 0;
    _recordingStartTime = DateTime.now();
    _captureStateNotifier.value = _CaptureState.recording;

    _recordingTimer?.cancel();
    _recordingTimer = Timer(const Duration(milliseconds: recordDurationMs), _finishRecording);
  }

  void _finishRecording() {
    if (_captureStateNotifier.value != _CaptureState.recording) return;

    final elapsed = DateTime.now().difference(_recordingStartTime!);
    final rawFrames = List<List<double>>.from(_frameBuffer);
    debugPrint('[Deteksi] Frame mentah tertangkap: ${rawFrames.length} '
        'dalam ${elapsed.inMilliseconds} ms (target $recordDurationMs ms)');

    final rawDetectionRatio =
        rawFrames.isEmpty ? 0.0 : _framesWithHandDetected / rawFrames.length;
    debugPrint('[Deteksi] Rasio deteksi tangan: $_framesWithHandDetected/${rawFrames.length} '
        '(${(rawDetectionRatio * 100).toStringAsFixed(0)}%)');

    _frameBuffer.clear();
    _bufferProgressNotifier.value = 0;
    _captureStateNotifier.value = _CaptureState.processing;

    final sequence = SequenceResampler.resample(rawFrames, sequenceLength);
    _processSequence(sequence, rawDetectionRatio);
  }

  void _cancelDetection() {
    _resetCapture();
  }

  void _resetCapture() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _recordingTimer?.cancel();
    _recordingTimer = null;
    _frameBuffer.clear();
    _framesWithHandDetected = 0;
    _bufferProgressNotifier.value = 0;
    _captureStateNotifier.value = _CaptureState.idle;
  }

    Future<void> _runDebugSampleTest() async {
    try {
      final jsonStr = await rootBundle.loadString('assets/debug/sample_halo.json');
      final raw = json.decode(jsonStr) as List<dynamic>;
      final sequence = raw
          .map<List<double>>((frame) => (frame as List<dynamic>)
              .map((v) => (v as num).toDouble())
              .toList())
          .toList();

      debugPrint('[DEBUG TES] Shape: ${sequence.length} frame x ${sequence[0].length} fitur');

      final topK = _classifier.classifyTopK(sequence, k: 3);
      debugPrint('[DEBUG TES] Harusnya: halo | Top-3: ${topK.join(" | ")}');
    } catch (e) {
      debugPrint('[DEBUG TES] Error: $e');
    }
  }

  Future<void> _processSequence(List<List<double>> sequence, double detectionRatio) async {
    _captureStateNotifier.value = _CaptureState.processing;

    if (detectionRatio < minDetectionRatio) {
      _captureErrorNotifier.value =
          'Tangan kurang terdeteksi (${(detectionRatio * 100).toStringAsFixed(0)}%). '
          'Coba lagi dengan pencahayaan lebih baik atau posisikan tangan lebih jelas.';
      _captureStateNotifier.value = _CaptureState.idle;
      return;
    }

    try {
      final normalized = SequenceNormalizer.normalize(sequence);
      debugPrint('[DEBUG TES] Live normalized (frame 0): ${normalized[0]}');
      debugPrint('[DEBUG TES] Live normalized (frame 15): ${normalized[15]}');
      final topK = _classifier.classifyTopK(normalized, k: 3);
      final result = topK.first;

      debugPrint('[Deteksi] Top-3: ${topK.join(" | ")}');
      if (result.confidence < minConfidence) {
        _captureErrorNotifier.value =
            'Kurang yakin (${result.label} ${(result.confidence * 100).toStringAsFixed(0)}%). '
            'Ulangi gerakan, pastikan seluruh tangan terlihat.';
        _captureStateNotifier.value = _CaptureState.idle;
        return;
      }

      // Fire-and-forget: logDetection() memang dirancang tidak melempar
      // error, supaya kegagalan jaringan tidak mengganggu hasil di layar.
      unawaited(DetectionLogService.instance.logDetection(
        predictedWord: result.label,
        confidence: result.confidence,
      ));

      _resultNotifier.value = result;
      _captureStateNotifier.value = _CaptureState.result;

      _resultTimer?.cancel();
      _resultTimer = Timer(const Duration(seconds: 3), () {
        if (!mounted) return;
        _resultNotifier.value = null;
        _captureStateNotifier.value = _CaptureState.idle;
      });
    } catch (e) {
      _captureErrorNotifier.value = 'Gagal memproses deteksi: $e';
      _captureStateNotifier.value = _CaptureState.idle;
    }
  }

  void _switchCamera() {
    if (_cameras.length < 2 || _isSwitchingCamera) return;
    _selectedCameraIndex = (_selectedCameraIndex + 1) % _cameras.length;
    _startCamera(_selectedCameraIndex);
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _resultTimer?.cancel();
    _landmarkSubscription?.cancel();
    _controller?.stopImageStream();
    _controller?.dispose();
    _plugin?.dispose();
    _classifier.dispose();
    _handCountNotifier.dispose();
    _captureStateNotifier.dispose();
    _bufferProgressNotifier.dispose();
    _countdownValueNotifier.dispose();
    _resultNotifier.dispose();
    _captureErrorNotifier.dispose();
    _wristDebugNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_errorMessage != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Deteksi Bahasa Isyarat')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Text(
              _errorMessage!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.red),
            ),
          ),
        ),
      );
    }

    if (!_isInitialized || _controller == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
            appBar: AppBar(
        title: const Text('Deteksi Bahasa Isyarat'),
        actions: [
          IconButton(
            icon: const Icon(Icons.science),
            onPressed: _runDebugSampleTest,
          ),
          IconButton(
            icon: const Icon(Icons.cameraswitch),
            onPressed: _switchCamera,
          ),
        ],
      ),
      body: Stack(
        children: [
          Center(
            child: AspectRatio(
              aspectRatio: 1 / _controller!.value.aspectRatio,
              child: CameraPreview(_controller!),
            ),
          ),
          Positioned(
            top: 16,
            left: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  ValueListenableBuilder<int>(
                    valueListenable: _handCountNotifier,
                    builder: (context, handCount, _) {
                      return Text(
                        'Tangan terdeteksi: $handCount',
                        style: const TextStyle(color: Colors.white, fontSize: 12),
                      );
                    },
                  ),
                  ValueListenableBuilder<String>(
                    valueListenable: _wristDebugNotifier,
                    builder: (context, text, _) {
                      return Text(
                        'Wrist: $text',
                        style: const TextStyle(
                          color: Colors.yellow,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          // Overlay countdown / recording progress / hasil / error
          Positioned(
            bottom: 120,
            left: 0,
            right: 0,
            child: Center(
              child: ValueListenableBuilder<_CaptureState>(
                valueListenable: _captureStateNotifier,
                builder: (context, state, _) {
                  switch (state) {
                    case _CaptureState.countdown:
                      return ValueListenableBuilder<int>(
                        valueListenable: _countdownValueNotifier,
                        builder: (context, value, _) => _OverlayBadge(
                          text: value > 0 ? '$value' : 'Mulai!',
                          fontSize: 48,
                        ),
                      );
                    case _CaptureState.recording:
                      return ValueListenableBuilder<int>(
                        valueListenable: _bufferProgressNotifier,
                        builder: (context, progress, _) => _OverlayBadge(
                          text: 'Merekam... $progress/$sequenceLength',
                        ),
                      );
                    case _CaptureState.processing:
                      return const _OverlayBadge(text: 'Memproses...');
                    case _CaptureState.result:
                      return ValueListenableBuilder<ClassificationResult?>(
                        valueListenable: _resultNotifier,
                        builder: (context, result, _) {
                          if (result == null) return const SizedBox.shrink();
                          return _OverlayBadge(
                            text: '${result.label} '
                                '(${(result.confidence * 100).toStringAsFixed(0)}%)',
                            color: Colors.green.shade700,
                          );
                        },
                      );
                    case _CaptureState.idle:
                      return ValueListenableBuilder<String?>(
                        valueListenable: _captureErrorNotifier,
                        builder: (context, error, _) {
                          if (error == null) return const SizedBox.shrink();
                          return _OverlayBadge(text: error, color: Colors.red.shade700);
                        },
                      );
                  }
                },
              ),
            ),
          ),
          Positioned(
            bottom: 32,
            left: 0,
            right: 0,
            child: Center(
              child: ValueListenableBuilder<_CaptureState>(
                valueListenable: _captureStateNotifier,
                builder: (context, state, _) {
                  final isIdle = state == _CaptureState.idle;
                  final isBusy = state == _CaptureState.countdown ||
                      state == _CaptureState.recording;

                  if (isBusy) {
                    return ElevatedButton(
                      onPressed: _cancelDetection,
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                      child: const Text('Batal'),
                    );
                  }

                  return ElevatedButton(
                    onPressed: isIdle && _isModelLoaded ? _startDetection : null,
                    child: Text(_isModelLoaded ? 'Mulai Deteksi' : 'Memuat model...'),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OverlayBadge extends StatelessWidget {
  final String text;
  final double fontSize;
  final Color color;

  const _OverlayBadge({
    required this.text,
    this.fontSize = 16,
    this.color = Colors.black87,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Colors.white,
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}