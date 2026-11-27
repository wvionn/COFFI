import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/constants/app_colors.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/kasir_shift_service.dart';
import '../../admin/admin_main_screen.dart';
import '../../auth/login_screen.dart';
import '../kasir_report_screen.dart';

class KasirDevicePrefs {
  KasirDevicePrefs._();

  static const String printerNameKey = 'kasir_printer_name';
  static const String autoPrintKey = 'kasir_printer_auto_print';
  static const String paperWidthKey = 'kasir_printer_paper_mm';
  static const String scanSoundKey = 'kasir_scan_sound_enabled';

  static Future<bool> isShiftActiveToday() async {
    await KasirShiftService.instance.load();
    return KasirShiftService.instance.isActive;
  }
}

void showKasirProfileMenuSheet(
  BuildContext context, {
  required AuthProvider auth,
}) {
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.white,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _KasirProfileMenuSheet(
      parentContext: context,
      auth: auth,
    ),
  );
}

class _KasirProfileMenuSheet extends StatefulWidget {
  final BuildContext parentContext;
  final AuthProvider auth;

  const _KasirProfileMenuSheet({
    required this.parentContext,
    required this.auth,
  });

  @override
  State<_KasirProfileMenuSheet> createState() => _KasirProfileMenuSheetState();
}

class _KasirProfileMenuSheetState extends State<_KasirProfileMenuSheet> {
  @override
  void initState() {
    super.initState();
    KasirShiftService.instance.load();
  }

