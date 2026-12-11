import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/cupertino.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image_picker/image_picker.dart';

import 'welcome_page.dart';
import 'attendance_home.dart';

// ─────────────────────────────────────────────────────────────────────────────
//  Profile Page — Backend-driven
//  Data sources:
//   - GET  /api/getemployeebyid?id=<empid>                  → personal
//   - GET  /api/getemploymentinfobyid?id=<empid>            → employment
//   - GET  /api/new_get_profile_picture?empid=&isthumbnail= → photo
//   - POST /api/new_upload_profile_picture                  → upload photo
// ─────────────────────────────────────────────────────────────────────────────

const String _kBaseUrl = "https://ams.gmtractors.net:5933";

// ── Luxury tokens (putih • biru • gold) ──────────────────────────────────────
const Color _kRoyal = Color(0xFF1F5FBF);
const Color _kGoldLight = Color(0xFFF1DDA3);
const Color _kGoldDark = Color(0xFF9B7A2A);
const Color _kGoldSoft = Color(0xFFFBF5E4);
const Color _kGoldC = Color(0xFFC9A24B);

const LinearGradient _kGoldGradient = LinearGradient(
  begin: Alignment.centerLeft,
  end: Alignment.centerRight,
  colors: [_kGoldDark, _kGoldC, _kGoldLight, _kGoldC],
);

BoxDecoration _luxCard({double radius = 20}) {
  return BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: _kGoldC.withOpacity(0.45), width: 1),
    boxShadow: [
      BoxShadow(
        color: const Color(0xFF0A2351).withOpacity(0.07),
        blurRadius: 18,
        offset: const Offset(0, 7),
      ),
    ],
  );
}

