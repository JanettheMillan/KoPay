import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/session_provider.dart';
import '../utils/app_colors.dart';
import '../utils/app_strings.dart';
import '../utils/route_policy.dart';

/// Perfil y estados de sesión (S4-10, HU-31, HU-33).
///
/// - Muestra nombre, correo y rol de la cuenta de la sesión.
/// - Si la sesión guardada no se pudo confirmar ([SessionProvider.offline]),
///   avisa que no hay conexión y deja reintentar con
///   [SessionProvider.restore]. Mientras reintenta muestra la carga; si
///   sigue sin conexión lo dice.
/// - **Cerrar sesión** pide confirmación y muestra la carga. Al cerrar,
///   `SessionGate` regresa a Iniciar sesión.
///
/// Sin [SessionProvider] o sin sesión no muestra nada, para que las
/// pantallas sigan funcionando en las pruebas sin cuenta.
class AccountSection extends StatefulWidget {
  const AccountSection({super.key});

  @override
  State<AccountSection> createState() => _AccountSectionState();
}

class _AccountSectionState extends State<AccountSection> {
  bool _retrying = false;
  bool _leaving = false;
  bool _stillOffline = false;

  Future<void> _retry() async {
    final session = context.read<SessionProvider>();
    setState(() {
      _retrying = true;
      _stillOffline = false;
    });
    await session.restore();
    if (!mounted) return;
    setState(() {
      _retrying = false;
      _stillOffline = session.offline;
    });
  }

  Future<void> _logout() async {
    final session = context.read<SessionProvider>();
    final s = AppStrings.read(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(
          s.logoutTitle,
          style: TextStyle(color: AppColors.text, fontSize: 17),
        ),
        content: Text(
          s.logoutBody,
          style: TextStyle(color: AppColors.text2, fontSize: 14),
        ),
        actions: [
          TextButton(
            key: const Key('logout-cancel'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          TextButton(
            key: const Key('logout-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColors.red),
            child: Text(s.logout),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _leaving = true);
    try {
      await session.logout();
    } catch (_) {
      // No se pudo borrar la sesión del dispositivo: sigue abierta.
      if (mounted) setState(() => _leaving = false);
      messenger?.showSnackBar(SnackBar(content: Text(s.logoutError)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionProvider?>();
    final user = session?.user;
    if (session == null || user == null) return const SizedBox.shrink();

    final s = AppStrings.of(context);
    final roleLabel = user.role == AppRole.accountant
        ? s.roleAccountant
        : s.roleUser;
    final busy = _retrying || _leaving;

    return Column(
      key: const Key('account-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            s.accountSection,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.text3,
              letterSpacing: 1.2,
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: AppColors.green.withValues(alpha: 0.15),
                      child: Text(
                        _initials(user.name),
                        style: TextStyle(
                          color: AppColors.green,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user.name,
                            key: const Key('account-name'),
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: AppColors.text,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            user.email,
                            key: const Key('account-email'),
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.text2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      key: const Key('account-role'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceHi,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        roleLabel,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.text2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (session.offline) ...[
                Divider(height: 1, color: AppColors.hair),
                Padding(
                  key: const Key('account-offline'),
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                  child: Row(
                    children: [
                      Icon(
                        Icons.cloud_off_rounded,
                        size: 20,
                        color: AppColors.text2,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          _stillOffline ? s.stillOffline : s.offlineNotice,
                          style: TextStyle(fontSize: 13, color: AppColors.text),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (_retrying)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: SizedBox(
                            key: const Key('account-retrying'),
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.green,
                            ),
                          ),
                        )
                      else
                        TextButton(
                          key: const Key('account-retry'),
                          onPressed: busy ? null : _retry,
                          child: Text(s.retry),
                        ),
                    ],
                  ),
                ),
              ],
              Divider(height: 1, indent: 56, color: AppColors.hair),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const Key('account-logout'),
                  onTap: busy ? null : _logout,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 16,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.logout_rounded,
                          color: AppColors.red,
                          size: 22,
                        ),
                        const SizedBox(width: 18),
                        Expanded(
                          child: Text(
                            s.logout,
                            style: TextStyle(
                              fontSize: 15,
                              color: AppColors.red,
                            ),
                          ),
                        ),
                        if (_leaving)
                          SizedBox(
                            key: const Key('account-leaving'),
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.red,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Hasta dos iniciales del nombre, por ejemplo "AL" de "Ana López".
  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    final letters = parts.take(2).map((p) => p.characters.first.toUpperCase());
    final out = letters.join();
    return out.isEmpty ? '?' : out;
  }
}
