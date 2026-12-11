import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'camera_page.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'checklocation.dart';
import 'attendance_log_screen.dart';
import 'profile_page.dart';
import 'lembur.dart';
import 'att_announcement.dart';
import 'att_approval.dart';
import 'timeoff.dart';
import 'package:flutter/cupertino.dart';
import 'Offline/offline_att.dart';
import 'subordinates.dart';

// CEK KONEKSI DAN CACHE DATA
import 'connection_service.dart';
import 'offline/home_cache_service.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  // ==================== STATE ====================
  DateTime _currentTime = DateTime.now();
  String userName = "";
  String userId = "";
  String empId = "";
  String userAccount = "";
  String jobPosition = "";
  String department = "";

  int _selectedNavIndex = 0;
  Map<String, dynamic>? attendanceData;
  Map<String, dynamic>? shiftData;
  DateTime? _lastCacheAt;

  // ==================== OFFLINE QUEUE ====================
  int _pendingCount = 0;

  // ==================== AUTO-SYNC GUARD ====================
  bool _isAutoSyncing = false;
  ConnectionStatus? _lastConnectionStatus;

  // ==================== COLORS (LUXURY: PUTIH • BIRU • GOLD) ====================
  static const Color kPrimary = Color(0xFF1F5FBF); // royal blue
  static const Color kSecondary = Color(0xFF0A2351); // deep navy
  // ignore: unused_field
  static const Color kTextBlue = Color(0xFF1A365D);
  static const Color kBackground = Color(0xFFF7F9FD);
  static const Color kDarkText = Color(0xFF0F1D3A);
  static const Color kMutedText = Color(0xFF7683A0);

  // Gold palette
  static const Color kGold = Color(0xFFC9A24B);
  static const Color kGoldLight = Color(0xFFF1DDA3);
  static const Color kGoldDark = Color(0xFF9B7A2A);
  static const Color kGoldSoft = Color(0xFFFBF5E4);

  static const LinearGradient kGoldGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [kGoldDark, kGold, kGoldLight, kGold],
  );

  static const Color kConnGood = Color(0xFF2E9E6B);
  static const Color kConnWeak = Color(0xFFD9A441);
  static const Color kConnOffline = Color(0xFFE5484D);

  // ==================== LIFECYCLE ====================
  @override
  void initState() {
    super.initState();
    _bootstrap();
    _refreshPendingCount();
    _updateTime();

    ConnectionService.instance.status.addListener(_onConnectionChanged);
    _lastConnectionStatus = ConnectionService.instance.status.value;

    // ✅ Paksa cek ping sekarang, jangan tunggu timer 1 menit
    ConnectionService.instance.refreshNow();
  }

  @override
  void dispose() {
    ConnectionService.instance.status.removeListener(_onConnectionChanged);
    super.dispose();
  }

  /// Urutan bootstrap:
  /// 1. Tampilkan cache lokal dulu (instan, walau offline)
  /// 2. Baru fetch dari network kalau online
  Future<void> _bootstrap() async {
    await _loadUserDataFromCache();
    _loadHomeDataFromCache();
    // Fetch network (tidak blocking UI).
    _refreshFromNetwork();
  }

  // ==================== CONNECTION LISTENER ====================
  void _onConnectionChanged() {
    if (!mounted) return;

    final current = ConnectionService.instance.status.value;
    final previous = _lastConnectionStatus;
    _lastConnectionStatus = current;

    // Auto-sync HANYA ketika transisi dari non-good → good.
    // Tidak setState di sini — UI sudah di-handle ValueListenableBuilder.
    if (current == ConnectionStatus.good && previous != ConnectionStatus.good) {
      _autoSyncPending();
      _refreshFromNetwork();
    }
  }

  ConnectionStatus get _connectionStatus =>
      ConnectionService.instance.status.value;

  // ==================== TIME ====================
  void _updateTime() {
    if (!mounted) return;
    setState(() => _currentTime = DateTime.now());
    Future.delayed(const Duration(minutes: 1), _updateTime);
  }

  // ==================== USER DATA (CACHE-FIRST) ====================
  Future<void> _loadUserDataFromCache() async {
    // 1️⃣ SharedPreferences = sumber utama (paling cepat & reliable)
    final prefs = await SharedPreferences.getInstance();

    if (!mounted) return;
    setState(() {
      userName = prefs.getString('empname') ?? "";
      userId = prefs.getString('userid') ?? "";
      empId = prefs.getString('empid') ?? "";
      userAccount = prefs.getString('username') ?? "";
      jobPosition = prefs.getString('jobposition') ?? "";
      department = prefs.getString('department') ?? "";
    });

    // 2️⃣ Fallback ke Hive kalau prefs kosong
    if (userName.isEmpty || empId.isEmpty) {
      final cached = HomeCacheService.instance.loadUser();
      if (cached != null && mounted) {
        setState(() {
          userName = cached['empname']?.toString() ?? userName;
          userId = cached['userid']?.toString() ?? userId;
          empId = cached['empid']?.toString() ?? empId;
          userAccount = cached['username']?.toString() ?? userAccount;
          jobPosition = cached['jobposition']?.toString() ?? jobPosition;
          department = cached['department']?.toString() ?? department;
        });
      }
    }

    // 3️⃣ Kalau masih kosong, baru pakai default
    if (userName.isEmpty && mounted) {
      setState(() => userName = "Karyawan");
    }
  }

  // ==================== HOME DATA (CACHE-FIRST) ====================
  void _loadHomeDataFromCache() {
    final cached = HomeCacheService.instance.loadHomeData();
    if (cached == null) return;

    if (!mounted) return;
    setState(() {
      attendanceData = cached['attendance'];
      shiftData = cached['shift'];
      _lastCacheAt = DateTime.tryParse(cached['cached_at']?.toString() ?? '');
    });
  }

  Future<void> _refreshFromNetwork() async {
    if (empId.isEmpty) return;

    // Cek dulu: kalau status benar-benar offline dari connectivity,
    // jangan buang-buang request (opsional, bisa juga tetap coba)
    if (_connectionStatus == ConnectionStatus.offline &&
        _lastConnectionStatus == ConnectionStatus.offline) {
      // masih coba, karena connectivity bisa false positive
    }

    try {
      final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
      final url = "$kBaseUrl/api/new_gethomedata?employeeid=$empId&date=$today";

      final stopwatch = Stopwatch()..start();
      final response =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 10));
      stopwatch.stop();

      if (response.statusCode == 200) {
        // ✅ API merespons OK → paksa status jadi good
        //    (atau weak kalau lambat > 5 detik)
        ConnectionService.instance.reportSuccess(
          weak: stopwatch.elapsedMilliseconds > 5000,
        );

        final json = jsonDecode(response.body);
        if (json['success'] != true) return;
        if (json['data'] == null || json['data']['employee'] == null) return;

        final data = json['data'] as Map<String, dynamic>;
        final employee = (data['employee'] as Map).cast<String, dynamic>();
        final shift = data['shift'] as Map?;

        if (!mounted) return;
        setState(() {
          attendanceData = data['attendance'];
          shiftData = data['shift'];
          userName = employee['empname']?.toString() ?? userName;
          userId = employee['userid']?.toString() ?? userId;
          userAccount = employee['username']?.toString() ?? userAccount;
          jobPosition = employee['jobposition']?.toString() ?? jobPosition;
          department = employee['department']?.toString() ?? department;
          _lastCacheAt = DateTime.now();
        });

        await _persistCache(data, employee, shift);
      } else {
        // Server hidup tapi error (4xx/5xx) → weak
        ConnectionService.instance.reportFailure();
      }
    } on TimeoutException {
      ConnectionService.instance.reportFailure();
    } on SocketException {
      // Tidak bisa konek sama sekali → langsung offline
      ConnectionService.instance.reportFailure(immediateOffline: true);
    } catch (e) {
      // Parse error / lain-lain → jangan ubah status
      debugPrint('[HOME] Refresh error: $e');
    }
  }

  Future<void> _persistCache(
    Map<String, dynamic> data,
    Map<String, dynamic> employee,
    Map? shift,
  ) async {
    // Hive: simpan seluruh home data.
    await HomeCacheService.instance.saveHomeData(data);

    // Hive: simpan user data.
    await HomeCacheService.instance.saveUser({
      'empid': employee['empid']?.toString() ?? empId,
      'empname': employee['empname']?.toString() ?? userName,
      'userid': employee['userid']?.toString() ?? userId,
      'username': employee['username']?.toString() ?? userAccount,
      'jobposition': employee['jobposition']?.toString() ?? jobPosition,
      'department': employee['department']?.toString() ?? department,
      'shiftname': shift?['shiftname']?.toString(),
    });

    // SharedPreferences: simpan field utama.
    final prefs = await SharedPreferences.getInstance();
    if (employee['empname'] != null) {
      await prefs.setString('empname', employee['empname'].toString());
    }
    if (employee['userid'] != null) {
      await prefs.setString('userid', employee['userid'].toString());
    }
    if (employee['username'] != null) {
      await prefs.setString('username', employee['username'].toString());
    }
    if (employee['jobposition'] != null) {
      await prefs.setString('jobposition', employee['jobposition'].toString());
    }
    if (employee['department'] != null) {
      await prefs.setString('department', employee['department'].toString());
    }
  }

  // ==================== OFFLINE QUEUE ====================
  Future<void> _refreshPendingCount() async {
    final count = await OfflineService.pendingCount();
    if (mounted) setState(() => _pendingCount = count);
  }

  Future<void> _openOfflineQueue() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const OfflineAttendancePage()),
    );
    await _refreshPendingCount();
  }

  // ==================== CLOCK IN / OUT ====================
  Future<void> _clockIn(String base64image, String locName, String locAddress,
      String locCoord) async {
    final prefs = await SharedPreferences.getInstance();
    final empIdLocal = prefs.getString('empid') ?? "";
    final empName = prefs.getString('empname') ?? "";
    final now = DateTime.now();

    // Validasi: Kalau offline langsung tolak
    if (_connectionStatus == ConnectionStatus.offline) {
      throw Exception('Tidak ada koneksi internet. Clock In dibatalkan.');
    }

    final url = Uri.parse("$kBaseUrl/api/new_clockin");
    final body = {
      "id": "",
      "employeeid": empIdLocal,
      "date": DateFormat('yyyy-MM-dd').format(now),
      "checkin": DateFormat('HH:mm').format(now),
      "createdby": empName,
      "createddate": DateFormat('yyyy-MM-dd HH:mm:ss').format(now),
      "status": "Present",
      "ext": "jpg",
      "data": base64image,
      "locationsettingname": locName, // <-- Pakai lokasi asli
      "locationaddress": locAddress, // <-- Pakai alamat asli
      "locationcoordinate": locCoord, // <-- Pakai koordinat asli
      "description": "Clock In",
      "requesttime": DateFormat('yyyy-MM-dd HH:mm:ss').format(now)
    };

    try {
      final response = await http
          .post(
            url,
            headers: {"Content-Type": "application/json"},
            body: json.encode(body),
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode >= 200 && response.statusCode < 300) {
        ConnectionService.instance.reportSuccess();
      } else {
        ConnectionService.instance.reportFailure();
        throw Exception(
            'Server menolak Clock In (Error ${response.statusCode})');
      }
    } on TimeoutException {
      ConnectionService.instance.reportFailure();
      throw Exception('Koneksi timeout. Clock In dibatalkan.');
    } on SocketException {
      ConnectionService.instance.reportFailure(immediateOffline: true);
      throw Exception('Tidak dapat terhubung ke server. Clock In dibatalkan.');
    } catch (e) {
      // Lempar error ke UI
      rethrow;
    }
  }

  Future<void> _clockOut(String base64image, String locName, String locAddress,
      String locCoord) async {
    final prefs = await SharedPreferences.getInstance();
    final empIdLocal = prefs.getString('empid') ?? "";
    final empName = prefs.getString('empname') ?? "";
    final now = DateTime.now();

    if (_connectionStatus == ConnectionStatus.offline) {
      throw Exception('Tidak ada koneksi internet. Clock Out dibatalkan.');
    }

    final url = Uri.parse("$kBaseUrl/api/new_clockout");
    final body = {
      "id": "",
      "employeeid": empIdLocal,
      "date": DateFormat('yyyy-MM-dd').format(now),
      "checkout": DateFormat('HH:mm').format(now),
      "createdby": empName,
      "createddate": DateFormat('yyyy-MM-dd HH:mm:ss').format(now),
      "status": "Present",
      "ext": "jpg",
      "data": base64image,
      "locationsettingname": locName,
      "locationaddress": locAddress,
      "locationcoordinate": locCoord,
      "description": "Clock Out",
      "requesttime": DateFormat('yyyy-MM-dd HH:mm:ss').format(now)
    };

    try {
      final response = await http
          .post(
            url,
            headers: {"Content-Type": "application/json"},
            body: json.encode(body),
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode >= 200 && response.statusCode < 300) {
        ConnectionService.instance.reportSuccess();
      } else {
        ConnectionService.instance.reportFailure();
        throw Exception(
            'Server menolak Clock Out (Error ${response.statusCode})');
      }
    } on TimeoutException {
      ConnectionService.instance.reportFailure();
      throw Exception('Koneksi timeout. Clock Out dibatalkan.');
    } on SocketException {
      ConnectionService.instance.reportFailure(immediateOffline: true);
      throw Exception('Tidak dapat terhubung ke server. Clock Out dibatalkan.');
    } catch (e) {
      rethrow;
    }
  }
  void _showErrorDialog(String title, String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("OK"),
          ),
        ],
      ),
    );
  }
  // ==================== AUTO SYNC ====================
  Future<void> _autoSyncPending() async {
    if (_isAutoSyncing) return;
    if (_connectionStatus != ConnectionStatus.good) return;

    final count = await OfflineService.pendingCount();
    if (count == 0) return;

    _isAutoSyncing = true;
    try {
      final result = await OfflineService.syncAll();
      await _refreshPendingCount();

      if (!mounted) return;
      if (result.allSuccess) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${result.success} data absensi berhasil tersinkron'),
            backgroundColor: kSecondary,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: kGold, width: 1),
            ),
          ),
        );
        await OfflineService.clearSynced();
        await _refreshPendingCount();
        await _refreshFromNetwork();
      }
    } catch (_) {
      // silent — coba lagi di siklus berikutnya
    } finally {
      _isAutoSyncing = false;
    }
  }

  // ==================== CONNECTION UI ====================
  Color _getConnectionColor(ConnectionStatus status) {
    switch (status) {
      case ConnectionStatus.good:
        return kConnGood;
      case ConnectionStatus.weak:
        return kConnWeak;
      case ConnectionStatus.offline:
        return kConnOffline;
      case ConnectionStatus.checking:
        return kMutedText;
    }
  }

  String _getConnectionLabel(ConnectionStatus status) {
    switch (status) {
      case ConnectionStatus.good:
        return 'Online';
      case ConnectionStatus.weak:
        return 'Sinyal Lemah';
      case ConnectionStatus.offline:
        return 'Offline';
      case ConnectionStatus.checking:
        return 'Memeriksa...';
    }
  }

  IconData _getConnectionIcon(ConnectionStatus status) {
    switch (status) {
      case ConnectionStatus.good:
        return CupertinoIcons.wifi;
      case ConnectionStatus.weak:
        return CupertinoIcons.wifi_exclamationmark;
      case ConnectionStatus.offline:
        return CupertinoIcons.wifi_slash;
      case ConnectionStatus.checking:
        return CupertinoIcons.wifi;
    }
  }

  // ==================== LUXURY HELPERS ====================
  /// Garis tipis gold sebagai pemisah elegan.
  Widget _goldDivider({double height = 1, EdgeInsets? margin}) {
    return Container(
      height: height,
      margin: margin,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            kGold.withOpacity(0.0),
            kGold.withOpacity(0.75),
            kGold.withOpacity(0.0),
          ],
        ),
      ),
    );
  }

  // ==================== DIALOG ====================
  void _showSuccessDialog(String title, String message) {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
          side: BorderSide(color: kGold.withOpacity(0.6), width: 1),
        ),
        child: Container(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: kGoldSoft,
                  shape: BoxShape.circle,
                  border: Border.all(color: kGold, width: 1.2),
                ),
                child:
                    const Icon(Icons.check_rounded, color: kGoldDark, size: 44),
              ),
              const SizedBox(height: 16),
              Text(title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: kSecondary,
                  )),
              const SizedBox(height: 10),
              _goldDivider(margin: const EdgeInsets.symmetric(horizontal: 30)),
              const SizedBox(height: 10),
              Text(message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: kMutedText, fontSize: 14)),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kSecondary,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text("OK",
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showOfflineDialog(String title, String message) {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
          side: BorderSide(color: kGold.withOpacity(0.6), width: 1),
        ),
        child: Container(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: kGoldSoft,
                  shape: BoxShape.circle,
                  border: Border.all(color: kGold, width: 1.2),
                ),
                child: const Icon(CupertinoIcons.tray_arrow_up_fill,
                    color: kGoldDark, size: 40),
              ),
              const SizedBox(height: 16),
              Text(title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: kSecondary,
                  )),
              const SizedBox(height: 10),
              _goldDivider(margin: const EdgeInsets.symmetric(horizontal: 30)),
              const SizedBox(height: 10),
              Text(message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: kMutedText, fontSize: 14)),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: kSecondary,
                        side: BorderSide(color: kGold.withOpacity(0.8)),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: const Text("Tutup"),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.pop(context);
                        _openOfflineQueue();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kSecondary,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: const Text("Lihat Offline Attendance",
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==================== NAVIGATION ====================
  void _openProfile() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const ProfilePage()),
    );
  }

  void _openSubordinate() {
    if (empId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Employee ID tidak ditemukan.'),
        ),
      );
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SubordinatePage(
          employeeId: empId,
        ),
      ),
    );
  }

  void _openAttendanceLog() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => AttendanceLogScreen(
          key: ValueKey('attendance-log-$empId'),
          employeeId: empId,
          employeeName: userName,
        ),
      ),
    );
  }

  void _selectBottomNav(int index) {
    if (index == 1 && empId.isEmpty) return;
    setState(() => _selectedNavIndex = index);
  }

  String _getGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Selamat Pagi';
    if (hour < 15) return 'Selamat Siang';
    if (hour < 18) return 'Selamat Sore,';
    return 'Selamat Malam';
  }

  String _getCacheAgeLabel() {
    if (_lastCacheAt == null) return '';
    final diff = DateTime.now().difference(_lastCacheAt!);
    if (diff.inMinutes < 1) return 'baru saja';
    if (diff.inMinutes < 60) return '${diff.inMinutes} menit lalu';
    if (diff.inHours < 24) return '${diff.inHours} jam lalu';
    return '${diff.inDays} hari lalu';
  }

  // ==================== BUILD ====================
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackground,
      extendBody: true,
      body: IndexedStack(
        index: _selectedNavIndex,
        children: [
          _buildHomeContent(),
          empId.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : AttendanceLogScreen(
                  key: ValueKey('attendance-log-$empId'),
                  employeeId: empId,
                  employeeName: userName,
                ),
          const ProfilePage(),
        ],
      ),
      bottomNavigationBar: _buildBottomNav(),
    );
  }

  Widget _buildHomeContent() {
    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: SizedBox(
            height: 430,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 245,
                  child: _buildHeader(),
                ),
                Positioned(
                  top: 165,
                  left: 20,
                  right: 20,
                  child: _buildShiftCard(),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: ValueListenableBuilder<ConnectionStatus>(
            valueListenable: ConnectionService.instance.status,
            builder: (context, status, _) => _buildOfflineBanner(status),
          ),
        ),
        SliverToBoxAdapter(child: _buildCorePillars()),
        SliverToBoxAdapter(child: _buildMenuSection()),
        SliverToBoxAdapter(child: const AnnouncementSection()),
        const SliverToBoxAdapter(child: SizedBox(height: 110)),
      ],
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        MediaQuery.of(context).padding.top + 18,
        20,
        30,
      ),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [kSecondary, Color(0xFF123A82), kPrimary],
          stops: [0.0, 0.55, 1.0],
        ),
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(32),
          bottomRight: Radius.circular(32),
        ),
        border: Border(
          bottom: BorderSide(color: kGold.withOpacity(0.9), width: 2),
        ),
        boxShadow: [
          BoxShadow(
            color: kSecondary.withOpacity(0.25),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        _getGreeting(),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kGoldLight,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ValueListenableBuilder<ConnectionStatus>(
                      valueListenable: ConnectionService.instance.status,
                      builder: (context, status, _) =>
                          _buildConnectionIndicator(status, compact: true),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  userName.isNotEmpty ? userName : 'Karyawan',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                  ),
                ),
                // Job position / department kalau ada
                if (jobPosition.isNotEmpty || department.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    [jobPosition, department]
                        .where((e) => e.isNotEmpty)
                        .join(' • '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
                const SizedBox(height: 7),
                Row(
                  children: [
                    Container(
                      width: 18,
                      height: 2,
                      decoration: BoxDecoration(
                        gradient: kGoldGradient,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        DateFormat('EEEE, d MMMM yyyy').format(_currentTime),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (_pendingCount > 0)
            GestureDetector(
              onTap: _openOfflineQueue,
              child: Container(
                margin: const EdgeInsets.only(right: 10),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.14),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: kGold.withOpacity(0.8),
                    width: 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(CupertinoIcons.tray_arrow_up_fill,
                        color: kGoldLight, size: 14),
                    const SizedBox(width: 5),
                    Text(
                      '$_pendingCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          GestureDetector(
            onTap: _openProfile,
            child: Container(
              width: 56,
              height: 56,
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [kGoldLight, kGold, kGoldDark],
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.2),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Text(
                    userName.isNotEmpty ? userName[0].toUpperCase() : 'U',
                    style: const TextStyle(
                      color: kSecondary,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==================== CONNECTION INDICATOR ====================
  Widget _buildConnectionIndicator(
    ConnectionStatus status, {
    bool compact = false,
  }) {
    final color = _getConnectionColor(status);

    if (compact) {
      return AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.12),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: kGold.withOpacity(0.55),
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: color.withOpacity(0.6),
                    blurRadius: 6,
                    spreadRadius: 1,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(_getConnectionIcon(status), size: 13, color: Colors.white),
            const SizedBox(width: 4),
            Text(
              _getConnectionLabel(status),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withOpacity(0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withOpacity(0.25), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: color.withOpacity(0.5),
                  blurRadius: 8,
                  spreadRadius: 1,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(_getConnectionIcon(status), size: 16, color: color),
          const SizedBox(width: 6),
          Text(
            _getConnectionLabel(status),
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  // ==================== OFFLINE BANNER ====================
  Widget _buildOfflineBanner(ConnectionStatus status) {
    final isOffline = status == ConnectionStatus.offline;
    final hasPending = _pendingCount > 0;

    if (!isOffline && !hasPending) return const SizedBox.shrink();

    final isOnlineSync = !isOffline && hasPending;
    final bannerColor = isOffline ? kConnOffline : kPrimary;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kGold.withOpacity(0.55), width: 1),
        boxShadow: [
          BoxShadow(
            color: bannerColor.withOpacity(0.08),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: bannerColor.withOpacity(0.10),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isOffline
                      ? CupertinoIcons.wifi_slash
                      : Icons.cloud_upload_rounded,
                  color: bannerColor,
                  size: 16,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isOffline
                      ? 'Mode Offline. Absensi tetap bisa dilakukan & tersimpan lokal.'
                      : 'Ada $_pendingCount data absensi menunggu sinkron.',
                  style: const TextStyle(
                    color: kDarkText,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          if (hasPending) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _buildPendingBadge()),
                const SizedBox(width: 8),
                if (isOnlineSync)
                  ElevatedButton.icon(
                    onPressed: _autoSyncPending,
                    icon: const Icon(Icons.sync_rounded, size: 16),
                    label: const Text('Sinkron'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kSecondary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: kGold, width: 1),
                      ),
                      textStyle: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  )
                else if (isOffline)
                  OutlinedButton.icon(
                    onPressed: _openOfflineQueue,
                    icon:
                        const Icon(CupertinoIcons.tray_arrow_up_fill, size: 16),
                    label: const Text('Lihat Offline Attendance'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kSecondary,
                      side: BorderSide(
                        color: kGold.withOpacity(0.8),
                        width: 1,
                      ),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      textStyle: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPendingBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: kGoldSoft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kGold.withOpacity(0.5), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.hourglass_bottom_rounded,
              color: kGoldDark, size: 14),
          const SizedBox(width: 6),
          Text(
            '$_pendingCount data tertunda',
            style: const TextStyle(
              color: kDarkText,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  // ==================== FORMAT TIME ====================
  String _formatHHmm(dynamic raw) {
    if (raw == null) return '-';
    final s = raw.toString().trim();
    if (s.isEmpty) return '-';
    final parts = s.split(':');
    if (parts.length >= 2) {
      final hh = parts[0].padLeft(2, '0');
      final mm = parts[1].padLeft(2, '0');
      return '$hh:$mm';
    }
    try {
      final dt = DateTime.parse(s);
      return DateFormat('HH:mm').format(dt);
    } catch (_) {
      return s;
    }
  }

  // ==================== SHIFT CARD ====================
  Widget _buildShiftCard() {
    final isOffline = _connectionStatus == ConnectionStatus.offline;
    final hasCache = _lastCacheAt != null;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: kGold.withOpacity(0.55), width: 1),
        boxShadow: [
          BoxShadow(
            color: kSecondary.withOpacity(0.14),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(25),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Aksen gold di bagian atas kartu
            Container(
              height: 4,
              decoration: const BoxDecoration(gradient: kGoldGradient),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: kPrimary.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: const [
                            Icon(Icons.schedule_rounded,
                                color: kPrimary, size: 16),
                            SizedBox(width: 7),
                            Text(
                              'Shift Hari Ini',
                              style: TextStyle(
                                color: kSecondary,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (shiftData?['shiftname'] != null &&
                          shiftData!['shiftname'].toString().isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: kGoldSoft,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: kGold.withOpacity(0.6), width: 1),
                          ),
                          child: Text(
                            shiftData!['shiftname'].toString(),
                            style: const TextStyle(
                              color: kGoldDark,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                    ],
                  ),

                  // Indikator cache saat offline
                  if (isOffline && hasCache) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(CupertinoIcons.time,
                            size: 11, color: kMutedText),
                        const SizedBox(width: 4),
                        Text(
                          'Data tersimpan • sync ${_getCacheAgeLabel()}',
                          style: const TextStyle(
                            color: kMutedText,
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ],

                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Jam Kerja',
                              style: TextStyle(
                                color: kMutedText,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              _formatHHmm(shiftData?['schedulein']),
                              style: const TextStyle(
                                color: kSecondary,
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        width: 1.5,
                        height: 46,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              kGold.withOpacity(0.0),
                              kGold,
                              kGold.withOpacity(0.0),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Sampai',
                                style: TextStyle(
                                  color: kMutedText,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                _formatHHmm(shiftData?['scheduleout']),
                                style: const TextStyle(
                                  color: kSecondary,
                                  fontSize: 26,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: _buildActionButton(
                          icon: Icons.login_rounded,
                          label: 'Clock In',
                          color: kPrimary,
                          filled: true,
                          onTap: () => _handleClockAction(isCheckIn: true),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildActionButton(
                          icon: Icons.logout_rounded,
                          label: 'Clock Out',
                          color: kGoldDark,
                          onTap: () => _handleClockAction(isCheckIn: false),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Helper biar duplikasi Clock In/Out hilang
  Future<void> _handleClockAction({required bool isCheckIn}) async {
    // 1. Cek Lokasi
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CheckLocationPage(isCheckIn: isCheckIn),
      ),
    );

    // Kalau tidak dapat lokasi / batal, stop di sini
    if (result == null || result['canProceed'] != true) return;

    // Ambil data lokasi asli
    final locData = result['locationData'] as Map<String, dynamic>? ?? {};
    final locName = locData['name']?.toString() ?? 'Lokasi Terdeteksi';
    final locAddress = locData['address']?.toString() ?? '-';
    final locCoordinate = result['currentPosition'] != null
        ? "${result['currentPosition'].latitude},${result['currentPosition'].longitude}"
        : '-';

    // 2. Ambil Foto
    final File? photo = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CameraPage(
          isCheckIn: isCheckIn,
          employeeId: result['employeeId'],
          employeeName: result['employeeName'],
          attendanceId: result['attendanceId'],
          locationData: result['locationData'],
          currentPosition: result['currentPosition'],
          canCheckInOut: result['canCheckInOut'],
        ),
      ),
    );

    if (photo == null) return;

    final bytes = await photo.readAsBytes();
    final base64Image = base64Encode(bytes);

    // 3. Proses Clock In / Out
    try {
      if (isCheckIn) {
        await _clockIn(base64Image, locName, locAddress, locCoordinate);
      } else {
        await _clockOut(base64Image, locName, locAddress, locCoordinate);
      }

      if (!mounted) return;
      _showSuccessDialog(
        "${isCheckIn ? 'Check In' : 'Check Out'} Berhasil",
        "Anda berhasil melakukan ${isCheckIn ? 'Check In' : 'Check Out'}.",
      );
      await _refreshFromNetwork();
    } catch (e) {
      if (!mounted) return;
      // Tampilkan pesan error jika gagal (karena tidak ada internet, dll)
      _showErrorDialog(
        "Gagal ${isCheckIn ? 'Check In' : 'Check Out'}",
        e.toString().replaceAll('Exception: ', ''),
      );
    }
  }

  Widget _buildActionButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
    bool filled = false,
  }) {
    final fg = filled ? Colors.white : color;

    return Container(
      height: 50,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: filled
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [kPrimary, kSecondary],
              )
            : null,
        color: filled ? null : Colors.white,
        border: Border.all(
          color: filled ? kGold : kGold.withOpacity(0.7),
          width: 1.2,
        ),
        boxShadow: filled
            ? [
                BoxShadow(
                  color: kSecondary.withOpacity(0.25),
                  blurRadius: 12,
                  offset: const Offset(0, 5),
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 18, color: filled ? kGoldLight : fg),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ==================== CORE PILLARS ====================
  Widget _buildCorePillars() {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Center(
        child: Image.asset(
          'assets/images/core.png',
          width: MediaQuery.of(context).size.width * 0.62,
          fit: BoxFit.contain,
        ),
      ),
    );
  }

  // ==================== MENU SECTION ====================
  Widget _buildMenuSection() {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: kGold.withOpacity(0.45), width: 1),
        boxShadow: [
          BoxShadow(
            color: kSecondary.withOpacity(0.06),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                Container(
                  width: 4,
                  height: 22,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [kGoldLight, kGoldDark],
                    ),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(width: 10),
                const Text(
                  'Main Menu',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: kSecondary,
                    letterSpacing: 0.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _goldDivider(),
          const SizedBox(height: 18),
          Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _buildMenuItem(
                      icon: CupertinoIcons.clock_fill,
                      title: 'Riwayat',
                      color: kPrimary,
                      onTap: _openAttendanceLog,
                    ),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: _buildMenuItem(
                      icon: CupertinoIcons.calendar_badge_minus,
                      title: 'Time Off',
                      color: kPrimary,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const TimeOffPage(),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: _buildMenuItem(
                      icon: CupertinoIcons.timer_fill,
                      title: 'Lembur',
                      color: kPrimary,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => OvertimeSubmissionPage(
                              empid: empId,
                              nama: userName,
                              nik: userId,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _goldDivider(margin: const EdgeInsets.symmetric(horizontal: 24)),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _buildMenuItem(
                      icon: CupertinoIcons.doc_checkmark_fill,
                      title: 'Approval',
                      color: kPrimary,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const ApprovalPage(),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: _buildMenuItem(
                      icon: CupertinoIcons.wifi_slash,
                      title: 'Offline Attendance',
                      color: kPrimary,
                      onTap: _openOfflineQueue,
                      badge: _pendingCount,
                    ),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: _buildMenuItem(
                      icon: CupertinoIcons.group_solid,
                      title: 'Subordinates',
                      color: kPrimary,
                      onTap: _openSubordinate,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMenuItem({
    required IconData icon,
    required String title,
    required Color color,
    required VoidCallback onTap,
    int badge = 0,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.start,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Colors.white,
                      color.withOpacity(0.08),
                    ],
                  ),
                  border: Border.all(color: kGold.withOpacity(0.7), width: 1.2),
                  boxShadow: [
                    BoxShadow(
                      color: kGold.withOpacity(0.18),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Center(
                  child: Icon(icon, size: 26, color: color),
                ),
              ),
              if (badge > 0)
                Positioned(
                  top: -4,
                  right: -4,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: kGold,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    constraints: const BoxConstraints(minWidth: 18),
                    child: Text(
                      badge > 99 ? '99+' : badge.toString(),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: kSecondary,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            title,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: kSecondary,
            ),
          ),
        ],
      ),
    );
  }

  // ==================== BOTTOM NAV ====================
  Widget _buildBottomNav() {
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(18, 0, 18, 12),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: kGold.withOpacity(0.55), width: 1),
          boxShadow: [
            BoxShadow(
              color: kSecondary.withOpacity(0.12),
              blurRadius: 22,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: _bottomNavItem(
                icon: CupertinoIcons.house_fill,
                label: 'Beranda',
                isSelected: _selectedNavIndex == 0,
                onTap: () => _selectBottomNav(0),
              ),
            ),
            Expanded(
              child: _bottomNavItem(
                icon: CupertinoIcons.clock_fill,
                label: 'Riwayat',
                isSelected: _selectedNavIndex == 1,
                onTap: () => _selectBottomNav(1),
              ),
            ),
            Expanded(
              child: _bottomNavItem(
                icon: CupertinoIcons.person_solid,
                label: 'Profil',
                isSelected: _selectedNavIndex == 2,
                onTap: () => _selectBottomNav(2),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bottomNavItem({
    required IconData icon,
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
        decoration: BoxDecoration(
          color: isSelected ? kPrimary.withOpacity(0.07) : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 22,
              color: isSelected ? kSecondary : Colors.grey.shade400,
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                color: isSelected ? kSecondary : Colors.grey.shade400,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            const SizedBox(height: 3),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: isSelected ? 18 : 0,
              height: 2,
              decoration: BoxDecoration(
                gradient: kGoldGradient,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