Widget _goldDivider({EdgeInsets? margin}) {
  return Container(
    height: 1,
    margin: margin,
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [
          _kGoldC.withOpacity(0.0),
          _kGoldC.withOpacity(0.75),
          _kGoldC.withOpacity(0.0),
        ],
      ),
    ),
  );
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage>
    with TickerProviderStateMixin {
  // ── palette ───────────────────────────────────────────────────────────────
  static const _navy = Color(0xFF0A2351);
  static const _navyDeep = Color(0xFF06183A);
  static const _surface = Color(0xFFF7F9FD);
  static const _success = Color(0xFF2E9E6B);
  static const _warning = Color(0xFF9B7A2A);
  static const _accent = Color(0xFF1F5FBF);
  static const _gold = Color(0xFFC9A24B);

  // ── state ─────────────────────────────────────────────────────────────────
  Map<String, dynamic>? _personal;
  Map<String, dynamic>? _employment;
  String _empid = '';
  bool _loading = true;
  String? _error;

  // ── profile picture state ────────────────────────────────────────────────
  Uint8List? _profileImageBytes;
  Uint8List? _profileThumbBytes;
  bool _uploadingPhoto = false;
  final ImagePicker _picker = ImagePicker();
  bool _savingPhone = false;
  bool _savingPersonalDetails = false;

  // ── animations ────────────────────────────────────────────────────────────
  late final AnimationController _masterCtrl;
  late final AnimationController _avatarPulse;
  late final List<Animation<double>> _cardFades;
  late final List<Animation<Offset>> _cardSlides;
  late final Animation<double> _headerFade;
  late final Animation<double> _avatarScale;

  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _initAnimations();
    _loadAll();
  }

  @override
  void dispose() {
    _masterCtrl.dispose();
    _avatarPulse.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  DATA LOADING
  // ══════════════════════════════════════════════════════════════════════════
  Future<void> _loadAll() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    final prefs = await SharedPreferences.getInstance();
    final empid = prefs.getString('empid') ?? '';

    if (empid.isEmpty) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'EmpID tidak ditemukan. Silakan login ulang.';
      });
      return;
    }

    _empid = empid;

    // 1) Fetch personal + employment paralel
    final results = await Future.wait([
      _fetchJson("$_kBaseUrl/api/getemployeebyid?id=$empid"),
      _fetchJson("$_kBaseUrl/api/getemploymentinfobyid?id=$empid"),
    ]);

    if (!mounted) return;

    final personalRes = results[0];
    final employmentRes = results[1];

    if (personalRes == null) {
      setState(() {
        _loading = false;
        _error = 'Gagal memuat data karyawan dari server.';
      });
      return;
    }

    setState(() {
      _personal = _firstItem(personalRes);
      _employment = _firstItem(employmentRes);
      _loading = false;
    });

    // 2) Fetch foto profil (tidak blocking, dijalankan setelah UI tampil)
    _loadProfilePicture();
  }

  /// GET JSON, return Map response atau null kalau gagal
  Future<Map<String, dynamic>?> _fetchJson(String url) async {
    try {
      debugPrint("[Profile] GET $url");
      final res = await http.get(
        Uri.parse(url),
        headers: {'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 15));

      debugPrint("[Profile] status=${res.statusCode}");
      if (res.statusCode != 200) return null;

      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e, st) {
      debugPrint("[Profile] error: $e\n$st");
      return null;
    }
  }

  /// Ambil item pertama dari response (data bisa List atau Map)
  Map<String, dynamic>? _firstItem(Map<String, dynamic>? res) {
    if (res == null) return null;
    final data = res['data'];
    if (data is List && data.isNotEmpty) {
      return Map<String, dynamic>.from(data.first);
    }
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return null;
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  PROFILE PICTURE — GET
  // ══════════════════════════════════════════════════════════════════════════
  Future<void> _loadProfilePicture() async {
    if (_empid.isEmpty) return;

    final url = Uri.parse(
      "$_kBaseUrl/api/new_get_profile_picture"
      "?empid=$_empid&isthumbnail=0",
    );

    try {
      debugPrint("[Profile] GET $url");
      final res = await http.get(
        url,
        headers: {'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 20));

      debugPrint("[Profile] photo status=${res.statusCode}");
      if (res.statusCode != 200) return;

      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['success'] != true) {
        debugPrint("[Profile] photo not found: ${json['message']}");
        return;
      }

      final data = json['data'] as Map<String, dynamic>?;
      final imageB64 = data?['image_base64']?.toString();
      final thumbB64 = data?['thumbnail_base64']?.toString();

      if (!mounted) return;

      setState(() {
        if (imageB64 != null && imageB64.isNotEmpty) {
          _profileImageBytes = base64Decode(imageB64);
        }
        if (thumbB64 != null && thumbB64.isNotEmpty) {
          _profileThumbBytes = base64Decode(thumbB64);
        }
      });
    } catch (e, st) {
      debugPrint("[Profile] photo error: $e\n$st");
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  PROFILE PICTURE — UPLOAD
  // ══════════════════════════════════════════════════════════════════════════
  Future<void> _pickAndUploadPhoto(ImageSource source) async {
    if (_uploadingPhoto) return;

    try {
      final XFile? picked = await _picker.pickImage(
        source: source,
        maxWidth: 1080,
        maxHeight: 1080,
        imageQuality: 85,
      );
      if (picked == null) return;

      if (!mounted) return;
      setState(() => _uploadingPhoto = true);

      // Baca bytes & convert ke base64
      final bytes = await picked.readAsBytes();
      final base64Str = base64Encode(bytes);

      // Ambil ekstensi
      final ext = picked.name.contains('.')
          ? '.${picked.name.split('.').last.toLowerCase()}'
          : '.jpg';

      debugPrint("[Profile] uploading photo, ext=$ext size=${bytes.length}");

      final url = Uri.parse("$_kBaseUrl/api/new_upload_profile_picture");
      final request = http.MultipartRequest('POST', url)
        ..fields['empid'] = _empid
        ..fields['profile_base64'] = base64Str
        ..fields['image_type'] = ext;

      final streamed =
          await request.send().timeout(const Duration(seconds: 60));
      final res = await http.Response.fromStream(streamed);

      debugPrint("[Profile] upload status=${res.statusCode}");
      debugPrint("[Profile] upload body=${res.body}");

      Map<String, dynamic>? json;
      try {
        json = jsonDecode(res.body) as Map<String, dynamic>;
      } catch (_) {}

      if (!mounted) return;

      if (json != null && json['success'] == true) {
        _showSnack('Foto profil berhasil diupdate', success: true);
        // Refresh dari server (server re-crop/resize)
        await _loadProfilePicture();
      } else {
        _showSnack(json?['message']?.toString() ?? 'Gagal upload foto');
      }
    } catch (e, st) {
      debugPrint("[Profile] upload error: $e\n$st");
      if (mounted) _showSnack('Gagal upload foto: $e');
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  void _showPhotoSourceSheet() {
    if (_uploadingPhoto) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(top: BorderSide(color: _gold, width: 2)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 5,
              decoration: BoxDecoration(
                gradient: _kGoldGradient,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Ubah Foto Profil',
              style: TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w800, color: _navy),
            ),
            const SizedBox(height: 12),
            _goldDivider(margin: const EdgeInsets.symmetric(horizontal: 40)),
            const SizedBox(height: 16),
            _PhotoSourceTile(
              icon: Icons.photo_camera_rounded,
              label: 'Ambil dari Kamera',
              color: _navy,
              onTap: () {
                Navigator.pop(context);
                _pickAndUploadPhoto(ImageSource.camera);
              },
            ),
            const SizedBox(height: 10),
            _PhotoSourceTile(
              icon: Icons.photo_library_rounded,
              label: 'Pilih dari Galeri',
              color: _accent,
              onTap: () {
                Navigator.pop(context);
                _pickAndUploadPhoto(ImageSource.gallery);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showSnack(String msg, {bool success = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        backgroundColor: success ? _navy : Colors.red.shade600,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
              color: success ? _gold : Colors.transparent, width: 1),
        ),
        margin: const EdgeInsets.all(16),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  GETTERS
  // ══════════════════════════════════════════════════════════════════════════
  String _p(String key, [String fallback = '-']) {
    final v = _personal?[key];
    if (v == null) return fallback;
    final s = v.toString().trim();
    return s.isEmpty ? fallback : s;
  }

  String _e(String key, [String fallback = '-']) {
    final v = _employment?[key];
    if (v == null) return fallback;
    final s = v.toString().trim();
    return s.isEmpty ? fallback : s;
  }

  String get _name => _p('nama', 'Employee');
  String get _nik => _p('nik');
  String get _email => _p('email');
  String get _telp => _p('telp');
  String get _gender {
    final gender = _p('gender');
    if (gender == 'L') {
      return 'Laki-laki';
    } else if (gender == 'P') {
      return 'Perempuan';
    } else {
      return gender.isEmpty ? '-' : gender;
    }
  }

  String get _agama => _p('agama');
  String get _golDarah => _p('golongan_darah');
  String get _statusKawin => _p('status_kawin');

  String get _alamat {
    final address = _personal?['address']?.toString().trim();

    if (address != null && address.isNotEmpty && address != '-') {
      return address;
    }

    final parts = [
      _personal?['alamat_kini1'],
      _personal?['alamat_kini2'],
      _personal?['alamat_kini3'],
    ]
        .map((value) => value?.toString().trim() ?? '')
        .where((value) => value.isNotEmpty && value != '-')
        .toList();

    return parts.isEmpty ? '-' : parts.join(' ');
  }

  String get _joinDate {
    final raw = _p('tglmsk');
    if (raw == '-' || raw.isEmpty) return '-';
    try {
      final dt = DateTime.parse(raw);
      return DateFormat('dd MMM yyyy').format(dt);
    } catch (_) {
      return raw;
    }
  }

  String get _initials {
    final parts = _name.trim().split(RegExp(r'\s+'));
    if (parts.length >= 2 && parts[0].isNotEmpty && parts[1].isNotEmpty) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    if (parts.isNotEmpty && parts[0].isNotEmpty) {
      return parts[0][0].toUpperCase();
    }
    return 'U';
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  SHARED SHEET STYLING (tampilan saja)
  // ══════════════════════════════════════════════════════════════════════════
  BoxDecoration _sheetDecoration() {
    return BoxDecoration(
      color: Colors.white,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      border: Border(top: BorderSide(color: _gold, width: 2)),
    );
  }

  Widget _sheetHandle() {
    return Center(
      child: Container(
        width: 42,
        height: 5,
        decoration: BoxDecoration(
          gradient: _kGoldGradient,
          borderRadius: BorderRadius.circular(10),
        ),
      ),
    );
  }

  Widget _fieldLabel(String text) {
    return Row(
      children: [
        Container(
          width: 3,
          height: 12,
          decoration: BoxDecoration(
            color: _gold,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 7),
        Text(
          text,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.1,
            color: _navy,
          ),
        ),
      ],
    );
  }

  Widget _saveButtonChild() {
    return const Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          'Simpan Perubahan',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.3,
          ),
        ),
        SizedBox(width: 9),
        Icon(Icons.arrow_forward_rounded, size: 18, color: _kGoldLight),
      ],
    );
  }

  ButtonStyle _saveButtonStyle() {
    return ElevatedButton.styleFrom(
      backgroundColor: _navy,
      disabledBackgroundColor: _navy.withOpacity(0.7),
      foregroundColor: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: _gold, width: 1),
      ),
    );
  }

  InputBorder _inputBorder(Color color, [double width = 1]) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(15),
      borderSide: BorderSide(color: color, width: width),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  UPDATE IN PROFILE PAGE
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _showEditPhoneDialog() async {
    final phoneController = TextEditingController(
      text: _telp == '-' ? '' : _telp,
    );

    final formKey = GlobalKey<FormState>();
    bool isSubmittingDialog = false;

    final newPhone = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withOpacity(0.35),
      builder: (sheetContext) {
        Future<void> submitPhone() async {
          if (isSubmittingDialog) return;

          if (!(formKey.currentState?.validate() ?? false)) {
            return;
          }

          final phone = phoneController.text.trim();

          isSubmittingDialog = true;

          // Lepaskan keyboard terlebih dahulu.
          FocusManager.instance.primaryFocus?.unfocus();

          // Beri waktu kepada Flutter Web untuk menyelesaikan
          // perubahan fokus dan koneksi keyboard.
          await Future<void>.delayed(
            const Duration(milliseconds: 250),
          );

          if (!sheetContext.mounted) return;

          Navigator.of(sheetContext).pop(phone);
        }

        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
          ),
          child: Container(
            decoration: _sheetDecoration(),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Drag handle
                      _sheetHandle(),

                      const SizedBox(height: 24),

                      // Header
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Nomor Telepon',
                                  style: TextStyle(
                                    fontSize: 21,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.3,
                                    color: _navy,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Perbarui nomor telepon yang dapat dihubungi.',
                                  style: TextStyle(
                                    fontSize: 13,
                                    height: 1.5,
                                    color: Colors.blueGrey.shade500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Material(
                            color: _kGoldSoft,
                            shape: CircleBorder(
                              side: BorderSide(
                                  color: _gold.withOpacity(0.6)),
                            ),
                            child: IconButton(
                              onPressed: () {
                                Navigator.pop(sheetContext);
                              },
                              icon: const Icon(
                                Icons.close_rounded,
                                size: 19,
                                color: _kGoldDark,
                              ),
                              tooltip: 'Tutup',
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 22),
                      _goldDivider(),
                      const SizedBox(height: 22),

                      // Input label
                      _fieldLabel('PHONE NUMBER'),

                      const SizedBox(height: 10),

                      // Phone input
                      TextFormField(
                        controller: phoneController,
                        autofocus: true,
                        keyboardType: TextInputType.phone,
                        maxLength: 25,
                        textInputAction: TextInputAction.done,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                            RegExp(r'[0-9+\-()\s]'),
                          ),
                        ],
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: _navy,
                          letterSpacing: 0.2,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Contoh: 081234567890',
                          hintStyle: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w400,
                            color: Color(0xFFADB7C5),
                          ),
                          prefixIcon: const Icon(
                            Icons.phone_iphone_rounded,
                            color: _kGoldDark,
                            size: 21,
                          ),
                          counterText: '',
                          filled: true,
                          fillColor: const Color(0xFFF8FAFD),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 18,
                          ),
                          border: _inputBorder(_gold.withOpacity(0.35)),
                          enabledBorder: _inputBorder(_gold.withOpacity(0.35)),
                          focusedBorder: _inputBorder(_gold, 1.6),
                          errorBorder: _inputBorder(const Color(0xFFDC5555)),
                          focusedErrorBorder:
                              _inputBorder(const Color(0xFFDC5555), 1.2),
                        ),
                        validator: (value) {
                          final phone = (value ?? '').trim();

                          if (phone.isEmpty) {
                            return 'Nomor telepon wajib diisi.';
                          }

                          final digits = phone.replaceAll(
                            RegExp(r'\D'),
                            '',
                          );

                          if (digits.length < 8 || digits.length > 15) {
                            return 'Masukkan 8–15 digit nomor telepon.';
                          }

                          return null;
                        },
                        onFieldSubmitted: (_) {
                          submitPhone();
                        },
                      ),

                      const SizedBox(height: 12),

                      // Helper text
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            size: 15,
                            color: _kGoldDark,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              'Pastikan nomor yang dimasukkan aktif dan benar.',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.5,
                                color: Colors.blueGrey.shade400,
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 28),

                      // Save button
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: ElevatedButton(
                          onPressed: () {
                            if (formKey.currentState?.validate() ?? false) {
                              Navigator.pop(
                                sheetContext,
                                phoneController.text.trim(),
                              );
                            }
                          },
                          style: _saveButtonStyle(),
                          child: _saveButtonChild(),
                        ),
                      ),

                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

    // Tunggu agar animasi penutupan bottom sheet selesai.
    await Future<void>.delayed(
      const Duration(milliseconds: 350),
    );

    phoneController.dispose();

    if (newPhone == null || newPhone.isEmpty) {
      return;
    }

    if (newPhone == _telp) {
      return;
    }

    await _saveProfilePhone(newPhone);
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  UPDATE IN PROFILE PAGE
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _showEditPersonalDetailsDialog() async {
    final addressController = TextEditingController(
      text: _alamat == '-' ? '' : _alamat,
    );

    final formKey = GlobalKey<FormState>();

    List<String> optionsWithCurrent(
      List<String> defaults,
      String current,
    ) {
      final result = List<String>.from(defaults);
      final value = current.trim();

      if (value.isNotEmpty &&
          value != '-' &&
          !result.any(
            (item) => item.toLowerCase() == value.toLowerCase(),
          )) {
        result.insert(0, value);
      }

      return result;
    }

    String? selectedOption(
      List<String> options,
      String current,
    ) {
      final value = current.trim();

      if (value.isEmpty || value == '-') return null;

      for (final option in options) {
        if (option.toLowerCase() == value.toLowerCase()) {
          return option;
        }
      }

      return null;
    }

    final genderOptions = optionsWithCurrent(
      ['Laki-laki', 'Perempuan'],
      _gender,
    );

    final religionOptions = optionsWithCurrent(
      [
        'Islam',
        'Kristen',
        'Katolik',
        'Hindu',
        'Buddha',
        'Konghucu',
        'Lainnya',
      ],
      _agama,
    );

    final bloodOptions = optionsWithCurrent(
      [
        'A',
        'B',
        'AB',
        'O',
        'A+',
        'A-',
        'B+',
        'B-',
        'AB+',
        'AB-',
        'O+',
        'O-',
      ],
      _golDarah,
    );

    final maritalOptions = optionsWithCurrent(
      ['Belum Kawin', 'Kawin', 'Tidak Kawin', 'K/0', 'K/1', 'K/3'],
      _statusKawin,
    );

    String? selectedGender = selectedOption(genderOptions, _gender);
    String? selectedReligion = selectedOption(religionOptions, _agama);
    String? selectedBlood = selectedOption(bloodOptions, _golDarah);
    String? selectedMarital = selectedOption(maritalOptions, _statusKawin);

    InputDecoration fieldDecoration(IconData icon) {
      return InputDecoration(
        prefixIcon: Icon(
          icon,
          color: _kGoldDark,
          size: 21,
        ),
        filled: true,
        fillColor: const Color(0xFFF8FAFD),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 17,
        ),
        border: _inputBorder(_gold.withOpacity(0.35)),
        enabledBorder: _inputBorder(_gold.withOpacity(0.35)),
        focusedBorder: _inputBorder(_gold, 1.6),
        errorBorder: _inputBorder(const Color(0xFFDC5555)),
        focusedErrorBorder: _inputBorder(const Color(0xFFDC5555), 1.2),
      );
    }

    Widget dropdownField({
      required String label,
      required String hint,
      required IconData icon,
      required String? value,
      required List<String> options,
      required ValueChanged<String?> onChanged,
    }) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _fieldLabel(label.toUpperCase()),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            value: value,
            isExpanded: true,
            hint: Text(
              hint,
              style: const TextStyle(
                color: Color(0xFFADB7C5),
                fontSize: 14,
              ),
            ),
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: _kGoldDark,
            ),
            decoration: fieldDecoration(icon),
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: _navy,
            ),
            items: options.map((option) {
              return DropdownMenuItem<String>(
                value: option,
                child: Text(
                  option,
                  overflow: TextOverflow.ellipsis,
                ),
              );
            }).toList(),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return '$label wajib dipilih.';
              }
              return null;
            },
            onChanged: onChanged,
          ),
        ],
      );
    }

    bool isSubmitting = false;
    Map<String, String>? updatedDetails;

    try {
      updatedDetails = await showModalBottomSheet<Map<String, String>>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withOpacity(0.35),
        builder: (sheetContext) {
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
            ),
            child: Container(
              decoration: _sheetDecoration(),
              child: SafeArea(
                top: false,
                child: StatefulBuilder(
                  builder: (stateContext, sheetSetState) {
                    Future<void> submitDetails() async {
                      if (isSubmitting) return;

                      if (!(formKey.currentState?.validate() ?? false)) {
                        return;
                      }

                      isSubmitting = true;

                      sheetSetState(() {});

                      final result = <String, String>{
                        'gender': selectedGender!,
                        'agama': selectedReligion!,
                        'golongan_darah': selectedBlood!,
                        'status_kawin': selectedMarital!,
                        'address': addressController.text.trim(),
                      };

                      // Tutup keyboard lebih dahulu untuk menghindari
                      // konflik fokus ketika bottom sheet ditutup.
                      FocusManager.instance.primaryFocus?.unfocus();

                      await Future<void>.delayed(
                        const Duration(milliseconds: 250),
                      );

                      if (!stateContext.mounted) return;

                      Navigator.of(stateContext).pop(result);
                    }

                    return SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(
                        24,
                        12,
                        24,
                        24,
                      ),
                      child: Form(
                        key: formKey,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Drag handle
                            _sheetHandle(),

                            const SizedBox(height: 24),

                            // Header
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'Personal Details',
                                  style: TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w800,
                                    color: _navy,
                                  ),
                                ),
                                IconButton(
                                  onPressed: _savingPersonalDetails
                                      ? null
                                      : _showEditPersonalDetailsDialog,
                                  icon: const Icon(
                                    Icons.edit_rounded,
                                    size: 20,
                                    color: _kGoldDark,
                                  ),
                                  tooltip: 'Edit Personal Details',
                                  style: IconButton.styleFrom(
                                    backgroundColor: _kGoldSoft,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      side: BorderSide(
                                          color: _gold.withOpacity(0.6)),
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 18),
                            _goldDivider(),
                            const SizedBox(height: 22),

                            // Gender
                            dropdownField(
                              label: 'Gender',
                              hint: 'Pilih gender',
                              icon: Icons.wc_rounded,
                              value: selectedGender,
                              options: genderOptions,
                              onChanged: (value) {
                                sheetSetState(() {
                                  selectedGender = value;
                                });
                              },
                            ),

                            const SizedBox(height: 20),

                            // Religion
                            dropdownField(
                              label: 'Religion',
                              hint: 'Pilih agama',
                              icon: Icons.church_rounded,
                              value: selectedReligion,
                              options: religionOptions,
                              onChanged: (value) {
                                sheetSetState(() {
                                  selectedReligion = value;
                                });
                              },
                            ),

                            const SizedBox(height: 20),

                            // Blood type
                            dropdownField(
                              label: 'Blood Type',
                              hint: 'Pilih golongan darah',
                              icon: Icons.bloodtype_rounded,
                              value: selectedBlood,
                              options: bloodOptions,
                              onChanged: (value) {
                                sheetSetState(() {
                                  selectedBlood = value;
                                });
                              },
                            ),

                            const SizedBox(height: 20),

                            // Marital status
                            dropdownField(
                              label: 'Marital Status',
                              hint: 'Pilih status perkawinan',
                              icon: Icons.favorite_rounded,
                              value: selectedMarital,
                              options: maritalOptions,
                              onChanged: (value) {
                                sheetSetState(() {
                                  selectedMarital = value;
                                });
                              },
                            ),

                            const SizedBox(height: 20),

                            // Address: tetap menggunakan TextFormField
                            _fieldLabel('ADDRESS'),

                            const SizedBox(height: 10),

                            TextFormField(
                              controller: addressController,
                              keyboardType: TextInputType.multiline,
                              textInputAction: TextInputAction.newline,
                              maxLines: 3,
                              minLines: 3,
                              maxLength: 150,
                              decoration: fieldDecoration(
                                Icons.home_rounded,
                              ).copyWith(
                                hintText: 'Masukkan alamat lengkap',
                                hintStyle: const TextStyle(
                                  fontSize: 14,
                                  color: Color(0xFFADB7C5),
                                ),
                                alignLabelWithHint: true,
                                counterStyle: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF94A3B8),
                                ),
                              ),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: _navy,
                                height: 1.5,
                              ),
                            ),

                            const SizedBox(height: 14),

                            // Helper text
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.info_outline_rounded,
                                  size: 15,
                                  color: _kGoldDark,
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    'Pastikan informasi personal sudah benar.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      height: 1.5,
                                      color: Colors.blueGrey.shade400,
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 28),

                            // Save button
                            SizedBox(
                              width: double.infinity,
                              height: 52,
                              child: ElevatedButton(
                                onPressed: isSubmitting ? null : submitDetails,
                                style: _saveButtonStyle(),
                                child: isSubmitting
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: _kGoldLight,
                                        ),
                                      )
                                    : _saveButtonChild(),
                              ),
                            ),

                            const SizedBox(height: 8),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          );
        },
      );
    } finally {
      // Beri waktu agar animasi penutupan selesai sebelum
      // controller dibuang.
      await Future<void>.delayed(
        const Duration(milliseconds: 350),
      );

      addressController.dispose();
    }

    if (updatedDetails == null) return;

    await _saveProfilePersonalDetails(updatedDetails);
  }

  Future<void> _saveProfilePersonalDetails(
    Map<String, String> details,
  ) async {
    if (_savingPersonalDetails) return;

    setState(() {
      _savingPersonalDetails = true;
    });

    try {
      final response = await http.post(
        Uri.parse(
          '$_kBaseUrl/api/update_profile_personal_details',
        ),
        headers: {
          'Accept': 'application/json',
        },
        body: {
          'empid': _empid,
          'gender': details['gender']!,
          'agama': details['agama']!,
          'golongan_darah': details['golongan_darah']!,
          'status_kawin': details['status_kawin']!,
          'address': details['address']!,
        },
      ).timeout(const Duration(seconds: 20));

      Map<String, dynamic>? json;

      try {
        json = jsonDecode(response.body) as Map<String, dynamic>;
      } catch (_) {
        json = null;
      }

      if (!mounted) return;

      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          json?['success'] == true) {
        final rawData = json?['data'];

        final savedData = rawData is Map
            ? Map<String, dynamic>.from(rawData)
            : <String, dynamic>{};

        setState(() {
          _personal ??= <String, dynamic>{};

          _personal!['gender'] = savedData['gender'] ?? details['gender'];

          _personal!['agama'] = savedData['agama'] ?? details['agama'];

          _personal!['golongan_darah'] =
              savedData['golongan_darah'] ?? details['golongan_darah'];

          _personal!['status_kawin'] =
              savedData['status_kawin'] ?? details['status_kawin'];

          _personal!['address'] = savedData['address'] ?? details['address'];
        });

        _showSnack(
          'Personal details berhasil diperbarui.',
          success: true,
        );
      } else {
        _showSnack(
          json?['message']?.toString() ?? 'Gagal memperbarui personal details.',
        );
      }
    } catch (e, st) {
      debugPrint(
        '[Profile] update personal details error: $e\n$st',
      );

      if (mounted) {
        _showSnack(
          'Tidak dapat memperbarui personal details.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _savingPersonalDetails = false;
        });
      }
    }
  }

  Future<void> _saveProfilePhone(String phone) async {
    if (_savingPhone) return;

    setState(() {
      _savingPhone = true;
    });

    try {
      final response = await http.post(
        Uri.parse(
          '$_kBaseUrl/api/update_profile_phone',
        ),
        headers: {
          'Accept': 'application/json',
        },
        body: {
          'empid': _empid,
          'telp': phone,
        },
      ).timeout(const Duration(seconds: 20));

      Map<String, dynamic>? json;

      try {
        json = jsonDecode(response.body) as Map<String, dynamic>;
      } catch (_) {
        json = null;
      }

      if (!mounted) return;

      if (response.statusCode == 200 && json?['success'] == true) {
        final data = json?['data'];

        final savedPhone =
            data is Map ? data['telp']?.toString() ?? phone : phone;

        setState(() {
          _personal ??= <String, dynamic>{};
          _personal!['telp'] = savedPhone;
        });

        _showSnack(
          'Nomor telepon berhasil diperbarui.',
          success: true,
        );
      } else {
        _showSnack(
          json?['message']?.toString() ?? 'Gagal memperbarui nomor telepon.',
        );
      }
    } catch (e, st) {
      debugPrint('[Profile] update phone error: $e\n$st');

      if (mounted) {
        _showSnack(
          'Tidak dapat memperbarui nomor telepon.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _savingPhone = false;
        });
      }
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  ANIMATIONS
  // ══════════════════════════════════════════════════════════════════════════
  void _initAnimations() {
    _masterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _avatarPulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat(reverse: true);

    _headerFade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _masterCtrl,
        curve: const Interval(0.0, 0.45, curve: Curves.easeOut),
      ),
    );
    _avatarScale = Tween<double>(begin: 0.6, end: 1.0).animate(
      CurvedAnimation(
        parent: _masterCtrl,
        curve: const Interval(0.15, 0.55, curve: Curves.easeOutBack),
      ),
    );

    _cardFades = List.generate(5, (i) {
      final start = 0.30 + i * 0.10;
      return Tween<double>(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(
          parent: _masterCtrl,
          curve: Interval(start, (start + 0.25).clamp(0.0, 1.0),
              curve: Curves.easeOut),
        ),
      );
    });
    _cardSlides = List.generate(5, (i) {
      final start = 0.30 + i * 0.10;
      return Tween<Offset>(begin: const Offset(0, 0.25), end: Offset.zero)
          .animate(
        CurvedAnimation(
          parent: _masterCtrl,
          curve: Interval(start, (start + 0.28).clamp(0.0, 1.0),
              curve: Curves.easeOutCubic),
        ),
      );
    });

    _masterCtrl.forward();
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  BUILD
  // ══════════════════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _surface,
      body: Stack(
        children: [
          if (_loading)
            const Center(child: CircularProgressIndicator(color: _gold))
          else if (_error != null)
            _buildError()
          else
            _buildContent(),
          Positioned(
            top: MediaQuery.of(context).padding.top + 10,
            left: 16,
            child: FadeTransition(
              opacity: _headerFade,
              child: _BackButton(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: _kGoldSoft,
                shape: BoxShape.circle,
                border: Border.all(color: _gold, width: 1.2),
              ),
              child: const Icon(Icons.cloud_off_rounded,
                  size: 40, color: _kGoldDark),
            ),
            const SizedBox(height: 20),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: _navy,
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: _loadAll,
              icon: const Icon(Icons.refresh_rounded,
                  size: 18, color: _kGoldLight),
              label: const Text('Coba Lagi'),
              style: ElevatedButton.styleFrom(
                backgroundColor: _navy,
                foregroundColor: Colors.white,
                elevation: 0,
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: _gold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent() {
    return CustomScrollView(
      controller: _scroll,
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(child: _buildHero()),

        // ── Stats row ─────────────────────────────────────────────────
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          sliver: SliverToBoxAdapter(
            child: _Animated(
              fade: _cardFades[0],
              slide: _cardSlides[0],
              child: _buildStats(),
            ),
          ),
        ),

        // ── Account Info ──────────────────────────────────────────────
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          sliver: SliverToBoxAdapter(
            child: _Animated(
              fade: _cardFades[1],
              slide: _cardSlides[1],
              child: _SectionCard(
                title: 'Account Info',
                icon: Icons.badge_rounded,
                iconColor: _navy,
                children: [
                  _InfoRow(
                    icon: Icons.person_pin_circle_rounded,
                    label: 'Full Name',
                    value: _name,
                    color: _navy,
                  ),
                  _InfoRow(
                    icon: Icons.fingerprint_rounded,
                    label: 'NIK',
                    value: _nik,
                    color: _success,
                  ),
                  _InfoRow(
                    icon: Icons.email_rounded,
                    label: 'Email',
                    value: _email,
                    color: _warning,
                  ),
                  _InfoRow(
                    icon: Icons.phone_rounded,
                    label: 'Telephone',
                    value: _savingPhone ? 'Menyimpan...' : _telp,
                    color: _accent,
                    isLast: true,
                    onEdit: _savingPhone ? null : _showEditPhoneDialog,
                  ),
                ],
              ),
            ),
          ),
        ),

        // ── Work Details ──────────────────────────────────────────────
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          sliver: SliverToBoxAdapter(
            child: _Animated(
              fade: _cardFades[2],
              slide: _cardSlides[2],
              child: _SectionCard(
                title: 'Work Details',
                icon: Icons.work_rounded,
                iconColor: _accent,
                children: [
                  _InfoRow(
                    icon: Icons.business_rounded,
                    label: 'Company',
                    value: _e('name'),
                    color: _navy,
                  ),
                  _InfoRow(
                    icon: Icons.apartment_rounded,
                    label: 'Department',
                    value: _e('dept_name'),
                    color: _success,
                  ),
                  _InfoRow(
                    icon: Icons.work_history_rounded,
                    label: 'Position',
                    value: _e('jobpositionname'),
                    color: _warning,
                  ),
                  _InfoRow(
                    icon: Icons.military_tech_rounded,
                    label: 'Job Level',
                    value: _e('joblevelname'),
                    color: _accent,
                  ),
                  _InfoRow(
                    icon: Icons.location_city_rounded,
                    label: 'Depo',
                    value: _e('nama_depo'),
                    color: _navy,
                  ),
                  _InfoRow(
                    icon: Icons.event_available_rounded,
                    label: 'Join Date',
                    value: _joinDate,
                    color: _success,
                  ),
                  _InfoRow(
                    icon: Icons.verified_user_rounded,
                    label: 'Status',
                    value: _e('emp_status'),
                    color: _warning,
                    isLast: true,
                  ),
                ],
              ),
            ),
          ),
        ),

        // ── Personal Details ──────────────────────────────────────────
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          sliver: SliverToBoxAdapter(
            child: _Animated(
              fade: _cardFades[3],
              slide: _cardSlides[3],
              child: _SectionCard(
                title: 'Personal Details',
                icon: Icons.person_rounded,
                iconColor: _warning,
                onEdit: _showEditPersonalDetailsDialog,
                isSaving: _savingPersonalDetails,
                children: [
                  _InfoRow(
                    icon: Icons.wc_rounded,
                    label: 'Gender',
                    value: _gender,
                    color: _navy,
                  ),
                  _InfoRow(
                    icon: Icons.church_rounded,
                    label: 'Religion',
                    value: _agama,
                    color: _accent,
                  ),
                  _InfoRow(
                    icon: Icons.bloodtype_rounded,
                    label: 'Blood Type',
                    value: _golDarah,
                    color: _success,
                  ),
                  _InfoRow(
                    icon: Icons.favorite_rounded,
                    label: 'Marital Status',
                    value: _statusKawin,
                    color: _warning,
                  ),
                  _InfoRow(
                    icon: Icons.home_rounded,
                    label: 'Address',
                    value: _alamat,
                    color: _navy,
                    isLast: true,
                  ),
                ],
              ),
            ),
          ),
        ),

        // ── Logout ────────────────────────────────────────────────────
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          sliver: SliverToBoxAdapter(
            child: _Animated(
              fade: _cardFades[4],
              slide: _cardSlides[4],
              child: _LogoutButton(onTap: _confirmLogout),
            ),
          ),
        ),

        // ── Footer ────────────────────────────────────────────────────
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 50),
          sliver: SliverToBoxAdapter(
            child: FadeTransition(
              opacity: _cardFades[4],
              child: Column(
                children: [
                  _goldDivider(
                      margin: const EdgeInsets.symmetric(horizontal: 60)),
                  const SizedBox(height: 12),
                  const Center(
                    child: Text(
                      'GMT Attendance • v1.0.0',
                      style: TextStyle(
                        fontSize: 11,
                        color: _kGoldDark,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  HERO
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildHero() {
    return AnimatedBuilder(
      animation: Listenable.merge([_masterCtrl, _avatarPulse]),
      builder: (context, _) {
        return FadeTransition(
          opacity: _headerFade,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // Diagonal clip background
              ClipPath(
                clipper: _DiagonalClipper(),
                child: Container(
                  height: 260,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [_navyDeep, _navy, Color(0xFF1F5FBF)],
                      stops: [0.0, 0.55, 1.0],
                    ),
                  ),
                  child: Stack(
                    children: [
                      Positioned(
                        top: -40,
                        right: -40,
                        child: Container(
                          width: 180,
                          height: 180,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _gold.withOpacity(0.25),
                              width: 1,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 20,
                        right: 60,
                        child: Container(
                          width: 90,
                          height: 90,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _gold.withOpacity(0.18),
                              width: 1,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: 60,
                        left: -30,
                        child: Container(
                          width: 120,
                          height: 120,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withOpacity(0.03),
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: CustomPaint(painter: _DotGridPainter()),
                      ),
                      // Garis gold di tepi diagonal
                      Positioned.fill(
                        child: CustomPaint(painter: _GoldEdgePainter()),
                      ),
                    ],
                  ),
                ),
              ),

              // Text + avatar content
              Positioned(
                top: MediaQuery.of(context).padding.top + 56,
                left: 0,
                right: 0,
                child: Column(
                  children: [
                    ScaleTransition(
                      scale: _avatarScale,
                      child: Stack(
                        alignment: Alignment.center,
                        clipBehavior: Clip.none,
                        children: [
                          // Pulsing ring
                          Transform.scale(
                            scale: 0.92 + (_avatarPulse.value * 0.08),
                            child: Container(
                              width: 100,
                              height: 100,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: _gold.withOpacity(
                                      0.5 - _avatarPulse.value * 0.2),
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                          // Gold outer ring
                          Container(
                            width: 88,
                            height: 88,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: _gold, width: 2.5),
                              boxShadow: [
                                BoxShadow(
                                  color: _gold.withOpacity(0.3),
                                  blurRadius: 16,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                          ),
                          // ── Avatar circle with photo ─────────────────
                          Container(
                            width: 80,
                            height: 80,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Color(0xFF1F5FBF),
                                  Color(0xFF0A2351),
                                ],
                              ),
                              image: _profileImageBytes != null
                                  ? DecorationImage(
                                      image: MemoryImage(_profileImageBytes!),
                                      fit: BoxFit.cover,
                                    )
                                  : null,
                            ),
                            child: _profileImageBytes == null
                                ? Center(
                                    child: Text(
                                      _initials,
                                      style: const TextStyle(
                                        fontSize: 28,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                        letterSpacing: 1,
                                      ),
                                    ),
                                  )
                                : null,
                          ),
                          // Online badge
                          Positioned(
                            bottom: 4,
                            right: 4,
                            child: Container(
                              width: 16,
                              height: 16,
                              decoration: BoxDecoration(
                                color: _success,
                                shape: BoxShape.circle,
                                border:
                                    Border.all(color: Colors.white, width: 2),
                              ),
                            ),
                          ),
                          // ── Edit photo button ─────────────────────────
                          Positioned(
                            top: -2,
                            right: -2,
                            child: GestureDetector(
                              onTap: _showPhotoSourceSheet,
                              child: Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: _gold, width: 2),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.15),
                                      blurRadius: 6,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: _uploadingPhoto
                                    ? const Padding(
                                        padding: EdgeInsets.all(7),
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          valueColor:
                                              AlwaysStoppedAnimation(_gold),
                                        ),
                                      )
                                    : const Icon(
                                        Icons.photo_camera_rounded,
                                        size: 14,
                                        color: _navy,
                                      ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      _name,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.10),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: _gold.withOpacity(0.8),
                          width: 1,
                        ),
                      ),
                      child: Text(
                        _e('jobpositionname', 'Employee'),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _kGoldLight,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              SizedBox(height: 260 + 16),
            ],
          ),
        );
      },
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  STATS (dummy)
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildStats() {
    return Transform.translate(
      offset: const Offset(0, -20),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: _luxCard(radius: 22),
        child: Row(
          children: [
            _StatCell(
              value: '-',
              label: 'Hadir',
              color: _success,
              icon: CupertinoIcons.checkmark_circle_fill,
            ),
            _StatDivider(),
            _StatCell(
              value: '-',
              label: 'Cuti',
              color: _warning,
              icon: CupertinoIcons.calendar_badge_minus,
            ),
            _StatDivider(),
            _StatCell(
              value: '-',
              label: 'Lembur',
              color: _accent,
              icon: CupertinoIcons.timer_fill,
            ),
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  LOGOUT
  // ══════════════════════════════════════════════════════════════════════════
  void _confirmLogout() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(top: BorderSide(color: _gold, width: 2)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 5,
              decoration: BoxDecoration(
                gradient: _kGoldGradient,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(height: 24),
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: _kGoldSoft,
                shape: BoxShape.circle,
                border: Border.all(color: _gold, width: 1.2),
              ),
              child: const Icon(Icons.logout_rounded,
                  color: _kGoldDark, size: 28),
            ),
            const SizedBox(height: 16),
            const Text('Log Out?',
                style: TextStyle(
                    fontSize: 20, fontWeight: FontWeight.w800, color: _navy)),
            const SizedBox(height: 8),
            Text(
              'Anda akan keluar dari akun ini.\nData akan tetap tersimpan.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: Colors.grey.shade600,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 28),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      side: BorderSide(color: _gold.withOpacity(0.8)),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text(
                      'Batal',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: _navy,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () async {
                      Navigator.pop(context);
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.clear();
                      if (context.mounted) {
                        Navigator.of(context).pushAndRemoveUntil(
                          PageRouteBuilder(
                            pageBuilder: (_, animation, __) =>
                                const WelcomePage(),
                            transitionsBuilder: (_, animation, __, child) =>
                                FadeTransition(
                              opacity: CurvedAnimation(
                                  parent: animation, curve: Curves.easeOut),
                              child: child,
                            ),
                            transitionDuration:
                                const Duration(milliseconds: 700),
                          ),
                          (route) => false,
                        );
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red.shade500,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                      elevation: 0,
                    ),
                    child: const Text(
                      'Log Out',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Sub-widgets
// ─────────────────────────────────────────────────────────────────────────────

class _Animated extends StatelessWidget {
  final Animation<double> fade;
  final Animation<Offset> slide;
  final Widget child;
  const _Animated(
      {required this.fade, required this.slide, required this.child});

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: fade,
      child: SlideTransition(position: slide, child: child),
    );
  }
}

class _BackButton extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const HomePage()),
          (route) => false,
        );
      },
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.14),
          shape: BoxShape.circle,
          border: Border.all(color: _kGoldC.withOpacity(0.8), width: 1.2),
        ),
        child: const Icon(Icons.arrow_back_rounded,
            color: _kGoldLight, size: 18),
      ),
    );
  }
}

// ── Stat cell ─────────────────────────────────────────────────────────────────
class _StatCell extends StatelessWidget {
  final String value, label;
  final Color color;
  final IconData icon;
  const _StatCell({
    required this.value,
    required this.label,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF0A2351), Color(0xFF1F5FBF)],
              ),
              shape: BoxShape.circle,
              border: Border.all(color: _kGoldC, width: 1.3),
            ),
            child: Icon(icon, color: _kGoldLight, size: 20),
          ),
          const SizedBox(height: 8),
          Text(value,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0A2351),
              )),
          const SizedBox(height: 2),
          Text(label,
              style: const TextStyle(
                fontSize: 11,
                color: Color(0xFF7683A0),
                fontWeight: FontWeight.w600,
              )),
        ],
      ),
    );
  }
}

