import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/order_status.dart';
import '../../models/order_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/order_provider.dart';
import '../auth/login_screen.dart';
import 'dapur_sold_out_screen.dart';

class DapurKdsScreen extends StatefulWidget {
  const DapurKdsScreen({super.key});

  @override
  State<DapurKdsScreen> createState() => _DapurKdsScreenState();
}

class _DapurKdsScreenState extends State<DapurKdsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  Timer? _clockTimer;
  Timer? _syncTimer;
  DateTime _currentTime = DateTime.now();
  final Set<String> _updatingOrderIds = <String>{};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) {
        setState(() {
          _currentTime = DateTime.now();
        });
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<OrderProvider>().refreshOrders();
      }
    });
    _syncTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted) return;
      final provider = context.read<OrderProvider>();
      if (!provider.isLoading) {
        unawaited(provider.refreshOrders());
      }
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _clockTimer?.cancel();
    _syncTimer?.cancel();
    super.dispose();
  }

  String _formatCustomerName(String? rawName) {
    final cleaned = (rawName ?? '')
        .replaceFirst(RegExp(r'^kak\s+', caseSensitive: false), '')
        .trim();
    return cleaned.isNotEmpty ? cleaned : 'Pelanggan';
  }

  Future<void> _confirmAndLogout(AuthProvider auth) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          'Keluar dari Layar Dapur?',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: AppColors.espressoDark,
          ),
        ),
        content: Text(
          'Anda akan keluar dari akun Dapur dan kembali ke halaman login.',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13,
            color: AppColors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: Text(
              'Batal',
              style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.berryRed,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: Text(
              'Keluar',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await auth.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  Color _getTimerColor(int elapsedMinutes) {
    if (elapsedMinutes < 8) {
      return AppColors.matchaGreen; // Safe
    } else if (elapsedMinutes < 15) {
      return AppColors.amberOrange; // Warning
    }
    return AppColors.berryRed; // Overdue
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final orderProvider = context.watch<OrderProvider>();
    final timeFormat = DateFormat('HH:mm:ss');

    return Scaffold(
      backgroundColor:
          AppColors.softSand, // Matches other pages (Warm Sand / Oat)
      appBar: AppBar(
        backgroundColor:
            AppColors.darkCoffeeHeader, // Matches other pages (Dark Coffee)
        elevation: 0,
        leadingWidth: 44,
        titleSpacing: 2,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.soup_kitchen_rounded,
              color: AppColors.activePillCream,
              size: 18,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                'Dapur',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
        actions: [
          // Compact Live Clock & Online Status
          Center(
            child: Container(
              margin: const EdgeInsets.only(right: 2),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.circle,
                    color: AppColors.matchaGreen,
                    size: 7,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    timeFormat.format(_currentTime),
                    style: GoogleFonts.courierPrime(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Refresh queue from cloud & local cache
          IconButton(
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            padding: const EdgeInsets.all(6),
            visualDensity: VisualDensity.compact,
            tooltip: 'Muat ulang antrean',
            icon: orderProvider.isLoading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.activePillCream,
                    ),
                  )
                : const Icon(
                    Icons.refresh_rounded,
                    color: AppColors.activePillCream,
                    size: 20,
                  ),
            onPressed: orderProvider.isLoading
                ? null
                : () => orderProvider.refreshOrders(),
          ),

          // Bell sound alert toggle
          IconButton(
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            padding: const EdgeInsets.all(6),
            visualDensity: VisualDensity.compact,
            tooltip: orderProvider.soundEnabled
                ? 'Lonceng Aktif'
                : 'Lonceng Mati',
            icon: Icon(
              orderProvider.soundEnabled
                  ? Icons.notifications_active
                  : Icons.notifications_off,
              color: orderProvider.soundEnabled
                  ? AppColors.activePillCream
                  : Colors.white54,
              size: 20,
            ),
            onPressed: () => orderProvider.toggleSoundAlert(),
          ),

          // Mode 86: Sold out manager
          IconButton(
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            padding: const EdgeInsets.all(6),
            visualDensity: VisualDensity.compact,
            tooltip: 'Kelola Menu Habis (Mode 86)',
            icon: const Icon(
              Icons.flash_on_rounded,
              color: AppColors.amberOrange,
              size: 20,
            ),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const DapurSoldOutScreen()),
              );
            },
          ),

          // Logout
          IconButton(
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            padding: const EdgeInsets.all(6),
            visualDensity: VisualDensity.compact,
            tooltip: 'Keluar',
            icon: const Icon(
              Icons.logout_rounded,
              color: Colors.white70,
              size: 20,
            ),
            onPressed: () => _confirmAndLogout(auth),
          ),
          const SizedBox(width: 2),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppColors.activePillCream,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          labelPadding: const EdgeInsets.symmetric(horizontal: 6),
          labelStyle: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.w800,
            fontSize: 12,
          ),
          tabs: [
            Tab(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '🔥 BARU (${orderProvider.newKitchenOrders.length})',
                ),
              ),
            ),
            Tab(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '🍳 PROSES (${orderProvider.inProgressKitchenOrders.length})',
                ),
              ),
            ),
            Tab(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '✅ SIAP (${orderProvider.readyKitchenOrders.length})',
                ),
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          if (orderProvider.incomingAlertOrder != null &&
              (orderProvider.incomingAlertOrder!.isPending ||
                  orderProvider.incomingAlertOrder!.isProcessing))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Material(
                elevation: 6,
                borderRadius: BorderRadius.circular(16),
                color: AppColors.darkCoffeeHeader,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.notifications_active,
                        color: AppColors.activePillCream,
                        size: 26,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'PESANAN BARU MASUK (${orderProvider.incomingAlertOrder!.displayQueueNumber})',
                              style: GoogleFonts.plusJakartaSans(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 13.5,
                              ),
                            ),
                            Text(
                              'Atas Nama: Kak ${_formatCustomerName(orderProvider.incomingAlertOrder!.customerName)} • ${orderProvider.incomingAlertOrder!.items.length} Menu',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                color: AppColors.creamLatte,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.activePillCream,
                          foregroundColor: AppColors.espressoDark,
                        ),
                        onPressed: () {
                          final alertOrder = orderProvider.incomingAlertOrder;
                          orderProvider.dismissAlert();
                          _tabController.animateTo(
                            alertOrder?.isProcessing == true ? 1 : 0,
                          );
                        },
                        child: const Text(
                          'Lihat Tiket',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildOrdersGrid(
                  context,
                  orderProvider.newKitchenOrders,
                  orderProvider,
                  OrderStatuses.pending,
                ),
                _buildOrdersGrid(
                  context,
                  orderProvider.inProgressKitchenOrders,
                  orderProvider,
                  OrderStatuses.processing,
                ),
                _buildOrdersGrid(
                  context,
                  orderProvider.readyKitchenOrders,
                  orderProvider,
                  OrderStatuses.ready,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrdersGrid(
    BuildContext context,
    List<OrderModel> orders,
    OrderProvider provider,
    String stage,
  ) {
    if (orders.isEmpty) {
      return RefreshIndicator(
        color: AppColors.roastedCoffee,
        onRefresh: provider.refreshOrders,
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFFE2DCD5)),
                        ),
                        child: Icon(
                          stage == OrderStatuses.pending
                              ? Icons.check_circle_outline_rounded
                              : (stage == OrderStatuses.processing
                                    ? Icons.soup_kitchen_outlined
                                    : Icons.done_all_rounded),
                          size: 48,
                          color: AppColors.roastedCoffee.withOpacity(0.4),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        stage == OrderStatuses.pending
                            ? 'Tidak ada antrean pesanan baru'
                            : (stage == OrderStatuses.processing
                                  ? 'Tidak ada pesanan sedang dimasak'
                                  : 'Belum ada pesanan yang siap'),
                        textAlign: TextAlign.center,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Pesanan baru dari kasir akan otomatis muncul di sini.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      color: AppColors.roastedCoffee,
      onRefresh: provider.refreshOrders,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 650) {
            // Smartphone single column wireframe scroll
            return ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              itemCount: orders.length,
              separatorBuilder: (_, __) => const SizedBox(height: 16),
              itemBuilder: (context, index) {
                return _buildTicketCard(
                  context,
                  orders[index],
                  provider,
                  stage,
                  isGridCard: false,
                );
              },
            );
          }

          // Tablet / wider screen multi-column grid
          final crossAxisCount = constraints.maxWidth > 950 ? 3 : 2;
          return GridView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: crossAxisCount,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              childAspectRatio: 0.72,
            ),
            itemCount: orders.length,
            itemBuilder: (context, index) {
              return _buildTicketCard(
                context,
                orders[index],
                provider,
                stage,
                isGridCard: true,
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildTicketCard(
    BuildContext context,
    OrderModel order,
    OrderProvider provider,
    String stage, {
    required bool isGridCard,
  }) {
    final elapsedMinutes = order.elapsedMinutes;
    final timerColor = _getTimerColor(elapsedMinutes);
    final isReadyStage = stage == OrderStatuses.ready;
    final customerDisplay = _formatCustomerName(order.customerName);

    final Color orderTypeBg = order.isDelivery
        ? const Color(0xFFE0F2FE)
        : (order.isTakeaway
              ? const Color(0xFFF3E8FF)
              : const Color(0xFFFEF3C7));
    final Color orderTypeBorder = order.isDelivery
        ? const Color(0xFF7DD3FC)
        : (order.isTakeaway
              ? const Color(0xFFD8B4FE)
              : const Color(0xFFF59E0B).withOpacity(0.45));
    final Color orderTypeText = order.isDelivery
        ? const Color(0xFF0369A1)
        : (order.isTakeaway ? const Color(0xFF6B21A8) : AppColors.figmaCoffee);
    final IconData orderTypeIcon = order.isDelivery
        ? Icons.delivery_dining_rounded
        : (order.isTakeaway
              ? Icons.takeout_dining_rounded
              : Icons.restaurant_rounded);
    final String orderTypeLabel = order.isDelivery
        ? 'Delivery'
        : (order.isTakeaway
              ? 'Take Away'
              : (order.tableNumber != null &&
                        order.tableNumber!.trim().isNotEmpty
                    ? 'Dine In • Meja ${order.tableNumber!.trim()}'
                    : 'Dine In'));

    final Widget bodyContent = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Catatan Tamu (If any)
        if (order.notes != null && order.notes!.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.note_alt_outlined,
                    size: 14,
                    color: AppColors.amberOrange,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Catatan: ${order.notes!.trim()}',
                      style: GoogleFonts.plusJakartaSans(
                        color: const Color(0xFF92400E),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

        const Divider(color: Color(0xFFECE7E1), height: 16),

        // Items Checklist
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          child: order.items.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'Rincian menu belum termuat. Tarik ke bawah untuk muat ulang.',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      color: AppColors.textMuted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                )
              : Column(
                  children: order.items.map((item) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        onTap: isReadyStage
                            ? null
                            : () {
                                provider.toggleItemChecklist(
                                  order.id,
                                  item.id,
                                  item.isCompleted,
                                );
                              },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: item.isCompleted
                                ? const Color(0xFFF9FAFB)
                                : const Color(0xFFFAFAF9),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: item.isCompleted
                                  ? const Color(0xFFE5E7EB)
                                  : const Color(0xFFEFECE6),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    item.isCompleted
                                        ? Icons.check_circle_rounded
                                        : Icons.radio_button_unchecked_rounded,
                                    color: item.isCompleted
                                        ? AppColors.matchaGreen
                                        : AppColors.textMuted,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      '${item.quantity}x ${item.productName}',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                        color: item.isCompleted
                                            ? AppColors.textMuted
                                            : AppColors.espressoDark,
                                        decoration: item.isCompleted
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              // Highlighted Modifier Notes
                              if (item.notes != null &&
                                  item.notes!.trim().isNotEmpty) ...[
                                const SizedBox(height: 5),
                                Container(
                                  margin: const EdgeInsets.only(left: 30),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEF3C7),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: const Color(0xFFFCD34D),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.info_outline_rounded,
                                        size: 12,
                                        color: Color(0xFF92400E),
                                      ),
                                      const SizedBox(width: 5),
                                      Flexible(
                                        child: Text(
                                          item.notes!.trim().toUpperCase(),
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            color: const Color(0xFF92400E),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
        ),
      ],
    );

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: elapsedMinutes >= 15
              ? AppColors.berryRed
              : const Color(0xFFE2DCD5),
          width: elapsedMinutes >= 15 ? 2.0 : 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: isGridCard ? MainAxisSize.max : MainAxisSize.min,
        children: [
          // Ticket Header (Dark Coffee Brown with customer name)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: const BoxDecoration(
              color: AppColors.darkCoffeeHeader,
              borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.activePillCream,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          order.displayQueueNumber,
                          style: GoogleFonts.plusJakartaSans(
                            color: AppColors.figmaCoffee,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'KAK ${customerDisplay.toUpperCase()}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                // Elapsed Timer Badge
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: timerColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.timer_outlined,
                        color: Colors.white,
                        size: 12,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        order.elapsedTimeString,
                        style: GoogleFonts.courierPrime(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Order Subheader (Invoice, Order Type Badge, & Total Items)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    order.invoiceNumber,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.courierPrime(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: orderTypeBg,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: orderTypeBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(orderTypeIcon, size: 13, color: orderTypeText),
                      const SizedBox(width: 4),
                      Text(
                        orderTypeLabel,
                        style: GoogleFonts.plusJakartaSans(
                          color: orderTypeText,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.activePillCream,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${order.items.length} Menu',
                    style: GoogleFonts.plusJakartaSans(
                      color: AppColors.espressoDark,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),

          if (isGridCard)
            Expanded(child: SingleChildScrollView(child: bodyContent))
          else
            bodyContent,

          // Action Button
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
            child: SizedBox(
              height: 46,
              child: _buildActionButton(stage, order, provider),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleStatusTransition(
    OrderModel order,
    OrderProvider provider,
    Future<bool> Function() action, {
    required String successMessage,
    Color successColor = AppColors.matchaGreen,
  }) async {
    if (_updatingOrderIds.contains(order.id)) return;
    setState(() => _updatingOrderIds.add(order.id));
    bool ok = false;
    try {
      ok = await action();
    } catch (e) {
      debugPrint('DapurKdsScreen transition exception (${order.id}): $e');
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('Terjadi kesalahan: $e'),
              backgroundColor: AppColors.berryRed,
            ),
          );
      }
      return;
    } finally {
      if (mounted) {
        setState(() => _updatingOrderIds.remove(order.id));
      }
    }

    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(successMessage),
            backgroundColor: successColor,
            duration: const Duration(seconds: 2),
          ),
        );
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              provider.errorMessage ??
                  'Gagal memperbarui status pesanan ${order.displayQueueNumber}.',
            ),
            backgroundColor: AppColors.berryRed,
          ),
        );
    }
  }

  Widget _buildActionButton(
    String stage,
    OrderModel order,
    OrderProvider provider,
  ) {
    final isBusy = _updatingOrderIds.contains(order.id);
    if (stage == OrderStatuses.pending) {
      return ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.roastedCoffee,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 0,
        ),
        onPressed: isBusy
            ? null
            : () {
                _handleStatusTransition(
                  order,
                  provider,
                  () =>
                      provider.updateStatus(order.id, OrderStatuses.processing),
                  successMessage:
                      'Pesanan ${order.displayQueueNumber} mulai diracik di dapur.',
                  successColor: AppColors.roastedCoffee,
                );
              },
        icon: isBusy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.soup_kitchen_rounded, size: 18),
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            isBusy ? 'MEMPROSES...' : 'TERIMA & MULAI PROSES',
            style: GoogleFonts.plusJakartaSans(
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
        ),
      );
    } else if (stage == OrderStatuses.processing) {
      return ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.matchaGreen,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 0,
        ),
        onPressed: isBusy
            ? null
            : () {
                _handleStatusTransition(
                  order,
                  provider,
                  () => provider.completeKitchenOrder(order.id),
                  successMessage:
                      'Pesanan ${order.displayQueueNumber} selesai diracik & siap dipanggil!',
                  successColor: AppColors.matchaGreen,
                );
              },
        icon: isBusy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.check_circle_rounded, size: 18),
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            isBusy ? 'MENYIMPAN...' : 'PESANAN SELESAI (SIAP DIPANGGIL)',
            style: GoogleFonts.plusJakartaSans(
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
        ),
      );
    } else {
      final isDelivery = order.isDelivery;
      return ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.coldBrewBlue,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 0,
        ),
        onPressed: isBusy
            ? null
            : () {
                _handleStatusTransition(
                  order,
                  provider,
                  () => provider.updateStatus(
                    order.id,
                    isDelivery
                        ? OrderStatuses.delivering
                        : OrderStatuses.completed,
                  ),
                  successMessage: isDelivery
                      ? 'Pesanan ${order.displayQueueNumber} diserahkan ke kurir untuk diantar.'
                      : 'Pesanan ${order.displayQueueNumber} selesai & sudah diambil pelanggan.',
                  successColor: isDelivery
                      ? AppColors.coldBrewBlue
                      : AppColors.matchaGreen,
                );
              },
        icon: isBusy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Icon(
                isDelivery
                    ? Icons.delivery_dining_rounded
                    : Icons.done_all_rounded,
                size: 18,
              ),
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            isBusy
                ? 'MENYIMPAN...'
                : (isDelivery
                      ? 'SERAHKAN KE KURIR (DIANTAR)'
                      : 'SUDAH DIAMBIL PELANGGAN'),
            style: GoogleFonts.plusJakartaSans(
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
        ),
      );
    }
  }
}
