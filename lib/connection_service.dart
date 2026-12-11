import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:connectivity_plus/connectivity_plus.dart';

enum ConnectionStatus { checking, good, weak, offline }

class ConnectionService {
  ConnectionService._();
  static final ConnectionService instance = ConnectionService._();

  final ValueNotifier<ConnectionStatus> status =
      ValueNotifier(ConnectionStatus.checking);

  final Connectivity _connectivity = Connectivity();

  StreamSubscription<List<ConnectivityResult>>? _subscription;
  Timer? _timer;

  bool _started = false;
  bool _checking = false;
  int _failures = 0;

  static const String pingUrl = 'https://ams.gmtractors.net:5933/api/ping';

  // ==================== PUBLIC API ====================

  void start() {
    if (_started) return;
    _started = true;

    _check();

    _subscription = _connectivity.onConnectivityChanged.listen((results) {
      if (results.isEmpty || results.contains(ConnectivityResult.none)) {
        _failures = 0;
        _setStatus(ConnectionStatus.offline);
      } else {
        _check();
      }
    });

    _timer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _check(),
    );
  }

  /// ✅ Dipanggil dari luar (misal HomePage) saat request API berhasil.
  /// Tidak perlu tunggu timer ping — langsung set status.
  void reportSuccess({bool weak = false}) {
    _failures = 0;
    _setStatus(weak ? ConnectionStatus.weak : ConnectionStatus.good);
  }

  /// ✅ Dipanggil dari luar saat request API gagal (timeout/error).
  /// Tidak langsung offline — beri toleransi 1 kali gagal.
  void reportFailure({bool immediateOffline = false}) {
    if (immediateOffline) {
      _failures = 0;
      _setStatus(ConnectionStatus.offline);
      return;
    }
    _handleFailure();
  }

  /// ✅ Paksa cek koneksi sekarang, jangan tunggu timer 1 menit.
  Future<void> refreshNow() async {
    await _check();
  }

  // ==================== INTERNAL ====================

  Future<void> _check() async {
    if (_checking) return;
    _checking = true;

    try {
      final response = await http.get(
        Uri.parse(pingUrl),
        headers: const {'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode >= 200 && response.statusCode < 300) {
        _failures = 0;
        // Ping lambat > 3 detik = weak (opsional)
        // Tapi simple-nya: sukses = good
        _setStatus(ConnectionStatus.good);
      } else {
        _handleFailure();
      }
    } catch (e) {
      debugPrint('[CONNECTION] Ping gagal: $e');
      _handleFailure();
    } finally {
      _checking = false;
    }
  }

  void _handleFailure() {
    _failures++;

    // ✅ Kalau sudah 2x gagal, atau status masih checking → offline
    if (_failures >= 2 || status.value == ConnectionStatus.checking) {
      _setStatus(ConnectionStatus.offline);
    } else {
      // 1x gagal → weak (toleransi)
      _setStatus(ConnectionStatus.weak);
    }
  }

  void _setStatus(ConnectionStatus newStatus) {
    if (status.value == newStatus) return;
    status.value = newStatus;
    debugPrint('[CONNECTION] Status: $newStatus');
  }

  Future<void> dispose() async {
    _timer?.cancel();
    await _subscription?.cancel();
    _timer = null;
    _subscription = null;
    _started = false;
  }
}