class _StatDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1.5,
      height: 56,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _kGoldC.withOpacity(0.0),
            _kGoldC,
            _kGoldC.withOpacity(0.0),
          ],
        ),
      ),
    );
  }
}

// ── Section card ──────────────────────────────────────────────────────────────
class _SectionCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color iconColor;
  final List<Widget> children;
  final VoidCallback? onEdit;
  final bool isSaving;
  const _SectionCard({
    required this.title,
    required this.icon,
    required this.iconColor,
    required this.children,
    this.onEdit,
    this.isSaving = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: _luxCard(radius: 22),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(21),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Aksen gold di bagian atas kartu
            Container(
              height: 3,
              decoration: const BoxDecoration(gradient: _kGoldGradient),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF0A2351), Color(0xFF1F5FBF)],
                      ),
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: _kGoldC, width: 1.1),
                    ),
                    child: Icon(icon, color: _kGoldLight, size: 17),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
                        color: Color(0xFF0A2351),
                      ),
                    ),
                  ),
                  if (isSaving)
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: _kGoldSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: _kGoldC,
                          ),
                        ),
                      ),
                    )
                  else if (onEdit != null)
                    IconButton(
                      onPressed: onEdit,
                      tooltip: 'Edit $title',
                      icon: const Icon(
                        Icons.edit_rounded,
                        size: 18,
                        color: _kGoldDark,
                      ),
                      style: IconButton.styleFrom(
                        backgroundColor: _kGoldSoft,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: _kGoldC.withOpacity(0.6)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            _goldDivider(margin: const EdgeInsets.symmetric(horizontal: 16)),
            ...children,
          ],
        ),
      ),
    );
  }
}

