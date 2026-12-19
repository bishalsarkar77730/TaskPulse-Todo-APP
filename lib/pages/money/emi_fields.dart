import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../controllers/finance.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'common.dart';
import 'form.dart';

const payInFull = 'Pay in full', convertToEmi = 'Convert to EMI', customTenure = 'Custom';
const emiTenures = ['3', '6', '9', '12', '18', '24', customTenure];

String emiLine(double principal, int months, double rate) {
  final plan = FinanceController.emiPlan(principal, months, rate);
  final cost = plan.interest > 0 ? '(${money(plan.interest)} interest)' : '(no interest)';
  return '${money(plan.monthly)} × $months months · total ${money(plan.total)} $cost';
}

String cardEmiDetails(Json loan) {
  final tenure = toDouble(loan['tenure']).toInt(), left = toDouble(loan['month_rem']).toInt();
  final rate = toDouble(loan['rate']);
  return [
    '${money(loan['monthly_pay'])} a month',
    if (tenure > 0) '${(tenure - left).clamp(0, tenure)} of $tenure paid',
    rate > 0 ? '${NumberFormat('0.##', 'en_US').format(rate)}% a year' : 'no-cost',
  ].join(' · ');
}

String startsLabel(String month) {
  final date = DateTime.tryParse('$month-01');
  return 'Starts ${date == null ? month : DateFormat('MMM yyyy', 'en_US').format(date)}';
}

class EmiInput {
  bool on = false;
  String tenure = '12';
  final custom = TextEditingController(), rate = TextEditingController(), fee = TextEditingController();

  int? get months {
    final value = int.tryParse(tenure == customTenure ? custom.text.trim() : tenure);
    return value != null && value >= 1 && value <= 60 ? value : null;
  }

  double? get yearly {
    if (rate.text.trim().isEmpty) return 0;
    final value = parseAmount(rate.text);
    return value != null && value >= 0 && value <= 100 ? value : null;
  }

  double? get charge {
    if (fee.text.trim().isEmpty) return 0;
    final value = parseAmount(fee.text);
    return value != null && value >= 0 ? value : null;
  }

  String? get problem {
    if (months == null) return 'Choose 1 to 60 months.';
    if (yearly == null) return 'Enter an interest rate from 0 to 100.';
    if (charge == null) return 'The fee can\'t be below zero.';
    return null;
  }

  void dispose() {
    custom.dispose();
    rate.dispose();
    fee.dispose();
  }
}

class EmiFields extends StatelessWidget {
  const EmiFields({super.key, required this.input, required this.amount, required this.onChanged});
  final EmiInput input;
  final double? amount;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final months = input.months, rate = input.yearly, amount = this.amount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Field(
          'How to pay',
          child: ChoiceChips(
            options: const [payInFull, convertToEmi],
            value: input.on ? convertToEmi : payInFull,
            onChanged: (v) {
              input.on = v == convertToEmi;
              onChanged();
            },
          ),
        ),
        if (input.on) ...[
          Field(
            'Tenure',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ChoiceChips(
                  options: emiTenures,
                  value: input.tenure,
                  labelOf: (v) => v == customTenure ? v : '$v months',
                  onChanged: (v) {
                    input.tenure = v;
                    onChanged();
                  },
                ),
                if (input.tenure == customTenure)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TextField(
                      controller: input.custom,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onChanged: (_) => onChanged(),
                      decoration: const InputDecoration(hintText: 'Months, 1 to 60'),
                    ),
                  ),
              ],
            ),
          ),
          Field(
            'Interest rate (% a year)',
            child: TextField(
              controller: input.rate,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.,]'))],
              onChanged: (_) => onChanged(),
              decoration: const InputDecoration(hintText: '0 for no-cost EMI'),
            ),
          ),
          Field(
            'Processing fee',
            child: TextField(
              controller: input.fee,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.,]'))],
              onChanged: (_) => onChanged(),
              decoration: InputDecoration(hintText: 'Optional', prefixText: currencySymbol),
            ),
          ),
          if (amount != null && amount > 0 && months != null && rate != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Semantics(
                liveRegion: true,
                child: Text(emiLine(amount, months, rate), style: context.text.bodyMedium),
              ),
            ),
        ],
      ],
    );
  }
}
