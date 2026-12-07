import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'transcuti.dart';
import 'dart:io'; // untuk File(path).readAsBytes()
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';
// ============================================================
// PAGE
// ============================================================

class TimeOffPage extends StatefulWidget {
  const TimeOffPage({super.key});

  @override
  State<TimeOffPage> createState() => _TimeOffPageState();
}

class _TimeOffPageState extends State<TimeOffPage> {
  // ============================================================
  // CONSTANTS
  // ============================================================

  static const String baseUrl = 'http://localhost:8000/api';

  // Palet LUXURY: putih • biru • gold
  static const Color kNavy = Color(0xFF0A2351);
  static const Color kRoyal = Color(0xFF1F5FBF);
  static const Color kBackground = Color(0xFFF7F9FD);
  static const Color kFieldBg = Color(0xFFF8FAFD);
  static const Color kTextPrimary = Color(0xFF0F1D3A);

  static const Color kGold = Color(0xFFC9A24B);
  static const Color kGoldLight = Color(0xFFF1DDA3);
  static const Color kGoldDark = Color(0xFF9B7A2A);
  static const Color kGoldSoft = Color(0xFFFBF5E4);

  static const LinearGradient kGoldGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [kGoldDark, kGold, kGoldLight, kGold],
  );

  static const LinearGradient kNavyGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [kNavy, Color(0xFF123A82), kRoyal],
    stops: [0.0, 0.55, 1.0],
  );

  static const List<String> _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  static const List<String> _monthsShort = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  // ============================================================
  // STATE — User
  // ============================================================

  String _employeeId = '';

  // ============================================================
  // STATE — Leave Balance
  // ============================================================

  double _remainingBalance = 0;
  int _balanceYear = DateTime.now().year;
  bool _isLoadingBalance = true;
  String? _balanceError;

  // ============================================================
  // STATE — History
  // ============================================================

  int _selectedMonth = DateTime.now().month;
  int _selectedYear = DateTime.now().year;

  List<Map<String, dynamic>> _historyList = [];
  bool _isLoadingHistory = false;
  String? _historyError;

  // ============================================================
  // STATE — Cancel Time-Off
  // ============================================================
  String? _cancellingTimeOffId;
  final Map<String, Future<List<String>>> _timeOffAttachmentNamesCache = {};

  // ============================================================
  // PREVIEW ATTACHMENT
  // ============================================================
  bool _isLoadingAttachmentPreview = false;

  // ============================================================
  // DETAIL APPROVAL CUTI
  // ============================================================
  final Set<String> _expandedHistoryIds = {};

  // ============================================================
  // STATE — Time-Off Form
  // ============================================================

  Map<String, dynamic>? _selectedTimeOffType;
  List<Map<String, dynamic>> _timeOffTypes = [];
  bool _isLoadingTimeOffTypes = false;
  String? _timeOffTypeError;

  /// ✅ Single date — bukan range lagi
  DateTime? _selectedDate;

  final TextEditingController _reasonController = TextEditingController();

  List<PlatformFile?> _selectedAttachments =
      List<PlatformFile?>.filled(3, null);

  bool _isSubmittingTimeOff = false;

  /// Guard tambahan di level instance — mencegah dobel submit walaupun
  /// setState belum sempat render tombol disabled.
  bool _submitInFlight = false;

  // ============================================================
  // LIFECYCLE
  // ============================================================

  @override
  void initState() {
    super.initState();
    _initialLoad();
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _initialLoad() async {
    await _loadLeaveBalance();
    await Future.wait([
      _loadHistory(),
      _loadTimeOffTypes(),
    ]);
  }

  // ============================================================
  // PARSING HELPERS
  // ============================================================

  List<Map<String, dynamic>> _parseDataList(dynamic raw) {
    if (raw == null) return [];

    List<Map<String, dynamic>> result = [];

    if (raw is List) {
      result = raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } else if (raw is Map) {
      if (raw['data'] is List) {
        result = (raw['data'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      } else if (raw['items'] is List) {
        result = (raw['items'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      } else {
        result = [Map<String, dynamic>.from(raw)];
      }
    }

    result = result.where((e) => e.isNotEmpty).toList();

    // ✅ Filter: hanya pertahankan item yang punya info untuk ditampilkan
    result = result.where((item) {
      final name =
          (item['timeoffname'] ?? item['timeoff_name'] ?? '').toString().trim();
      final start =
          (item['date_start'] ?? item['datestart'] ?? '').toString().trim();
      final end = (item['date_end'] ?? item['dateend'] ?? '').toString().trim();

      final hasName = name.isNotEmpty && name != '-' && name != '--';
      final hasDate = (start.isNotEmpty && start != '-' && start != '--') ||
          (end.isNotEmpty && end != '-' && end != '--');

      return hasName || hasDate;
    }).toList();

    // ✅ DEDUPLIKASI — buang item dengan identitas yang sama.
    // Pakai beberapa kunci berurutan supaya tetap jalan walaupun API
    // mengirim id dengan nama berbeda (id / timeoff_id / dsb).
    final seen = <String>{};
    result = result.where((item) {
      final id =
          (item['id'] ?? item['timeoff_id'] ?? item['timeoffdata_id'] ?? '')
              .toString()
              .trim();

      String key;

      if (id.isNotEmpty) {
        key = 'id::$id';
      } else {
        // Fallback: kombinasi field yang paling unik
        final name =
            (item['timeoffname'] ?? item['timeoff_name'] ?? '').toString();
        final start =
            (item['date_start'] ?? item['datestart'] ?? '').toString();
        final end = (item['date_end'] ?? item['dateend'] ?? '').toString();
        final reason = (item['reason'] ?? '').toString();
        final created = (item['created_date'] ??
                item['createddate'] ??
                item['createddate'] ??
                '')
            .toString();

        key = 'fb::$name|$start|$end|$reason|$created';
      }

      if (seen.contains(key)) return false;
      seen.add(key);
      return true;
    }).toList();

    return result;
  }

  Map<String, dynamic>? _parseDataMap(dynamic raw) {
    if (raw == null) return null;
    if (raw is Map) {
      if (raw['data'] is Map) {
        return Map<String, dynamic>.from(raw['data'] as Map);
      }
      return Map<String, dynamic>.from(raw);
    }
    return null;
  }

  // ============================================================
  // API — LEAVE BALANCE
  // ============================================================

  Future<void> _loadLeaveBalance() async {
    if (!mounted) return;

    setState(() {
      _isLoadingBalance = true;
      _balanceError = null;
    });

    try {
      final prefs = await SharedPreferences.getInstance();
      final employeeId = prefs.getString('empid') ?? '';

      if (employeeId.isEmpty) {
        throw Exception('Employee ID tidak ditemukan.');
      }

      final uri = Uri.parse('$baseUrl/my-leave-balance').replace(
        queryParameters: {'employeeid': employeeId},
      );

      final response = await http.get(
        uri,
        headers: const {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
      );

      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }

      final decoded = jsonDecode(response.body);
      if (decoded['success'] != true) {
        throw Exception(decoded['message'] ?? 'Gagal mengambil saldo cuti.');
      }

      final data = _parseDataMap(decoded['data']) ?? {};
      final remaining = double.tryParse(
            data['remaining_balance']?.toString() ?? '0',
          ) ??
          0;

      if (!mounted) return;

      setState(() {
        _employeeId = employeeId;
        _balanceYear =
            int.tryParse(data['year']?.toString() ?? '') ?? DateTime.now().year;
        _remainingBalance = remaining;
        _isLoadingBalance = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingBalance = false;
        _balanceError = e.toString();
      });
    }
  }

  // ============================================================
  // API — HISTORY
  // ============================================================

  Future<void> _loadHistory() async {
    if (_employeeId.isEmpty) return;

    setState(() {
      _isLoadingHistory = true;
      _historyError = null;
    });

    try {
      final uri = Uri.parse('$baseUrl/my-timeoff-history').replace(
        queryParameters: {
          'employeeid': _employeeId,
          'month': _selectedMonth.toString(),
          'year': _selectedYear.toString(),
        },
      );

      final response = await http.get(uri);

      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }

      final json = jsonDecode(response.body);
      if (json['success'] != true) {
        throw Exception(
            json['message']?.toString() ?? 'Gagal mengambil riwayat');
      }
      final parsed = _parseDataList(json['data']);
      // Urutkan pengajuan terbaru ke paling atas.
      parsed.sort((a, b) {
        final dateA = DateTime.tryParse(
          (a['created_date'] ?? a['createddate'] ?? '').toString(),
        );
        final dateB = DateTime.tryParse(
          (b['created_date'] ?? b['createddate'] ?? '').toString(),
        );
        // Tanggal lebih baru diletakkan lebih dahulu.
        if (dateA != null && dateB != null) {
          final dateComparison = dateB.compareTo(dateA);
          if (dateComparison != 0) {
            return dateComparison;
          }
        } else if (dateA != null) {
          return -1;
        } else if (dateB != null) {
          return 1;
        }
        // Jika tanggal sama, ID lebih besar diletakkan lebih dahulu.
        final idA = int.tryParse((a['id'] ?? '0').toString()) ?? 0;
        final idB = int.tryParse((b['id'] ?? '0').toString()) ?? 0;
        return idB.compareTo(idA);
      });

      if (!mounted) return;
      setState(() {
        _historyList = parsed;
        _isLoadingHistory = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _historyError = e.toString();
        _isLoadingHistory = false;
        _historyList = [];
      });
    }
  }

  // ============================================================
  // API — TIME-OFF TYPES
  // ============================================================

  Future<void> _loadTimeOffTypes() async {
    if (!mounted) return;

    setState(() {
      _isLoadingTimeOffTypes = true;
      _timeOffTypeError = null;
    });

    try {
      final uri = Uri.parse('$baseUrl/timeoff-types');

      final response = await http.get(
        uri,
        headers: const {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
      );

      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }

      final decoded = jsonDecode(response.body);
      if (decoded['success'] != true) {
        throw Exception(
          decoded['message']?.toString() ?? 'Gagal mengambil jenis time-off.',
        );
      }

      final parsed = _parseDataList(decoded['data']);

      if (!mounted) return;
      setState(() {
        _timeOffTypes = parsed;
        _isLoadingTimeOffTypes = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _timeOffTypes = [];
        _isLoadingTimeOffTypes = false;
        _timeOffTypeError = e.toString();
      });
    }
  }

  List<Map<String, dynamic>> get _availableTimeOffTypes {
    if (_remainingBalance >= 0) {
      return _timeOffTypes;
    }

    return _timeOffTypes.where((item) {
      final name = (item['timeoffname'] ?? '')
          .toString()
          .toLowerCase()
          .replaceAll('/ti', '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

      return name != 'cuti karyawan tahunan' &&
          name != 'cuti management tahunan';
    }).toList();
  }

  // ============================================================
  // API — SUBMIT TIME-OFF
  // ============================================================

  /// Dipanggil dari tombol. Guard ganda:
  /// 1. `_submitInFlight` (instance flag) — mencegah dobel tap sebelum render.
  /// 2. `_isSubmittingTimeOff` — untuk state UI.
  Future<void> _submitTimeOff(StateSetter setSheetState) async {
    if (_submitInFlight) return;

    // ✅ Set flag SEBELUM validasi — kalau tidak valid tetap reset.
    _submitInFlight = true;
    setSheetState(() => _isSubmittingTimeOff = true);

    if (!_validateForm()) {
      _submitInFlight = false;
      setSheetState(() => _isSubmittingTimeOff = false);
      return;
    }

    final now = DateTime.now();
    final selectedDate = _selectedDate!;

    // Expired = akhir hari dari tanggal yang dipilih
    final expiredDate = DateTime(
      selectedDate.year,
      selectedDate.month,
      selectedDate.day,
      23,
      59,
      59,
    );

    try {
      final body = {
        'empid': _employeeId,
        'timeoffid': _selectedTimeOffType!['id'],
        // ✅ Kirim single date — datestart == dateend
        'datestart': _formatApiDate(selectedDate),
        'dateend': _formatApiDate(selectedDate),
        'intime': null,
        'outtime': null,
        'reason': _reasonController.text.trim(),
        'createdby': null,
        'createddate': _formatApiDate(now),
        'requesttime': _formatApiDateTime(now),
        'expiredtime': _formatApiDateTime(expiredDate),
        'attachment1': await _encodeAttachment(_selectedAttachments[0]),
        'attachment2': await _encodeAttachment(_selectedAttachments[1]),
        'attachment3': await _encodeAttachment(_selectedAttachments[2]),
      };

      final response = await http.post(
        Uri.parse('$baseUrl/attcreatetimeoffdata'),
        headers: const {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode(body),
      );

      final responseData = jsonDecode(response.body);

      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          responseData['success'] == true) {
        if (!mounted) return;
// Tutup popup pengajuan.
        Navigator.of(context).pop();
// Arahkan filter ke bulan dan tahun pengajuan yang baru.
        setState(() {
          _selectedMonth = selectedDate.month;
          _selectedYear = selectedDate.year;
        });
        _resetForm();
        // Refresh data setelah filter diperbarui.
        await Future.wait([
          _loadLeaveBalance(),
          _loadHistory(),
        ]);
        _snack('Pengajuan Time-Off berhasil dikirim.');
      } else {
        throw Exception(
            responseData['message'] ?? 'Gagal mengajukan Time-Off.');
      }
    } catch (e) {
      if (mounted) {
        setSheetState(() => _isSubmittingTimeOff = false);
        _submitInFlight = false;
        _snack('Gagal mengajukan Time-Off: $e');
      }
    }
  }

  Future<void> _showAttachmentPreview(String requestId) async {
    if (_isLoadingAttachmentPreview) return;

    setState(() {
      _isLoadingAttachmentPreview = true;
    });

    try {
      // 1. Ambil daftar filename dari cache/API
      final filenames =
          (await _getTimeOffAttachmentFilenames(requestId)).toSet().toList();

      if (filenames.isEmpty) {
        _snack('Pengajuan ini tidak memiliki attachment.');
        return;
      }

      // 2. Ambil isi setiap file
      final attachments = <Map<String, dynamic>>[];

      for (final filename in filenames) {
        final fileUri = Uri.parse(
          '$baseUrl/new_gettimeoffattachmentfile',
        ).replace(
          queryParameters: {
            'filename': filename,
          },
        );

        final fileResponse = await http.get(
          fileUri,
          headers: const {
            'Accept': 'application/json',
          },
        );

        if (fileResponse.statusCode != 200) {
          continue;
        }

        final fileDecoded = jsonDecode(fileResponse.body);

        if (fileDecoded is! Map || fileDecoded['success'] != true) {
          continue;
        }

        final base64Data = fileDecoded['data']?.toString() ?? '';

        if (base64Data.isEmpty) continue;

        final extension = filename.split('.').last.toLowerCase();

        attachments.add({
          'filename': filename,
          'extension': extension,
          'bytes': base64Decode(
            base64Data.replaceAll(RegExp(r'\s'), ''),
          ),
        });
      }

      if (attachments.isEmpty) {
        throw Exception('Tidak ada file attachment yang dapat dibuka.');
      }

      if (!mounted) return;

      // 3. Tampilkan popup
      await _showAttachmentPreviewDialog(attachments);
    } catch (e) {
      if (!mounted) return;

      _snack('Gagal membuka attachment: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingAttachmentPreview = false;
        });
      }
    }
  }

  Future<List<String>> _getTimeOffAttachmentFilenames(
    String requestId,
  ) {
    return _timeOffAttachmentNamesCache.putIfAbsent(
      requestId,
      () async {
        final uri = Uri.parse(
          '$baseUrl/new_gettimeoffattachment',
        ).replace(
          queryParameters: {
            'id': requestId,
          },
        );

        final response = await http.get(
          uri,
          headers: const {
            'Accept': 'application/json',
          },
        );

        if (response.statusCode != 200) {
          throw Exception('HTTP ${response.statusCode}');
        }

        final decoded = jsonDecode(response.body);

        if (decoded is! Map || decoded['success'] != true) {
          throw Exception('Gagal mengambil daftar attachment.');
        }

        final rawData = decoded['data'];

        final records = rawData is List
            ? rawData.whereType<Map>().toList()
            : rawData is Map
                ? [rawData]
                : [];

        final filenames = <String>[];

        for (int i = 0; i < records.length; i++) {
          final record = records[i];
          if (record['isactive'] != null &&
              record['isactive'].toString() != '1') {
            continue;
          }

          for (final field in [
            'attachment1',
            'attachment2',
            'attachment3',
          ]) {
            final filename = record[field]?.toString().trim() ?? '';
            if (filename.isNotEmpty && filename.toLowerCase() != 'null') {
              filenames.add(filename);
            }
          }
        }
        final uniqueFilenames = filenames.toSet().toList();
        return uniqueFilenames;
      },
    );
  }

  Future<void> _showAttachmentPreviewDialog(
    List<Map<String, dynamic>> attachments,
  ) async {
    final pageController = PageController();
    int currentPage = 0;

    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (dialogContext, setDialogState) {
              final currentFile = attachments[currentPage];

              return Dialog(
                backgroundColor: Colors.white,
                insetPadding: const EdgeInsets.all(16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                child: SizedBox(
                  height: MediaQuery.of(dialogContext).size.height * 0.72,
                  child: Column(
                    children: [
                      // HEADER
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: const BoxDecoration(
                          color: kNavy,
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(20),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.attach_file_rounded,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Preview Attachment',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: () => Navigator.pop(dialogContext),
                              icon: const Icon(
                                Icons.close_rounded,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // PREVIEW FILE
                      Expanded(
                        child: PageView.builder(
                          controller: pageController,
                          itemCount: attachments.length,
                          onPageChanged: (index) {
                            setDialogState(() {
                              currentPage = index;
                            });
                          },
                          itemBuilder: (context, index) {
                            final file = attachments[index];
                            final extension = file['extension'];
                            final bytes = file['bytes'];

                            if (['jpg', 'jpeg', 'png'].contains(extension)) {
                              return Padding(
                                padding: const EdgeInsets.all(12),
                                child: InteractiveViewer(
                                  minScale: 0.8,
                                  maxScale: 4,
                                  child: Center(
                                    child: Image.memory(
                                      bytes,
                                      fit: BoxFit.contain,
                                    ),
                                  ),
                                ),
                              );
                            }

                            if (extension == 'pdf') {
                              return SfPdfViewer.memory(bytes);
                            }

                            return const Center(
                              child: Text(
                                'Format file tidak didukung.',
                              ),
                            );
                          },
                        ),
                      ),

                      // FILE NAME
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                        ),
                        child: Text(
                          currentFile['filename'],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ),

                      // PAGE NAVIGATION
                      if (attachments.length > 1)
                        Padding(
                          padding: const EdgeInsets.only(
                            top: 4,
                            bottom: 8,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                onPressed: currentPage > 0
                                    ? () => pageController.previousPage(
                                          duration: const Duration(
                                            milliseconds: 250,
                                          ),
                                          curve: Curves.easeInOut,
                                        )
                                    : null,
                                icon: const Icon(
                                  Icons.chevron_left_rounded,
                                ),
                                color: kNavy,
                              ),
                              Text(
                                '${currentPage + 1} / ${attachments.length}',
                                style: const TextStyle(
                                  color: kNavy,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              IconButton(
                                onPressed: currentPage < attachments.length - 1
                                    ? () => pageController.nextPage(
                                          duration: const Duration(
                                            milliseconds: 250,
                                          ),
                                          curve: Curves.easeInOut,
                                        )
                                    : null,
                                icon: const Icon(
                                  Icons.chevron_right_rounded,
                                ),
                                color: kNavy,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      );
    } finally {
      pageController.dispose();
    }
  }

  Future<void> _confirmRequestCancelDinas(
    Map<String, dynamic> item,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Pembatalan Perjalanan Dinas'),
          content: const Text(
            'Apakah kamu yakin ingin mengajukan '
            'Pembatalan Perjalanan Dinas? '
            'Permintaan ini akan dibuat sebagai pengajuan baru '
            'dan memerlukan approval.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Kembali'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
              ),
              child: const Text('Ya, Lanjutkan'),
            ),
          ],
        );
      },
    );

    if (confirmed == true && mounted) {
      await _requestCancelDinas(item);
    }
  }

  Future<void> _requestCancelDinas(
    Map<String, dynamic> item,
  ) async {
    final requestId = (item['id'] ?? '').toString();

    if (requestId.isEmpty || _employeeId.isEmpty) {
      _snack('Data pengajuan tidak ditemukan.');
      return;
    }

    final startDate = DateTime.tryParse(
      (item['date_start'] ?? '').toString(),
    );

    final endDate = DateTime.tryParse(
      (item['date_end'] ?? '').toString(),
    );

    if (startDate == null || endDate == null) {
      _snack('Tanggal Perjalanan Dinas tidak valid.');
      return;
    }

    setState(() {
      _cancellingTimeOffId = requestId;
    });

    try {
      final now = DateTime.now();

      final body = {
        'empid': _employeeId,
        'datestart': _formatApiDate(startDate),
        'dateend': _formatApiDate(endDate),

        // ID Time-Off asal yang ingin dibatalkan.
        'reason': requestId,

        'createdby': 'SYSTEM',
        'createddate': _formatApiDate(now),
      };

      debugPrint('REQUEST CANCEL DINAS BODY: $body');

      final response = await http.post(
        Uri.parse('$baseUrl/request-cancel-dinas'),
        headers: const {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode(body),
      );

      debugPrint('REQUEST CANCEL DINAS STATUS: ${response.statusCode}');
      debugPrint('REQUEST CANCEL DINAS RESPONSE: ${response.body}');

      final decoded = jsonDecode(response.body);

      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          decoded['success'] == true) {
        await _loadHistory();

        if (!mounted) return;

        _snack(
          'Request Pembatalan Perjalanan Dinas berhasil dibuat.',
        );
      } else {
        throw Exception(
          decoded['message'] ?? 'Gagal mengajukan Pembatalan Perjalanan Dinas.',
        );
      }
    } catch (e) {
      if (!mounted) return;

      _snack('Gagal mengajukan pembatalan: $e');
    } finally {
      if (mounted) {
        setState(() {
          _cancellingTimeOffId = null;
        });
      }
    }
  }

  Future<void> _confirmCancelTimeOff(Map<String, dynamic> item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Batalkan Pengajuan?'),
          content: const Text(
            'Apakah kamu yakin ingin membatalkan pengajuan Time-Off ini?',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },
              child: const Text('Kembali'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(dialogContext, true);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
              ),
              child: const Text('Ya, Batalkan'),
            ),
          ],
        );
      },
    );

    if (confirmed == true && mounted) {
      await _cancelTimeOff(item);
    }
  }

  Future<void> _cancelTimeOff(Map<String, dynamic> item) async {
    final requestId = (item['id'] ?? item['timeoff_id'] ?? '').toString();

    if (requestId.isEmpty) {
      _snack('ID pengajuan tidak ditemukan.');
      return;
    }

    setState(() {
      _cancellingTimeOffId = requestId;
    });

    try {
      final response = await http.post(
        Uri.parse('$baseUrl/cancel-timeoff'),
        headers: const {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({
          'id': item['id'] ?? item['timeoff_id'],
        }),
      );

      final decoded = jsonDecode(response.body);

      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          decoded['success'] == true) {
        await _loadHistory();

        if (!mounted) return;

        _snack('Time-Off berhasil dibatalkan.');
      } else {
        throw Exception(
          decoded['message'] ?? 'Gagal membatalkan Time-Off.',
        );
      }
    } catch (e) {
      if (!mounted) return;

      _snack('Gagal membatalkan Time-Off: $e');
    } finally {
      if (mounted) {
        setState(() {
          _cancellingTimeOffId = null;
        });
      }
    }
  }

  bool _validateForm() {
    if (_selectedTimeOffType == null) {
      _snack('Silakan pilih jenis time-off.');
      return false;
    }
    // ✅ Cek single date saja
    if (_selectedDate == null) {
      _snack('Silakan pilih tanggal time-off.');
      return false;
    }
    if (_reasonController.text.trim().isEmpty) {
      _snack('Silakan isi alasan pengajuan.');
      return false;
    }
    return true;
  }

  // ============================================================
  // UTILITIES
  // ============================================================

  String _formatApiDate(DateTime date) {
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '${date.year}-$m-$d';
  }

  String _formatApiDateTime(DateTime date) {
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    final h = date.hour.toString().padLeft(2, '0');
    final mi = date.minute.toString().padLeft(2, '0');
    final s = date.second.toString().padLeft(2, '0');
    return '${date.year}-$m-$d $h:$mi:$s';
  }

  String _formatRequestDate(DateTime date) {
    return '${date.day} ${_monthsShort[date.month - 1]} ${date.year}';
  }

  Future<String?> _encodeAttachment(PlatformFile? file) async {
    if (file == null) return null;

    try {
      final bytes = await file.readAsBytes();

      if (bytes.isEmpty) return null;

      return base64Encode(bytes);
    } catch (e) {
      return null;
    }
  }

  String _formatBalance() {
    if (_remainingBalance == _remainingBalance.truncateToDouble()) {
      return _remainingBalance.toInt().toString();
    }
    return _remainingBalance.toStringAsFixed(1);
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: kNavy,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: kGold, width: 1),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _resetForm() {
    if (!mounted) return;
    _reasonController.clear();
    setState(() {
      _selectedTimeOffType = null;
      _selectedDate = null; // ✅ single
      _selectedAttachments = List<PlatformFile?>.filled(3, null);
      _isSubmittingTimeOff = false;
    });
    _submitInFlight = false;
  }

  // ============================================================
  // LUXURY HELPERS
  // ============================================================

  Widget _goldDivider({EdgeInsets? margin}) {
    return Container(
      height: 1,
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

  BoxDecoration _luxCardDecoration({double radius = 20}) {
    return BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: kGold.withOpacity(0.45), width: 1),
      boxShadow: [
        BoxShadow(
          color: kNavy.withOpacity(0.07),
          blurRadius: 18,
          offset: const Offset(0, 7),
        ),
      ],
    );
  }

  Widget _sectionTitle(String text, {double size = 18}) {
    return Row(
      children: [
        Container(
          width: 4,
          height: size + 4,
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
        Flexible(
          child: Text(
            text,
            style: TextStyle(
              fontSize: size,
              fontWeight: FontWeight.w800,
              color: kNavy,
              letterSpacing: 0.3,
            ),
          ),
        ),
      ],
    );
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackground,
      appBar: _buildAppBar(),
      body: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 30),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionTitle('Cuti Karyawan/ti Tahunan', size: 20),
            const SizedBox(height: 16),
            _buildLeaveBalanceSection(),
            const SizedBox(height: 26),
            _buildHistoryHeader(),
            const SizedBox(height: 12),
            Row(
              children: [
                _buildMonthDropdown(),
                const SizedBox(width: 10),
                _buildYearDropdown(),
              ],
            ),
            const SizedBox(height: 16),
            _buildHistorySection(),
          ],
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      title: const Text(
        'Time Off',
        style: TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
      centerTitle: true,
      iconTheme: const IconThemeData(color: kGoldLight),
      foregroundColor: Colors.white,
      flexibleSpace: Container(
        decoration: const BoxDecoration(
          gradient: kNavyGradient,
          border: Border(bottom: BorderSide(color: kGold, width: 2)),
        ),
      ),
      backgroundColor: Colors.transparent,
      elevation: 0,
    );
  }

  // ============================================================
  // LEAVE BALANCE SECTION
  // ============================================================

  Widget _buildLeaveBalanceSection() {
    if (_isLoadingBalance) {
      return Container(
        width: double.infinity,
        height: 145,
        decoration: _luxCardDecoration(radius: 24),
        child: const Center(child: CircularProgressIndicator(color: kGold)),
      );
    }

    if (_balanceError != null) {
      return _buildErrorCard(
        title: 'Gagal mengambil saldo cuti',
        onRetry: _loadLeaveBalance,
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: kNavyGradient,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: kGold.withOpacity(0.8), width: 1),
        boxShadow: [
          BoxShadow(
            color: kNavy.withOpacity(0.25),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 62,
            height: 62,
            padding: const EdgeInsets.all(2.5),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [kGoldLight, kGold, kGoldDark],
              ),
            ),
            child: Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child:
                  const Icon(CupertinoIcons.calendar, color: kNavy, size: 28),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Sisa Jatah Cuti',
                  style: TextStyle(
                    fontSize: 13,
                    color: kGoldLight,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${_formatBalance()} Hari',
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Tahun $_balanceYear',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Colors.white70,
                  ),
                ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: _employeeId.isEmpty
                      ? null
                      : () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => TransCutiPage(
                                employeeId: _employeeId,
                                initialYear: _balanceYear,
                                baseUrl: baseUrl,
                              ),
                            ),
                          );
                        },
                  style: TextButton.styleFrom(
                    foregroundColor: kGoldLight,
                    backgroundColor: Colors.white.withOpacity(0.10),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide(color: kGold.withOpacity(0.8)),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'View Detail',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      SizedBox(width: 5),
                      Icon(Icons.arrow_forward_rounded, size: 14),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorCard({
    required String title,
    required VoidCallback onRetry,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: _luxCardDecoration(radius: 20),
      child: Column(
        children: [
          Icon(
            CupertinoIcons.exclamationmark_triangle,
            color: Colors.red.shade400,
            size: 38,
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: kNavy,
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: onRetry,
            style: ElevatedButton.styleFrom(
              backgroundColor: kNavy,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: kGold),
              ),
            ),
            child: const Text('Coba Lagi'),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // HISTORY HEADER + DROPDOWN
  // ============================================================

  Widget _buildHistoryHeader() {
    return Row(
      children: [
        Expanded(child: _sectionTitle('Riwayat Pengajuan', size: 17)),
        ElevatedButton.icon(
          onPressed: _showRequestSheet,
          icon: const Icon(CupertinoIcons.add, size: 16, color: kGoldLight),
          label: const Text(
            'Ajukan',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: kNavy,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: const BorderSide(color: kGold, width: 1),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMonthDropdown() {
    return _buildDropdownContainer(
      child: DropdownButton<int>(
        value: _selectedMonth,
        isExpanded: true,
        icon: const Icon(Icons.keyboard_arrow_down_rounded,
            size: 20, color: kGoldDark),
        items: List.generate(12, (i) {
          return DropdownMenuItem<int>(
            value: i + 1,
            child: Text(
              _months[i],
              style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600, color: kNavy),
            ),
          );
        }),
        onChanged: (v) async {
          if (v == null || v == _selectedMonth) return;
          setState(() => _selectedMonth = v);
          await _loadHistory();
        },
      ),
    );
  }

  Widget _buildYearDropdown() {
    final currentYear = DateTime.now().year;
    final years = <int>{
      ...List.generate(5, (i) => currentYear - i),
      _selectedYear,
    }.toList()
      ..sort((a, b) => b.compareTo(a));
    return _buildDropdownContainer(
      child: DropdownButton<int>(
        value: _selectedYear,
        isExpanded: true,
        icon: const Icon(Icons.keyboard_arrow_down_rounded,
            size: 20, color: kGoldDark),
        items: years.map((y) {
          return DropdownMenuItem<int>(
            value: y,
            child: Text(
              y.toString(),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: kNavy,
              ),
            ),
          );
        }).toList(),
        onChanged: (v) async {
          if (v == null || v == _selectedYear) return;
          setState(() => _selectedYear = v);
          await _loadHistory();
        },
      ),
    );
  }

  Widget _buildDropdownContainer({required Widget child}) {
    return Expanded(
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: kGold.withOpacity(0.5)),
          boxShadow: [
            BoxShadow(
              color: kNavy.withOpacity(0.04),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: DropdownButtonHideUnderline(child: child),
      ),
    );
  }

  // ============================================================
  // HISTORY SECTION
  // ============================================================

  Widget _buildHistorySection() {
    if (_isLoadingHistory) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: const Center(child: CircularProgressIndicator(color: kGold)),
      );
    }

    if (_historyError != null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: _luxCardDecoration(radius: 18),
        child: Center(
          child: Text(
            _historyError!,
            style: TextStyle(fontSize: 13, color: Colors.red.shade400),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    if (_historyList.isEmpty) {
      return _buildEmptyHistory();
    }

    return Column(
      children: _historyList.map(_buildHistoryItem).toList(),
    );
  }

  Widget _buildEmptyHistory() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
      decoration: _luxCardDecoration(radius: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: kGoldSoft,
              shape: BoxShape.circle,
              border: Border.all(color: kGold, width: 1.2),
            ),
            child: const Icon(
              CupertinoIcons.calendar,
              size: 30,
              color: kGoldDark,
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Belum Ada Riwayat',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: kNavy,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Pengajuan time-off Anda akan muncul di sini.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              color: Colors.grey.shade600,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // KARTU RIWAYAT (dirombak total — logika data tetap sama)
  // ------------------------------------------------------------
  Widget _buildHistoryItem(Map<String, dynamic> item) {
    final status = item['status']?.toString() ?? '-';
    final rejectNote = item['reject_note']?.toString() ?? '';
    final typeName = item['timeoff_name']?.toString() ?? '-';

    final requestId = (item['id'] ?? item['timeoff_id'] ?? '').toString();

    // Ambil daftar approval dari response API.
    final rawApproval = item['approval'];

    final approvals = rawApproval is List
        ? rawApproval
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : <Map<String, dynamic>>[];

    // Pastikan urutan approval selalu dari level 1 ke level berikutnya.
    approvals.sort((a, b) {
      final levelA = int.tryParse(a['level']?.toString() ?? '') ?? 99;
      final levelB = int.tryParse(b['level']?.toString() ?? '') ?? 99;

      return levelA.compareTo(levelB);
    });

    final normalizedTimeOffName = (item['timeoff_name'] ?? '')
        .toString()
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ');

    final isPerjalananDinas = normalizedTimeOffName == 'perjalanan dinas';

    final isApproved = status.trim().toLowerCase() == 'approved';

    // Semua approval yang memiliki approver ID harus Approved.
    final allApprovalsApproved = approvals.isNotEmpty &&
        approvals.every((approval) {
          return (approval['status'] ?? '').toString().trim().toLowerCase() ==
              'approved';
        });

    // Cek apakah pengajuan masih menunggu approval.
    final isWaitingApproval = status.trim().toLowerCase() == 'waiting approval';

    // Cek apakah sudah ada approver yang melakukan tindakan.
    final hasApprovalAction = approvals.any((approval) {
      final approvalStatus =
          (approval['status'] ?? '').toString().toLowerCase().trim();

      return approvalStatus == 'approved' || approvalStatus == 'rejected';
    });

    // Pembatalan Time-Off biasa.
    final canCancel =
        !isPerjalananDinas && isWaitingApproval && !hasApprovalAction;

    // Pembatalan Perjalanan Dinas.
    final canRequestCancelDinas =
        isPerjalananDinas && isApproved && allApprovalsApproved;

    // Cek apakah pengajuan ini sedang diproses pembatalannya.
    final isCancelling = _cancellingTimeOffId == requestId;

    final isExpanded =
        requestId.isNotEmpty && _expandedHistoryIds.contains(requestId);

    final dateStart = item['date_start']?.toString() ?? '-';
    final dateEnd = item['date_end']?.toString() ?? '-';
    final sameDay = dateStart == dateEnd;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      decoration: _luxCardDecoration(),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(19),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Aksen gold di bagian atas kartu
            Container(
              height: 3,
              decoration: const BoxDecoration(gradient: kGoldGradient),
            ),

            // Header pengajuan yang bisa ditekan.
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: requestId.isEmpty
                    ? null
                    : () {
                        setState(() {
                          if (_expandedHistoryIds.contains(requestId)) {
                            _expandedHistoryIds.remove(requestId);
                          } else {
                            _expandedHistoryIds.add(requestId);
                          }
                        });
                      },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Ikon jenis time-off
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              gradient: kNavyGradient,
                              borderRadius: BorderRadius.circular(15),
                              border: Border.all(color: kGold, width: 1.2),
                              boxShadow: [
                                BoxShadow(
                                  color: kNavy.withOpacity(0.18),
                                  blurRadius: 8,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Icon(
                              _iconForTimeOff(typeName),
                              color: kGoldLight,
                              size: 23,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  typeName,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: kNavy,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    const Icon(CupertinoIcons.calendar,
                                        size: 13, color: kGoldDark),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        sameDay
                                            ? dateStart
                                            : '$dateStart - $dateEnd',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                          color: Colors.grey.shade700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          _buildStatusBadge(status),
                        ],
                      ),
                      if (status.trim().toLowerCase() == 'rejected' &&
                          rejectNote.trim().isNotEmpty)
                        _buildRejectNote(rejectNote),
                      const SizedBox(height: 12),
                      _goldDivider(),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Icon(CupertinoIcons.list_bullet_indent,
                              size: 13, color: kGoldDark),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              isExpanded
                                  ? 'Sembunyikan detail approval'
                                  : 'Tekan untuk melihat detail approval',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: kTextPrimary.withOpacity(0.65),
                              ),
                            ),
                          ),
                          AnimatedRotation(
                            turns: isExpanded ? 0.5 : 0.0,
                            duration: const Duration(milliseconds: 250),
                            curve: Curves.easeInOut,
                            child: Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                color: kGoldSoft,
                                shape: BoxShape.circle,
                                border:
                                    Border.all(color: kGold.withOpacity(0.6)),
                              ),
                              child: const Icon(
                                Icons.keyboard_arrow_down_rounded,
                                color: kGoldDark,
                                size: 20,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
<<<<<<< HEAD
                ),
=======
                  const SizedBox(height: 6),
                  Text(
                    '${item['date_start'] ?? '-'} - '
                    '${item['date_end'] ?? '-'}',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildStatusBadge(status),
                  if (status.trim().toLowerCase() == 'approved' &&
                      requestId.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    FutureBuilder<List<String>>(
                      future: _getTimeOffAttachmentFilenames(requestId),
                      builder: (context, snapshot) {
                        final filenames = snapshot.data ?? [];
                        if (snapshot.connectionState != ConnectionState.done ||
                            snapshot.hasError ||
                            filenames.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        return InkWell(
                          onTap: () => _showAttachmentPreview(requestId),
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.attach_file_rounded,
                                  size: 15,
                                  color: kNavy,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  'Preview Attachment (${filenames.length})',
                                  style: const TextStyle(
                                    color: kNavy,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                  if (status.trim().toLowerCase() == 'rejected' &&
                      rejectNote.trim().isNotEmpty)
                    _buildRejectNote(rejectNote),
                  const SizedBox(height: 8),
                  Text(
                    isExpanded
                        ? 'Sembunyikan detail approval'
                        : 'Tekan untuk melihat detail approval',
                    style: TextStyle(
                      fontSize: 8,
                      fontWeight: FontWeight.w600,
                      color: kTextPrimary.withOpacity(0.60),
                    ),
                  ),
                ],
>>>>>>> 9fdd8fdc1570cdc6e18afd17c9c985551ba3b384
              ),
            ),

<<<<<<< HEAD
            // Detail approval hanya ditampilkan jika pengajuan dibuka.
            AnimatedSize(
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeInOutCubic,
              alignment: Alignment.topCenter,
              child: isExpanded
                  ? _buildApprovalTimeline(approvals)
                  : const SizedBox.shrink(),
            ),
          ],
        ),
=======
          // Detail approval hanya ditampilkan jika pengajuan dibuka.
          AnimatedSize(
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeInOutCubic,
            alignment: Alignment.topCenter,
            child: isExpanded
                ? _buildApprovalTimeline(approvals)
                : const SizedBox.shrink(),
          ),
          if (canCancel || canRequestCancelDinas)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: isCancelling
                      ? null
                      : canRequestCancelDinas
                          ? () => _confirmRequestCancelDinas(item)
                          : () => _confirmCancelTimeOff(item),
                  icon: isCancelling
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.red,
                          ),
                        )
                      : const Icon(
                          Icons.close_rounded,
                          size: 14,
                        ),
                  label: Text(
                    isCancelling
                        ? 'Memproses...'
                        : canRequestCancelDinas
                            ? 'Pembatalan Perjalanan Dinas'
                            : 'Batalkan Pengajuan',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red.shade600,
                    foregroundColor: Colors.white,
                    side: BorderSide(color: Colors.red.shade600),
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    minimumSize: const Size(0, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
            ),
        ],
>>>>>>> 9fdd8fdc1570cdc6e18afd17c9c985551ba3b384
      ),
    );
  }

  Widget _buildApprovalTimeline(
    List<Map<String, dynamic>> approvals,
  ) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kFieldBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kGold.withOpacity(0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(CupertinoIcons.checkmark_shield_fill,
                  size: 16, color: kRoyal),
              const SizedBox(width: 8),
              const Text(
                'Riwayat Approval',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: kNavy,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (approvals.isEmpty)
            Text(
              'Data approval belum tersedia.',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey.shade600,
              ),
            )
          else
            ...List.generate(approvals.length, (index) {
              final approval = approvals[index];
              final level = approval['level']?.toString() ?? '${index + 1}';
              final approverName =
                  (approval['approver_name'] ?? '').toString().trim();
              final approvalStatus =
                  (approval['status'] ?? 'Pending').toString();
              final approvalTime = (approval['time'] ?? '').toString().trim();
              final isApproved = approvalStatus.toLowerCase() == 'approved';
              final isLast = index == approvals.length - 1;
              final approverText = approverName.isEmpty
                  ? 'Nama approver tidak tersedia'
                  : isApproved
                      ? 'Approved by $approverName'
                      : 'Approver: $approverName';

              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Penanda nomor approval + garis penghubung gold.
                    SizedBox(
                      width: 34,
                      child: Column(
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              gradient: isApproved ? kNavyGradient : null,
                              color: isApproved ? null : Colors.white,
                              shape: BoxShape.circle,
                              border: Border.all(color: kGold, width: 1.4),
                            ),
                            alignment: Alignment.center,
                            child: isApproved
                                ? const Icon(Icons.check_rounded,
                                    size: 17, color: kGoldLight)
                                : Text(
                                    level,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: kNavy,
                                    ),
                                  ),
                          ),
                          if (!isLast)
                            Expanded(
                              child: Container(
                                width: 1.5,
                                margin: const EdgeInsets.symmetric(vertical: 3),
                                color: kGold.withOpacity(0.55),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),

                    // Informasi setiap tahap approval.
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(bottom: isLast ? 0 : 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Approval $level',
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: kTextPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                _buildStatusBadge(approvalStatus),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              approverText,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: Colors.grey.shade700,
                              ),
                            ),
                            if (approvalTime.isNotEmpty &&
                                approvalTime != 'null') ...[
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Icon(CupertinoIcons.time,
                                      size: 11, color: Colors.grey.shade500),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      'Waktu approval: $approvalTime',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.grey.shade500,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildRejectNote(String note) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.red.withOpacity(0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.red.withOpacity(0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(CupertinoIcons.exclamationmark_circle,
                  size: 14, color: Colors.red.shade600),
              const SizedBox(width: 5),
              Text(
                'Reject Note',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: Colors.red.shade600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            note,
            style: TextStyle(
              fontSize: 13,
              color: Colors.grey.shade700,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBadge(String status) {
    final normalized = status.trim().toLowerCase();

    Color bg;
    Color fg;

    switch (normalized) {
      case 'approved':
        bg = Colors.green.shade50;
        fg = Colors.green.shade700;
        break;
      case 'rejected':
        bg = Colors.red.shade50;
        fg = Colors.red.shade700;
        break;
      case 'pending':
        bg = kGoldSoft;
        fg = kGoldDark;
        break;
      default:
        bg = kGoldSoft;
        fg = kGoldDark;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: fg.withOpacity(0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            status.isEmpty ? '-' : status,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // REQUEST SHEET
  // ============================================================

  void _showRequestSheet() {
    _resetForm();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withOpacity(0.45),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            return _buildRequestSheet(sheetContext, setSheetState);
          },
        );
      },
    );
  }

  Widget _buildRequestSheet(
    BuildContext sheetContext,
    StateSetter setSheetState,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: kGold, width: 2)),
      ),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        minChildSize: 0.55,
        maxChildSize: 0.95,
        builder: (context, scrollController) {
          return Column(
            children: [
              _buildSheetHandle(),
              _buildSheetHeader(sheetContext),
              _goldDivider(),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 30),
                  children: [_buildRequestForm(setSheetState)],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSheetHandle() {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 6),
      child: Container(
        width: 42,
        height: 5,
        decoration: BoxDecoration(
          gradient: kGoldGradient,
          borderRadius: BorderRadius.circular(10),
        ),
      ),
    );
  }

  Widget _buildSheetHeader(BuildContext sheetContext) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 16, 14),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              gradient: kNavyGradient,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: kGold, width: 1.2),
            ),
            child: const Icon(
              CupertinoIcons.calendar_badge_plus,
              color: kGoldLight,
              size: 23,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Request Time-Off',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: kNavy,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'Ajukan cuti atau time-off',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.pop(sheetContext),
            splashRadius: 20,
            icon: const Icon(
              CupertinoIcons.xmark,
              size: 19,
              color: kGoldDark,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRequestForm(StateSetter setSheetState) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildFormLabel('Time-Off Type'),
        const SizedBox(height: 7),
        _buildTimeOffTypeField(setSheetState),
        const SizedBox(height: 16),
        _buildFormLabel('Tanggal'),
        const SizedBox(height: 7),
        _buildRequestDateField(setSheetState),
        const SizedBox(height: 16),
        _buildFormLabel('Reason'),
        const SizedBox(height: 7),
        _buildReasonField(),
        const SizedBox(height: 18),
        _buildFormLabel('Attachment'),
        const SizedBox(height: 4),
        Text(
          'Maksimal 3 file • Maksimal 10 MB per file',
          style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
        ),
        const SizedBox(height: 10),
        _buildAttachmentSection(setSheetState),
        const SizedBox(height: 24),
        _buildSubmitButton(setSheetState),
      ],
    );
  }

  Widget _buildFormLabel(String text) {
    return Row(
      children: [
        Container(
          width: 3,
          height: 12,
          decoration: BoxDecoration(
            color: kGold,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          text,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: kNavy,
          ),
        ),
      ],
    );
  }

  Widget _buildSubmitButton(StateSetter setSheetState) {
    final disabled = _isSubmittingTimeOff || _submitInFlight;
    return Container(
      width: double.infinity,
      height: 50,
      decoration: BoxDecoration(
        gradient: disabled ? null : kNavyGradient,
        color: disabled ? Colors.grey.shade300 : null,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: disabled ? Colors.grey.shade300 : kGold),
        boxShadow: disabled
            ? null
            : [
                BoxShadow(
                  color: kNavy.withOpacity(0.25),
                  blurRadius: 12,
                  offset: const Offset(0, 5),
                ),
              ],
      ),
      child: ElevatedButton(
        // ✅ Tombol disable berdasarkan _isSubmittingTimeOff ATAU _submitInFlight
        onPressed: disabled ? null : () => _submitTimeOff(setSheetState),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          disabledBackgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          shadowColor: Colors.transparent,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
        ),
        child: _isSubmittingTimeOff
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: kGoldLight,
                ),
              )
            : const Text(
                'Submit Request',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
      ),
    );
  }

  // ============================================================
  // FORM FIELDS
  // ============================================================

  Widget _buildTimeOffTypeField(StateSetter setSheetState) {
    final availableTypes = _availableTimeOffTypes;
    if (_isLoadingTimeOffTypes) {
      return _fieldWrapper(
        child: const Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: kGold),
          ),
        ),
      );
    }

    if (_timeOffTypeError != null) {
      return _fieldWrapper(
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Gagal memuat jenis time-off',
                style: TextStyle(fontSize: 12, color: Colors.red.shade400),
              ),
            ),
            GestureDetector(
              onTap: _loadTimeOffTypes,
              child: const Icon(
                CupertinoIcons.refresh,
                size: 17,
                color: kNavy,
              ),
            ),
          ],
        ),
      );
    }

    if (availableTypes.isEmpty) {
      return _fieldWrapper(
        alignment: Alignment.centerLeft,
        child: Text(
          'Tidak ada jenis time-off',
          style: TextStyle(fontSize: 13, color: Colors.grey.shade500),
        ),
      );
    }

    final hasSelection = _selectedTimeOffType != null;
    final selectedName = _selectedTimeOffType?['timeoffname']?.toString() ??
        'Pilih jenis time-off';

    // Cari ikon yang cocok dengan nama time-off (heuristik sederhana).
    final icon = _iconForTimeOff(selectedName);

    return InkWell(
      onTap: () => _showTimeOffTypePicker(setSheetState),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: hasSelection ? kGoldSoft : kFieldBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: hasSelection ? kGold : kGold.withOpacity(0.35),
            width: hasSelection ? 1.3 : 1,
          ),
