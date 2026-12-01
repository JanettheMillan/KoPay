import 'package:flutter/material.dart';

import '../utils/app_colors.dart';
import '../utils/app_strings.dart';

/// Aviso de que la lista es la copia guardada en el teléfono porque la API
/// no respondió (S5-10). [onRetry] vuelve a leer la API.
class OfflineNote extends StatelessWidget {
  final Future<void> Function() onRetry;

  const OfflineNote({super.key, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 4),
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, size: 18, color: AppColors.text2),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              s.savedCopyNotice,
              style: TextStyle(fontSize: 13, color: AppColors.text2),
            ),
          ),
          TextButton(onPressed: onRetry, child: Text(s.retry)),
        ],
      ),
    );
  }
}