  @override
  Widget build(BuildContext context) {
    final auth = widget.auth;
    final parentContext = widget.parentContext;
    final profile = auth.currentProfile;
    final fullName = (profile?.fullName ?? 'Kasir COFFI').trim();
    final initial = fullName.isNotEmpty ? fullName[0].toUpperCase() : 'K';
    final roleLabel = (profile?.role ?? 'kasir').toUpperCase();

    return ListenableBuilder(
      listenable: KasirShiftService.instance,
      builder: (context, _) {
        final shift = KasirShiftService.instance;
        final isShiftActive = shift.isActive;
        final isOver24 = shift.isOver24Hours;
        final badgeBg = isOver24
            ? const Color(0xFFFEF3C7)
            : (isShiftActive
                ? const Color(0xFFDCFCE7)
                : const Color(0xFFF3F4F6));
        final dotColor = isOver24
            ? const Color(0xFFD97706)
            : (isShiftActive
                ? const Color(0xFF16A34A)
                : const Color(0xFF6B7280));
        final textColor = isOver24
            ? const Color(0xFFB45309)
            : (isShiftActive
                ? const Color(0xFF15803D)
                : const Color(0xFF4B5563));
        final badgeText = isOver24
            ? 'Lanjut Shift (>24J)'
            : (isShiftActive ? 'Shift Aktif' : 'Shift Selesai');

        return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.borderSubtle,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 18),

            // Header Profil Kasir
            Row(
              children: [
                CircleAvatar(
                  radius: 25,
                  backgroundColor: AppColors.activePillCream,
                  child: Text(
                    initial,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: AppColors.espressoDark,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fullName.isEmpty ? 'Kasir COFFI' : fullName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.espressoDark,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF3ECE4),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              'Role: $roleLabel',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.espressoDark,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: badgeBg,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: dotColor,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  badgeText,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: textColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 18),
            const Divider(height: 1, color: Color(0xFFEFE5DB)),
            const SizedBox(height: 6),

            // 1. Pengaturan Printer & Perangkat
            _buildMenuTile(
              icon: Icons.print_outlined,
              iconColor: AppColors.roastedCoffee,
              title: 'Pengaturan Printer & Perangkat',
              subtitle: 'Printer struk Bluetooth & suara scan',
              onTap: () {
                Navigator.pop(context);
                _showPrinterSettingsModal(parentContext);
              },
            ),

            // 2. Tutup Shift & Rekap Kas
            _buildMenuTile(
              icon: Icons.point_of_sale_outlined,
              iconColor: AppColors.roastedCoffee,
              title: 'Tutup Shift & Rekap Kas',
              subtitle: isOver24
                  ? 'Lewat 24 jam — tutup shift & isi modal baru'
                  : 'Hitung kas fisik & rekonsiliasi laci',
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  parentContext,
                  MaterialPageRoute(
                    builder: (_) => KasirReportScreen(
                      initialTabIndex: 0,
                      openCloseShiftOnStart: isShiftActive,
                      reopenAfterClose: isOver24,
                    ),
                  ),
                );
              },
            ),

            if (profile?.isAdmin == true)
              _buildMenuTile(
                icon: Icons.admin_panel_settings_outlined,
                iconColor: AppColors.roastedCoffee,
                title: 'Ke Dashboard Admin',
                subtitle: 'Kembali ke panel manajemen admin',
                onTap: () {
                  Navigator.pop(context);
                  Navigator.pushReplacement(
                    parentContext,
                    MaterialPageRoute(
                      builder: (_) => const AdminMainScreen(),
                    ),
                  );
                },
              ),

            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Divider(height: 1, color: Color(0xFFEFE5DB)),
            ),

            // 3. Keluar Akun (Destructive with confirmation dialog)
            _buildMenuTile(
              icon: Icons.logout,
              iconColor: AppColors.berryRed,
              title: 'Keluar Akun',
              titleColor: AppColors.berryRed,
              onTap: () {
                Navigator.pop(context);
                _confirmLogout(parentContext, auth, isShiftActive);
              },
            ),
          ],
        ),
      ),
    );
      },
    );
  }

  Widget _buildMenuTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    String? subtitle,
    Color? titleColor,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: iconColor.withOpacity(0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: iconColor, size: 20),
      ),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.plusJakartaSans(
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          color: titleColor ?? AppColors.espressoDark,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                color: AppColors.textMuted,
              ),
            ),
      trailing: const Icon(
        Icons.chevron_right_rounded,
        size: 20,
        color: Color(0xFFB5A193),
      ),
      onTap: onTap,
    );
  }

  Future<void> _showPrinterSettingsModal(BuildContext context) async {
    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const _KasirPrinterSettingsSheet(),
    );
  }

  Future<void> _confirmLogout(
    BuildContext context,
    AuthProvider auth,
    bool shiftActive,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(
              shiftActive
                  ? Icons.warning_amber_rounded
                  : Icons.logout_rounded,
              color: shiftActive ? AppColors.amberOrange : AppColors.berryRed,
              size: 24,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Konfirmasi Keluar Akun',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.espressoDark,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          shiftActive
              ? 'Shift kasir Anda masih berstatus Aktif. Sebaiknya lakukan Tutup Shift & Rekap Kas terlebih dahulu sebelum keluar.\n\nTetap keluar dari akun sekarang?'
              : 'Apakah Anda yakin ingin keluar dari sesi kasir ini?',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13,
            height: 1.45,
            color: AppColors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: Text(
              'Batal',
              style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          if (shiftActive)
            TextButton(
              onPressed: () {
                Navigator.pop(dialogCtx);
                if (!context.mounted) return;
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const KasirReportScreen(
                      initialTabIndex: 0,
                      openCloseShiftOnStart: true,
                    ),
                  ),
                );
              },
              child: Text(
                'Tutup Shift',
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w800,
                  color: AppColors.espressoDark,
                ),
              ),
            ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.berryRed,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () {
              Navigator.pop(dialogCtx);
              auth.logout();
              if (!context.mounted) return;
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (_) => const LoginScreen()),
              );
            },
            child: Text(
              'Keluar Akun',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

class _KasirPrinterSettingsSheet extends StatefulWidget {
  const _KasirPrinterSettingsSheet();

  @override
  State<_KasirPrinterSettingsSheet> createState() =>
      _KasirPrinterSettingsSheetState();
}

class _KasirPrinterSettingsSheetState
    extends State<_KasirPrinterSettingsSheet> {
  static const List<String> _availablePrinters = [
    'RPP02N Thermal 58mm',
    'Epson TM-T82 Bluetooth',
    'Sunmi InnerPrinter',
  ];

  String? _selectedPrinter = _availablePrinters.first;
  bool _autoPrint = false;
  int _paperWidthMm = 58;
  bool _scanSoundEnabled = true;

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _selectedPrinter = prefs.getString(KasirDevicePrefs.printerNameKey) ??
            _availablePrinters.first;
        _autoPrint = prefs.getBool(KasirDevicePrefs.autoPrintKey) ?? false;
        _paperWidthMm = prefs.getInt(KasirDevicePrefs.paperWidthKey) ?? 58;
        _scanSoundEnabled =
            prefs.getBool(KasirDevicePrefs.scanSoundKey) ?? true;
      });
    } catch (_) {}
  }

  Future<void> _saveBool(String key, bool val) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, val);
    } catch (_) {}
  }

  Future<void> _saveString(String key, String val) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, val);
    } catch (_) {}
  }

  Future<void> _saveInt(String key, int val) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(key, val);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.borderSubtle,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Pengaturan Printer & Perangkat',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                color: AppColors.espressoDark,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Konfigurasi printer struk Bluetooth dan suara scanner kasir.',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                color: AppColors.textMuted,
              ),
            ),
            const SizedBox(height: 16),

            // Bluetooth Printer Selection
            Text(
              'PRINTER STRUK BLUETOOTH',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
                color: const Color(0xFF9C7F6C),
              ),
            ),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: const Color(0xFFFAF6F0),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFEFE5DB)),
              ),
              child: Column(
                children: _availablePrinters.map((name) {
                  final selected = _selectedPrinter == name;
                  return ListTile(
                    dense: true,
                    leading: Icon(
                      Icons.bluetooth_connected_rounded,
                      color: selected
                          ? AppColors.espressoDark
                          : AppColors.textMuted,
                      size: 20,
                    ),
                    title: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight:
                            selected ? FontWeight.w800 : FontWeight.w600,
                        color: AppColors.espressoDark,
                      ),
                    ),
                    trailing: selected
                        ? Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDCFCE7),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              'Terhubung',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: const Color(0xFF15803D),
                              ),
                            ),
                          )
                        : TextButton(
                            onPressed: () {
                              setState(() => _selectedPrinter = name);
                              _saveString(
                                KasirDevicePrefs.printerNameKey,
                                name,
                              );
                            },
                            child: Text(
                              'Pilih',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.roastedCoffee,
                              ),
                            ),
                          ),
                    onTap: () {
                      setState(() => _selectedPrinter = name);
                      _saveString(KasirDevicePrefs.printerNameKey, name);
                    },
                  );
                }).toList(),
              ),
            ),

            const SizedBox(height: 12),

            // Paper Width Selector
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Lebar Kertas Thermal',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.espressoDark,
                    ),
                  ),
                ),
                ChoiceChip(
                  label: const Text('58 mm'),
                  selected: _paperWidthMm == 58,
                  selectedColor: AppColors.activePillCream,
                  onSelected: (_) {
                    setState(() => _paperWidthMm = 58);
                    _saveInt(KasirDevicePrefs.paperWidthKey, 58);
                  },
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('80 mm'),
                  selected: _paperWidthMm == 80,
                  selectedColor: AppColors.activePillCream,
                  onSelected: (_) {
                    setState(() => _paperWidthMm = 80);
                    _saveInt(KasirDevicePrefs.paperWidthKey, 80);
                  },
                ),
              ],
            ),

            const SizedBox(height: 6),

            // Auto-Print Struk Toggle
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              activeColor: AppColors.espressoDark,
              title: Text(
                'Cetak Struk Otomatis',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.espressoDark,
                ),
              ),
              subtitle: Text(
                'Langsung cetak struk setelah pembayaran sukses',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  color: AppColors.textMuted,
                ),
              ),
              value: _autoPrint,
              onChanged: (v) {
                setState(() => _autoPrint = v);
                _saveBool(KasirDevicePrefs.autoPrintKey, v);
              },
            ),

            // Scan Sound Toggle
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              activeColor: AppColors.espressoDark,
              title: Text(
                'Suara & Getar Scan Barcode',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.espressoDark,
                ),
              ),
              subtitle: Text(
                'Bunyi & getar konfirmasi saat barcode berhasil dipindai',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  color: AppColors.textMuted,
                ),
              ),
              value: _scanSoundEnabled,
              onChanged: (v) {
                setState(() => _scanSoundEnabled = v);
                _saveBool(KasirDevicePrefs.scanSoundKey, v);
              },
            ),

            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Test print dikirim ke $_selectedPrinter (${_paperWidthMm}mm)',
                          ),
                          backgroundColor: AppColors.espressoDark,
                        ),
                      );
                    },
                    icon: const Icon(Icons.print_outlined, size: 17),
                    label: const Text('Test Print'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.espressoDark,
                      side: const BorderSide(color: Color(0xFFE5D7C9)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.espressoDark,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(
                      'Selesai',
                      style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w800,
                      ),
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
