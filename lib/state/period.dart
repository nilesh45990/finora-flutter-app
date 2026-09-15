import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Port of finora-web/src/state/PeriodContext.tsx.
///
/// Global reporting period (month or custom date range), persisted to
/// `finora.period` like the web client. Widgets read [periodStore] and
/// rebuild via [ValueListenableBuilder]; the dashboard reloads on change.
enum PeriodMode { month, range }

class PeriodSelection {
  final PeriodMode mode;
  final String month; // YYYY-MM (month mode)
  final String fromDate; // YYYY-MM-DD (range mode)
  final String toDate; // YYYY-MM-DD (range mode)

  const PeriodSelection.month(this.month)
      : mode = PeriodMode.month,
        fromDate = '',
        toDate = '';

  const PeriodSelection.range(this.fromDate, this.toDate)
      : mode = PeriodMode.range,
        month = '';

  bool get isValid {
    if (mode == PeriodMode.month) {
      return RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(month);
    }
    return _isValidDate(fromDate) &&
        _isValidDate(toDate) &&
        fromDate.compareTo(toDate) <= 0;
  }

  static bool _isValidDate(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
    final parsed = DateTime.tryParse('${value}T00:00:00');
    if (parsed == null) return false;
    return formatDateOnly(parsed) == value;
  }

  /// Query params sent to every dashboard endpoint (mirrors `periodParams`).
  Map<String, String> toQuery() {
    if (mode == PeriodMode.month) return {'month': month};
    return {'fromDate': fromDate, 'toDate': toDate};
  }

  /// Cache-busting key mirroring `periodQueryKey` in Dashboard.tsx.
  String get key => '$month|$fromDate|$toDate';

  /// Pill label mirroring the web `label`.
  String get label {
    if (mode == PeriodMode.month) {
      final date = DateTime.tryParse('${month}-01T00:00:00');
      if (date == null) return month;
      return DateFormat('MMM y').format(date);
    }
    final fmt = DateFormat('d MMM y');
    final s = DateTime.tryParse('${fromDate}T00:00:00');
    final e = DateTime.tryParse('${toDate}T00:00:00');
    if (s == null || e == null) return '$fromDate – $toDate';
    return '${fmt.format(s)} – ${fmt.format(e)}';
  }

  Map<String, dynamic> toJson() => {
        'mode': mode == PeriodMode.month ? 'month' : 'range',
        if (mode == PeriodMode.month) 'month': month,
        if (mode == PeriodMode.range)
          ...{'fromDate': fromDate, 'toDate': toDate},
      };

  factory PeriodSelection.fromJson(Map<String, dynamic> json) {
    if (json['mode'] == 'range') {
      return PeriodSelection.range(
        json['fromDate']?.toString() ?? '',
        json['toDate']?.toString() ?? '',
      );
    }
    return PeriodSelection.month(json['month']?.toString() ?? '');
  }

  @override
  bool operator ==(Object other) =>
      other is PeriodSelection &&
      other.mode == mode &&
      other.month == month &&
      other.fromDate == fromDate &&
      other.toDate == toDate;

  @override
  int get hashCode => Object.hash(mode, month, fromDate, toDate);
}

String formatDateOnly(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

String currentMonthToken() {
  final now = DateTime.now();
  return '${now.year}-${now.month.toString().padLeft(2, '0')}';
}

const String _storageKey = 'finora.period';

class PeriodStore extends ValueNotifier<PeriodSelection> {
  PeriodStore() : super(PeriodSelection.month(currentMonthToken()));

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final next = PeriodSelection.fromJson(decoded);
        if (next.isValid) value = next;
      }
    } catch (_) {
      // Fall back to the current month.
    }
  }

  Future<void> setPeriod(PeriodSelection next) async {
    if (!next.isValid || next == value) return;
    value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_storageKey, jsonEncode(next.toJson()));
    } catch (_) {
      // Selection still works without storage.
    }
  }
}

/// Global period selection (mirrors the web PeriodProvider scope).
final PeriodStore periodStore = PeriodStore();
