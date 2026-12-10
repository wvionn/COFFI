import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';
import '../../../services/avatar_picker.dart';

class UserAvatarWidget extends StatelessWidget {
  final String? avatarUrl;
  final String displayName;
  final double size;

  const UserAvatarWidget({
    super.key,
    required this.avatarUrl,
    required this.displayName,
    this.size = 60,
  });

  Widget _buildEmptyAvatar() {
    return Container(
      width: size,
      height: size,
      color: AppColors.figmaSoftCream,
      alignment: Alignment.center,
      child: Icon(
        Icons.person_outline_rounded,
        color: AppColors.figmaHazelnut,
        size: (size * 0.54).clamp(20.0, 42.0),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cleanUrl = avatarUrl?.trim() ?? '';
    final Uint8List? memoryBytes = AvatarPickerService.decodeDataUrl(cleanUrl);

    if (memoryBytes != null && memoryBytes.isNotEmpty) {
      return Image.memory(
        memoryBytes,
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _buildEmptyAvatar(),
      );
    }

    if (cleanUrl.startsWith('http://') || cleanUrl.startsWith('https://')) {
      return Image.network(
        cleanUrl,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _buildEmptyAvatar(),
      );
    }

    return _buildEmptyAvatar();
  }
}