// ── Info row ──────────────────────────────────────────────────────────────────
class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label, value;
  final Color color;
  final bool isLast;
  final VoidCallback? onEdit;
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    this.isLast = false,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: _kGoldSoft,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: _kGoldC.withOpacity(0.55)),
                ),
                child: Icon(icon, color: const Color(0xFF0A2351), size: 17),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF7683A0),
                          fontWeight: FontWeight.w600,
                        )),
                    const SizedBox(height: 2),
                    Text(
                      value,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F1D3A),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (onEdit != null) ...[
                GestureDetector(
                  onTap: onEdit,
                  child: const Icon(
                    Icons.edit_rounded,
                    size: 16,
                    color: _kGoldDark,
                  ),
                ),
                const SizedBox(width: 12)
              ],
              GestureDetector(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: value));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('$label disalin'),
                      behavior: SnackBarBehavior.floating,
                      backgroundColor: const Color(0xFF0A2351),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: _kGoldC),
                      ),
                      duration: const Duration(seconds: 1),
                    ),
                  );
                },
                child: Icon(Icons.copy_rounded,
                    size: 14, color: Colors.grey.shade400),
              ),
            ],
          ),
        ),
        if (!isLast)
          Divider(
            color: _kGoldC.withOpacity(0.25),
            height: 1,
            indent: 64,
            endIndent: 16,
          ),
      ],
    );
  }
}

