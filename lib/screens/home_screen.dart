import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../providers/income_provider.dart';
import '../providers/movement_provider.dart';
import '../utils/app_colors.dart';
import '../utils/app_strings.dart';
import '../utils/format_utils.dart';
import '../utils/month_summary.dart';
import '../widgets/cards_section.dart';
import '../widgets/category_picker_sheet.dart';
import '../widgets/debts_section.dart';
import '../widgets/move_row.dart';
import '../widgets/upcoming_section.dart';
import 'movements_screen.dart' show HistoryEntry, buildHistory;

/// Inicio: balance, ingresos, gastos y movimientos del mes elegido.
///
/// Lee [MovementProvider] e [IncomeProvider], así que se actualiza en
/// cuanto se guarda, edita, importa o borra un registro (D-05).
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late DateTime _selectedMonth;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedMonth = DateTime(now.year, now.month);
  }

  void _changeMonth(int delta) {
    setState(() {
      _selectedMonth = DateTime(
        _selectedMonth.year,
        _selectedMonth.month + delta,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final movements = context.watch<MovementProvider>();
    final incomes = context.watch<IncomeProvider>();
    final month = _selectedMonth;

    final monthMoves = buildHistory(
      movements.forMonth(month),
      incomes.forMonth(month),
    );
    // HU-09: ingresos − gastos − pagos de tarjeta o deuda del mes.
    // Los pagos se guardan aparte para no contarlos como gasto (UT-38).
    final summary = MonthSummary.of(
      movements.movements,
      incomes.incomes,
      month,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppColors.systemOverlay,
      child: ColoredBox(
        color: AppColors.bg,
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: const EdgeInsets.only(bottom: 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _Header(),
              _Hero(
                income: summary.income,
                expenses: summary.expenses,
                cardPayments: summary.cardPayments,
                selectedMonth: _selectedMonth,
                onMonthChange: _changeMonth,
              ),
              _MovementsSection(moves: monthMoves),
              const UpcomingSection(),
              const CardsSection(),
              const DebtsSection(),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Header ─────────────────────────────────────────────────────

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        MediaQuery.of(context).padding.top + 20,
        20,
        20,
      ),
      child: RichText(
        text: TextSpan(
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w600,
            color: AppColors.text,
            letterSpacing: -0.4,
          ),
          children: [
            const TextSpan(text: 'kopay'),
            TextSpan(
              text: '.',
              style: TextStyle(color: AppColors.green),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Hero: saldo, ingresos y gastos del mes ─────────────────────

class _Hero extends StatelessWidget {
  final double income;
  final double expenses;
  final double cardPayments;
  final DateTime selectedMonth;
  final void Function(int) onMonthChange;

  const _Hero({
    required this.income,
    required this.expenses,
    required this.cardPayments,
    required this.selectedMonth,
    required this.onMonthChange,
  });

  @override
  Widget build(BuildContext context) {
    final balance = income - expenses - cardPayments;
    final isPositive = balance >= 0;
    final color = isPositive ? AppColors.green : AppColors.red;
    final s = AppStrings.of(context);
    final balStr = FormatUtils.money(balance);
    final balMain = balStr.contains('.') ? balStr.split('.').first : balStr;
    final balDec = balStr.contains('.') ? '.${balStr.split('.').last}' : '';

    final now = DateTime.now();
    final isCurrentMonth =
        selectedMonth.year == now.year && selectedMonth.month == now.month;
    final monthLabel = FormatUtils.monthYear(selectedMonth);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  s.monthBalance,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: AppColors.text3,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: _MonthNav(
                      label: monthLabel,
                      isCurrentMonth: isCurrentMonth,
                      onPrev: () => onMonthChange(-1),
                      onNext: () => onMonthChange(1),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Se reduce si el importe no cabe (montos grandes o US$).
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                if (!isPositive)
                  Text(
                    '−',
                    style: TextStyle(
                      fontSize: 32,
                      color: color,
                      letterSpacing: -1,
                      height: 1.4,
                    ),
                  ),
                Text(
                  balMain,
                  key: const Key('home-balance'),
                  style: TextStyle(
                    fontSize: 52,
                    fontWeight: FontWeight.w500,
                    color: color,
                    letterSpacing: -2.2,
                    height: 1,
                  ),
                ),
                Text(
                  balDec,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w500,
                    color: color,
                    letterSpacing: -0.8,
                    height: 1,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _BalanceStat(
                  label: s.income,
                  value: FormatUtils.moneyCompact(income),
                  valueColor: AppColors.green,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _BalanceStat(
                  label: s.expenses,
                  value: FormatUtils.moneyCompact(expenses),
                  valueColor: AppColors.text,
                ),
              ),
              // Los pagos van en la misma fila para que el saldo de
              // HU-09 se entienda sin empujar el resto de Inicio hacia
              // el botón +.
              if (cardPayments > 0) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: _BalanceStat(
                    key: const Key('home-payments'),
                    label: s.payments,
                    value: FormatUtils.moneyCompact(cardPayments),
                    valueColor: AppColors.text,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

// ── Movimientos del mes ────────────────────────────────────────

class _MovementsSection extends StatelessWidget {
  final List<HistoryEntry> moves;

  const _MovementsSection({required this.moves});

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _HomeSectionHeader(
            title: s.movementsHeader,
            count: moves.length,
            accent: AppColors.green,
          ),
          const SizedBox(height: 4),
          if (moves.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                s.noMovementsMonth,
                style: TextStyle(fontSize: 13, color: AppColors.text3),
              ),
            )
          else
            for (var i = 0; i < moves.length; i++)
              _homeRow(context, moves[i], isLast: i == moves.length - 1),
        ],
      ),
    );
  }
}

/// Fila de Inicio con el mismo emoji y subtítulo que el historial.
Widget _homeRow(
  BuildContext context,
  HistoryEntry entry, {
  required bool isLast,
}) {
  final m = entry.asMovement;
  final kind = entry.isIncome
      ? AppStrings.of(context).incomeKind
      : m.category.toLowerCase();
  return MoveRow(
    key: Key('home-${entry.isIncome ? 'income' : 'movement'}-${m.id}'),
    emoji: entry.isIncome ? '💼' : categoryEmoji(m.category),
    title: m.description,
    subtitle: '$kind · ${FormatUtils.shortDate(m.date)}',
    amountLabel: FormatUtils.moneyCompact(m.amount),
    isPositive: !m.isExpense,
    isLast: isLast,
  );
}

class _HomeSectionHeader extends StatelessWidget {
  final String title;
  final Color accent;
  final int? count;

  const _HomeSectionHeader({
    required this.title,
    required this.accent,
    this.count,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 3,
          height: 14,
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: AppColors.text,
            letterSpacing: -0.2,
          ),
        ),
        if (count != null) ...[
          const SizedBox(width: 7),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: AppColors.surfaceHi,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '$count',
              style: TextStyle(fontSize: 10, color: AppColors.text3),
            ),
          ),
        ],
      ],
    );
  }
}

// ── Selector de mes ────────────────────────────────────────────

class _MonthNav extends StatelessWidget {
  final String label;
  final bool isCurrentMonth;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  const _MonthNav({
    required this.label,
    required this.isCurrentMonth,
    required this.onPrev,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          key: const Key('month-prev'),
          onTap: onPrev,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Icon(
              Icons.chevron_left_rounded,
              color: AppColors.text,
              size: 26,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: isCurrentMonth
                ? AppColors.green.withValues(alpha: 0.15)
                : AppColors.hair2,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: isCurrentMonth ? AppColors.green : AppColors.text,
              letterSpacing: -0.3,
            ),
          ),
        ),
        GestureDetector(
          key: const Key('month-next'),
          onTap: onNext,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Icon(
              Icons.chevron_right_rounded,
              color: AppColors.text,
              size: 26,
            ),
          ),
        ),
      ],
    );
  }
}

// ── Chip de ingresos / gastos ──────────────────────────────────

class _BalanceStat extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;

  const _BalanceStat({
    super.key,
    required this.label,
    required this.value,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: AppColors.text3,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: valueColor,
              letterSpacing: -0.4,
            ),
          ),
        ],
      ),
    );
  }
}
