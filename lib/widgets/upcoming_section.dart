import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/upcoming_payment.dart';
import '../providers/card_provider.dart';
import '../providers/debt_provider.dart';
import '../providers/movement_provider.dart';
import '../screens/card_detail_screen.dart';
import '../screens/debt_detail_screen.dart';
import '../utils/app_colors.dart';
import '../utils/app_strings.dart';
import '../utils/format_utils.dart';
import '../utils/upcoming_payments.dart';

/// Compromisos próximos de la cuenta con los proveedores del árbol, o
/// `null` si no hay [CardProvider] ni [DebtProvider].
List<UpcomingPayment>? watchUpcoming(BuildContext context, DateTime? now) {
  final cards = context.watch<CardProvider?>();
  final debts = context.watch<DebtProvider?>();
  if (cards == null && debts == null) return null;
  final movements = context.watch<MovementProvider?>();
  return computeUpcoming(
    cards: cards?.cards ?? const [],
    debts: debts?.debts ?? const [],
    movements: movements?.movements ?? const [],
    now: now,
  );
}

/// Abre la pantalla de próximos pagos.
Future<void> openUpcoming(BuildContext context, {DateTime? now}) {
  return Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => UpcomingScreen(now: now)));
}

/// Resumen de "Próximos pagos" en Inicio (HU-18, HU-23).
///
/// Dice cuántos compromisos quedan por pagar y cuándo vence el siguiente.
/// Tocarlo abre [UpcomingScreen] con la lista completa. No repite los
/// nombres de las tarjetas y deudas, que ya aparecen en sus secciones de
/// Inicio. Si no hay [CardProvider] ni [DebtProvider] en el árbol, no
/// muestra nada.
class UpcomingSection extends StatelessWidget {
  /// Día de hoy para el cálculo; en las pruebas se fija.
  final DateTime? now;

  const UpcomingSection({super.key, this.now});

  @override
  Widget build(BuildContext context) {
    final upcoming = watchUpcoming(context, now);
    if (upcoming == null) return const SizedBox.shrink();
    final s = AppStrings.of(context);
    final pending = upcoming.where((u) => !u.isPaid).toList();
    final urgent = pending.any((u) => u.isUrgent);
    final String summary;
    if (upcoming.isEmpty) {
      summary = s.noUpcoming;
    } else if (pending.isEmpty) {
      summary = s.upcomingAllCovered;
    } else {
      summary = AppStrings.fill(s.upcomingSummary, [
        pending.length,
        FormatUtils.shortDate(pending.first.dueDate),
      ]);
    }

    return Padding(
      key: const Key('home-upcoming'),
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 3,
                height: 14,
                decoration: BoxDecoration(
                  color: AppColors.text2,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                s.upcomingHeader,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Material(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: const Key('upcoming-open'),
              borderRadius: BorderRadius.circular(12),
              onTap: upcoming.isEmpty
                  ? null
                  : () => openUpcoming(context, now: now),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.event_note_rounded,
                      size: 20,
                      color: urgent ? AppColors.red : AppColors.text2,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        summary,
                        key: const Key('upcoming-summary'),
                        style: TextStyle(fontSize: 14, color: AppColors.text),
                      ),
                    ),
                    if (upcoming.isNotEmpty)
                      Icon(Icons.chevron_right_rounded, color: AppColors.text3),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pantalla "Próximos pagos" (HU-18, HU-23).
///
/// Lista los compromisos de tarjetas y deudas que calcula [computeUpcoming],
/// ordenados por días restantes, con lo que toca pagar y su estado:
/// - Cubierto: ya hay pagos que lo cubren.
/// - Urgente: faltan [UpcomingPayment.urgentDays] días o menos.
/// - Pendiente: cualquier otro caso.
///
/// Tocar una fila abre el detalle de su tarjeta o deuda.
class UpcomingScreen extends StatelessWidget {
  final DateTime? now;

  const UpcomingScreen({super.key, this.now});

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final upcoming = watchUpcoming(context, now) ?? const [];
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        foregroundColor: AppColors.text,
        elevation: 0,
        title: Text(s.upcomingTitle),
      ),
      body: upcoming.isEmpty
          ? Center(
              child: Text(
                s.noUpcoming,
                key: const Key('upcoming-empty'),
                style: TextStyle(fontSize: 14, color: AppColors.text3),
              ),
            )
          : ListView(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              children: [
                for (var i = 0; i < upcoming.length; i++)
                  _UpcomingRow(
                    key: Key(
                      'upcoming-${upcoming[i].kind.name}-'
                      '${upcoming[i].sourceId}',
                    ),
                    item: upcoming[i],
                    isLast: i == upcoming.length - 1,
                  ),
              ],
            ),
    );
  }
}

/// Texto del vencimiento: hoy, mañana o en N días, con la fecha.
String upcomingDueText(AppStrings s, UpcomingPayment item) {
  final date = FormatUtils.shortDate(item.dueDate);
  if (item.daysLeft <= 0) return AppStrings.fill(s.upcomingDueToday, [date]);
  if (item.daysLeft == 1) {
    return AppStrings.fill(s.upcomingDueTomorrow, [date]);
  }
  return AppStrings.fill(s.upcomingDueIn, [item.daysLeft, date]);
}

/// Estado para mostrar: cubierto, urgente o pendiente.
({String label, Color color}) upcomingStatus(
  AppStrings s,
  UpcomingPayment item,
) {
  if (item.isPaid) return (label: s.upcomingCovered, color: AppColors.green);
  if (item.isUrgent) return (label: s.upcomingUrgent, color: AppColors.red);
  return (label: s.debtPending, color: AppColors.text2);
}

class _UpcomingRow extends StatelessWidget {
  final UpcomingPayment item;
  final bool isLast;

  const _UpcomingRow({super.key, required this.item, required this.isLast});

  void _open(BuildContext context) {
    final id = item.sourceId;
    if (id == null) return;
    if (item.kind == UpcomingKind.card) {
      openCardDetail(context, id);
    } else {
      openDebtDetail(context, id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final status = upcomingStatus(s, item);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _open(context),
        highlightColor: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            border: isLast
                ? null
                : Border(bottom: BorderSide(color: AppColors.hair, width: 1)),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.surfaceHi,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  item.kind == UpcomingKind.card ? '💳' : '🧾',
                  style: const TextStyle(fontSize: 20),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, color: AppColors.text),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      upcomingDueText(s, item),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: AppColors.text3),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    FormatUtils.money(item.displayAmount),
                    style: TextStyle(fontSize: 14, color: AppColors.text),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    status.label,
                    key: Key(
                      'upcoming-status-${item.kind.name}-${item.sourceId}',
                    ),
                    style: TextStyle(fontSize: 12, color: status.color),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