<<<<<<< HEAD
        ),
        child: Row(
          children: [
            // Avatar ikon di kiri
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                gradient: hasSelection ? kNavyGradient : null,
                color: hasSelection ? null : Colors.grey.shade100,
                borderRadius: BorderRadius.circular(11),
=======
          icon: const Icon(
            CupertinoIcons.chevron_down,
            size: 17,
            color: Colors.grey,
          ),
          items: availableTypes.map((item) {
            return DropdownMenuItem<Map<String, dynamic>>(
              value: item,
              child: Text(
                item['timeoffname']?.toString() ?? '-',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
>>>>>>> 9fdd8fdc1570cdc6e18afd17c9c985551ba3b384
              ),
              child: Icon(
                icon,
                size: 19,
                color: hasSelection ? kGoldLight : Colors.grey.shade600,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    hasSelection ? 'Jenis Time-Off' : 'Belum dipilih',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey.shade600,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    selectedName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight:
                          hasSelection ? FontWeight.w700 : FontWeight.w500,
                      color: hasSelection ? kNavy : Colors.grey.shade500,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              CupertinoIcons.chevron_down,
              size: 16,
              color: hasSelection ? kGoldDark : Colors.grey.shade500,
            ),
          ],
        ),
      ),
    );
  }

  /// Bottom sheet modern untuk memilih jenis time-off.
  void _showTimeOffTypePicker(StateSetter setSheetState) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withOpacity(0.45),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setPickerState) {
            return Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(28)),
                border: Border(top: BorderSide(color: kGold, width: 2)),
              ),
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.75,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Handle bar
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 6),
                    child: Container(
                      width: 42,
                      height: 5,
                      decoration: BoxDecoration(
                        gradient: kGoldGradient,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  // Header
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 6, 16, 14),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            gradient: kNavyGradient,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: kGold, width: 1.2),
                          ),
                          child: const Icon(
                            CupertinoIcons.square_list,
                            color: kGoldLight,
                            size: 21,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Pilih Jenis Time-Off',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: kNavy,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Pilih salah satu opsi di bawah',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          splashRadius: 20,
                          icon: const Icon(
                            CupertinoIcons.xmark,
                            size: 19,
                            color: kGoldDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _goldDivider(),
                  // List pilihan
                  Flexible(
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                      shrinkWrap: true,
                      itemCount: _timeOffTypes.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final item = _timeOffTypes[i];
                        final name = item['timeoffname']?.toString() ?? '-';
                        final isSelected =
                            _selectedTimeOffType?['id'] == item['id'];

                        return _buildTimeOffOptionTile(
                          name: name,
                          item: item,
                          isSelected: isSelected,
                          onTap: () {
                            setPickerState(() => _selectedTimeOffType = item);
                            setSheetState(() {});
                            Navigator.pop(ctx);
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildTimeOffOptionTile({
    required String name,
    required Map<String, dynamic> item,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final icon = _iconForTimeOff(name);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? kGoldSoft : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? kGold : kGold.withOpacity(0.25),
            width: isSelected ? 1.4 : 1,
          ),
        ),
        child: Row(
          children: [
            // Avatar ikon
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                gradient: isSelected ? kNavyGradient : null,
                color: isSelected ? null : kFieldBg,
                borderRadius: BorderRadius.circular(12),
                border: isSelected
                    ? null
                    : Border.all(color: kGold.withOpacity(0.3)),
              ),
              child: Icon(
                icon,
                size: 20,
                color: isSelected ? kGoldLight : kNavy.withOpacity(0.75),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? kNavy : kTextPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            // Check indicator
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              transitionBuilder: (child, animation) =>
                  ScaleTransition(scale: animation, child: child),
              child: isSelected
                  ? Container(
                      key: const ValueKey('checked'),
                      width: 22,
                      height: 22,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [kGoldDark, kGold],
                        ),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.check_rounded,
                        color: Colors.white,
                        size: 15,
                      ),
                    )
                  : Container(
                      key: const ValueKey('unchecked'),
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: kGold.withOpacity(0.4),
                          width: 1.5,
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// Heuristik ikon berdasarkan nama time-off.
  /// Tambahkan/ubah keyword sesuai data dari API kamu.
  IconData _iconForTimeOff(String name) {
    final n = name.toLowerCase();

    if (n.contains('cuti') || n.contains('annual') || n.contains('tahunan')) {
      return CupertinoIcons.calendar;
    }
    if (n.contains('sakit') || n.contains('sick')) {
      return CupertinoIcons.heart;
    }
    if (n.contains('dinas') || n.contains('business') || n.contains('trip')) {
      return CupertinoIcons.airplane;
    }
    if (n.contains('izin') || n.contains('permission') || n.contains('leave')) {
      return CupertinoIcons.doc_text;
    }
    if (n.contains('hamil') ||
        n.contains('maternity') ||
        n.contains('melahirkan')) {
      return CupertinoIcons.person_2;
    }
    if (n.contains('duka') || n.contains('berduka')) {
      return CupertinoIcons.heart_slash;
    }
    if (n.contains('nikah') || n.contains('married')) {
      return CupertinoIcons.heart_fill;
    }
    if (n.contains('omp') || n.contains('off') || n.contains('libur')) {
      return CupertinoIcons.moon;
    }
    return CupertinoIcons.square_list;
  }

  /// ✅ Single date field
  Widget _buildRequestDateField(StateSetter setSheetState) {
    final hasDate = _selectedDate != null;
    final dateText =
        hasDate ? _formatRequestDate(_selectedDate!) : 'Pilih tanggal';

    return InkWell(
      onTap: () => _selectRequestDate(setSheetState),
      borderRadius: BorderRadius.circular(14),
      child: _fieldWrapper(
        child: Row(
          children: [
            const Icon(CupertinoIcons.calendar, size: 19, color: kGoldDark),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                dateText,
                style: TextStyle(
                  fontSize: 13,
                  color: hasDate ? kNavy : Colors.grey,
                  fontWeight: hasDate ? FontWeight.w700 : FontWeight.normal,
                ),
              ),
            ),
            const Icon(
              CupertinoIcons.chevron_right,
              size: 16,
              color: kGoldDark,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReasonField() {
    return TextField(
      controller: _reasonController,
      maxLines: 4,
      style: const TextStyle(fontSize: 13, color: kTextPrimary),
      decoration: InputDecoration(
        hintText: 'Tuliskan alasan pengajuan...',
        hintStyle: TextStyle(fontSize: 13, color: Colors.grey.shade500),
        filled: true,
        fillColor: kFieldBg,
        contentPadding: const EdgeInsets.all(14),
        border: _fieldBorder(),
        enabledBorder: _fieldBorder(),
        focusedBorder: _fieldBorder(color: kGold, width: 1.5),
      ),
    );
  }

  OutlineInputBorder _fieldBorder({Color? color, double width = 1}) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(
        color: color ?? kGold.withOpacity(0.35),
        width: width,
      ),
    );
  }

  Widget _fieldWrapper({
    required Widget child,
    Alignment alignment = Alignment.center,
  }) {
    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      alignment: alignment,
      decoration: BoxDecoration(
        color: kFieldBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kGold.withOpacity(0.35)),
      ),
      child: child,
    );
  }

  /// ✅ Single date picker (bukan range)
  Future<void> _selectRequestDate(StateSetter setSheetState) async {
    final now = DateTime.now();

    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate ?? now,
      firstDate: now,
      lastDate: DateTime(now.year + 1, 12, 31),
      helpText: 'Pilih tanggal time-off',
      cancelText: 'Batal',
      confirmText: 'Pilih',
    );

    if (picked == null) return;

    setSheetState(() {
      _selectedDate = picked;
    });
  }

  // ============================================================
  // ATTACHMENTS
  // ============================================================

  Widget _buildAttachmentSection(StateSetter setSheetState) {
    return Row(
      children: List.generate(3, (index) {
        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: index == 2 ? 0 : 8),
            child: _buildAttachmentBox(
              index,
              _selectedAttachments[index],
              setSheetState,
            ),
          ),
        );
      }),
    );
  }

  Widget _buildAttachmentBox(
    int index,
    PlatformFile? file,
    StateSetter setSheetState,
  ) {
    final hasFile = file != null;

    return InkWell(
      onTap: () => _pickAttachment(index, setSheetState),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        height: 92,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: hasFile ? kGoldSoft : kFieldBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: hasFile ? kGold : kGold.withOpacity(0.35),
            width: hasFile ? 1.3 : 1,
          ),
        ),
        child: Stack(
          children: [
            Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    hasFile
                        ? CupertinoIcons.checkmark_circle_fill
                        : CupertinoIcons.cloud_upload,
                    size: 25,
                    color: hasFile ? kGoldDark : kNavy.withOpacity(0.7),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    hasFile ? file.name : 'Upload',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: hasFile ? kNavy : Colors.grey.shade700,
                    ),
                  ),
                ],
              ),
            ),
            if (hasFile)
              Positioned(
                top: 2,
                right: 0,
                child: GestureDetector(
                  onTap: () {
                    setSheetState(() => _selectedAttachments[index] = null);
                  },
                  child: const Icon(
                    CupertinoIcons.xmark_circle_fill,
                    size: 18,
                    color: Colors.redAccent,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickAttachment(
    int index,
    StateSetter setSheetState,
  ) async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
      );

      // User membatalkan pemilihan file.
      if (files.isEmpty) return;

      final file = files.first;

      // Baca file menggunakan API PlatformFile terbaru.
      final bytes = await file.readAsBytes();

      if (bytes.isEmpty) {
        _snack('Gagal membaca file.');
        return;
      }

      // Maksimal 10 MB per file.
      const maxFileSize = 10 * 1024 * 1024;

      if (bytes.length > maxFileSize) {
        _snack('Ukuran file maksimal 10 MB.');
        return;
      }

      if (!mounted) return;

      setSheetState(() {
        _selectedAttachments[index] = file;
      });
    } catch (e) {
      if (!mounted) return;

      _snack('Gagal memilih file: $e');
    }
  }
}
