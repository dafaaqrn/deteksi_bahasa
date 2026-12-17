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