// ── Photo source tile (bottom sheet) ─────────────────────────────────────────
class _PhotoSourceTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _PhotoSourceTile({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _kGoldC.withOpacity(0.45)),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [color, const Color(0xFF1F5FBF)],
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _kGoldC),
              ),
              child: Icon(icon, color: _kGoldLight, size: 18),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0A2351),
                ),
              ),
            ),
            const Icon(Icons.chevron_right_rounded,
                color: _kGoldDark, size: 20),
          ],
        ),
      ),
    );
  }
}

// ── Logout button ─────────────────────────────────────────────────────────────
class _LogoutButton extends StatefulWidget {
  final VoidCallback onTap;
  const _LogoutButton({required this.onTap});

  @override
  State<_LogoutButton> createState() => _LogoutButtonState();
}

class _LogoutButtonState extends State<_LogoutButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 100),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.red.shade300, width: 1.4),
            boxShadow: [
              BoxShadow(
                color: Colors.red.withOpacity(0.08),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.logout_rounded, color: Colors.red.shade500, size: 18),
              const SizedBox(width: 8),
              Text('Log Out',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.3,
                      color: Colors.red.shade500)),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Custom painters
// ─────────────────────────────────────────────────────────────────────────────

class _DiagonalClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final path = Path();
    path.lineTo(0, size.height - 50);
    path.lineTo(size.width, size.height);
    path.lineTo(size.width, 0);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(_) => false;
}

class _DotGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.white.withOpacity(0.06);
    const spacing = 24.0;
    for (double x = 0; x < size.width; x += spacing) {
      for (double y = 0; y < size.height; y += spacing) {
        canvas.drawCircle(Offset(x, y), 1.5, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_) => false;
}

/// Garis gold tipis mengikuti tepi diagonal hero.
class _GoldEdgePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..shader = const LinearGradient(
        colors: [_kGoldDark, _kGoldC, _kGoldLight, _kGoldC],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5;
    canvas.drawLine(
      Offset(0, size.height - 50),
      Offset(size.width, size.height),
      paint,
    );
  }

  @override
  bool shouldRepaint(_) => false;
}