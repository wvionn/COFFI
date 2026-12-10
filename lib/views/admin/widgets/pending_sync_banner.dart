import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../services/local_sync_store.dart';

/// Banner indicating queued `is_synced == 0` offline mutations/stock items,
/// displaying active sync progress (`Syncing...`), concise error feedback +
/// `Coba Lagi` when push sync fails or times out, and hiding automatically once
/// all records reach `is_synced == 1`.
class PendingSyncBanner extends StatelessWidget {
  final SyncStatusSnapshot syncStatus;
  final VoidCallback? onSyncNow;
  final EdgeInsetsGeometry? margin;

  const PendingSyncBanner({
    super.key,
    required this.syncStatus,
    this.onSyncNow,
    this.margin,
  });

  @override
  Widget build(BuildContext context) {
    if (!syncStatus.hasPending) return const SizedBox.shrink();

    final hasError =
        !syncStatus.isSyncing &&
        syncStatus.lastError != null &&
        syncStatus.lastError!.trim().isNotEmpty;

    final bgColor = hasError
        ? const Color(0xFFFEF2F2)
        : const Color(0xFFFFFBEB);
    final borderColor = hasError
        ? const Color(0xFFFCA5A5)
        : const Color(0xFFF59E0B);
    final iconColor = hasError
        ? const Color(0xFFB91C1C)
        : const Color(0xFFB45309);
    final titleColor = hasError
        ? const Color(0xFF991B1B)
        : const Color(0xFF92400E);
    final buttonColor = hasError
        ? const Color(0xFFB91C1C)
        : const Color(0xFF4A2E21);

    final buttonLabel = syncStatus.isSyncing
        ? 'Syncing...'
        : (hasError ? 'Coba Lagi' : 'Sync');

    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    Widget buildActionButton() {
      return Semantics(
        button: true,
        enabled: !syncStatus.isSyncing,
        label: buttonLabel,
        child: TextButton(
          onPressed: syncStatus.isSyncing ? null : onSyncNow,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            minimumSize: const Size(48, 44),
            tapTargetSize: MaterialTapTargetSize.padded,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (syncStatus.isSyncing) ...[
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(buttonColor),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                buttonLabel,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: buttonColor,
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget buildMessageColumn() {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${syncStatus.totalPending} mutasi/stok menunggu sinkronisasi ke cloud',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: titleColor,
            ),
          ),
          if (hasError) ...[
            const SizedBox(height: 2),
            Text(
              'Gagal sync: ${syncStatus.lastError!.trim()}',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFFB91C1C),
              ),
            ),
          ],
        ],
      );
    }

    return Container(
      margin: margin,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final shouldStack =
              onSyncNow != null &&
              (constraints.maxWidth < 280 || textScale > 1.45);
          if (shouldStack) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        hasError
                            ? Icons.error_outline_rounded
                            : Icons.cloud_upload_outlined,
                        size: 18,
                        color: iconColor,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: buildMessageColumn()),
                  ],
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: buildActionButton(),
                ),
              ],
            );
          }

          return Row(
            children: [
              Icon(
                hasError
                    ? Icons.error_outline_rounded
                    : Icons.cloud_upload_outlined,
                size: 18,
                color: iconColor,
              ),
              const SizedBox(width: 8),
              Expanded(child: buildMessageColumn()),
              if (onSyncNow != null) ...[
                const SizedBox(width: 8),
                buildActionButton(),
              ],
            ],
          );
        },
      ),
    );
  }
}
