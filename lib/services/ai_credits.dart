import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/number_parsers.dart';
import 'auth_api.dart';

final NumberFormat _creditFormat = NumberFormat('0.#');

/// Latest balance from the server, shared by every screen that uses AI credits.
final ValueNotifier<AiCreditUsage?> aiCredits = ValueNotifier<AiCreditUsage?>(
  null,
);

/// Keeps the shared balance current when a response or error includes usage.
void publishAiCredits(dynamic usage) {
  if (usage is Map<String, dynamic>) {
    aiCredits.value = AiCreditUsage.fromJson(usage);
  }
}

/// Decided by the server: [empty] means the balance cannot pay for another AI
/// request, even if a little is left.
enum AiCreditLevel { normal, low, empty }

enum AiCreditNoticeKind { starter, low, empty }

class AiCreditNotice {
  final AiCreditNoticeKind kind;
  final String text;
  final bool offerPremium;

  const AiCreditNotice({
    required this.kind,
    required this.text,
    required this.offerPremium,
  });
}

const String _seenNoticesKeyPrefix = 'hisabniti.aiCreditNotices';

/// The starter message is shown once per account. The others can return with
/// each monthly renewal.
Future<String> _seenNoticeKey(
  AiCreditNoticeKind kind,
  AiCreditUsage usage,
) async {
  final userId = (await getStoredUser())?['id'];
  final period = kind == AiCreditNoticeKind.starter ? 'always' : usage.resetAt;
  return '$_seenNoticesKeyPrefix.$userId.${kind.name}.$period';
}

Future<bool> hasSeenAiCreditNotice(
  AiCreditNoticeKind kind,
  AiCreditUsage usage,
) async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getBool(await _seenNoticeKey(kind, usage)) ?? false;
}

Future<void> markAiCreditNoticeSeen(
  AiCreditNoticeKind kind,
  AiCreditUsage usage,
) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(await _seenNoticeKey(kind, usage), true);
}

class AiCreditUsage {
  final bool enabled;

  /// Monthly credits used and included. Starter credits are not part of these.
  final double used;
  final double limit;

  /// Everything the user can spend now.
  final double remaining;
  final double? monthlyRemaining;
  final double starterRemaining;
  final AiCreditLevel level;
  final double? charged;
  final String? resetAt;

  const AiCreditUsage({
    required this.enabled,
    required this.used,
    required this.limit,
    required this.remaining,
    this.monthlyRemaining,
    this.starterRemaining = 0,
    this.level = AiCreditLevel.normal,
    this.charged,
    this.resetAt,
  });

  factory AiCreditUsage.fromJson(dynamic value) {
    final json = value is Map<String, dynamic>
        ? value
        : const <String, dynamic>{};
    final remaining = parseDouble(json['remaining']);
    return AiCreditUsage(
      enabled: json['enabled'] == true,
      used: parseDouble(json['used']),
      limit: parseDouble(json['limit']),
      remaining: remaining,
      monthlyRemaining: parseOptionalDouble(json['monthly_remaining']),
      starterRemaining: parseDouble(json['starter_remaining']),
      level: switch (json['level']) {
        'low' => AiCreditLevel.low,
        'empty' => AiCreditLevel.empty,
        'normal' => AiCreditLevel.normal,
        // An older server does not send a level.
        _ => remaining > 0 ? AiCreditLevel.normal : AiCreditLevel.empty,
      },
      charged: parseOptionalDouble(json['charged']),
      resetAt: json['reset_at']?.toString(),
    );
  }

  bool get isOut => level == AiCreditLevel.empty;

  /// Where the total comes from, for example "11.8 of 15 monthly · 50.0 starter".
  String? get breakdown {
    final monthly = monthlyRemaining;
    if (monthly == null) return null;
    final parts = [
      if (limit > 0)
        '${monthly.toStringAsFixed(1)} of ${_creditFormat.format(limit)} monthly',
      if (starterRemaining > 0)
        '${starterRemaining.toStringAsFixed(1)} starter',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// When credits return, for example "You get 15 more free credits on 10 Feb 2027."
  String renewalText({required bool premium}) {
    if (limit <= 0) return '';
    final date = DateTime.tryParse(resetAt ?? '')?.toLocal();
    final when = date == null
        ? 'next month'
        : 'on ${DateFormat('d MMM y').format(date)}';
    return premium
        ? 'Your monthly credits renew $when.'
        : 'You get ${_creditFormat.format(limit)} more free credits $when.';
  }

  /// One short message for the current balance, or null when none is needed.
  AiCreditNotice? notice({required bool premium}) {
    final renewal = renewalText(premium: premium);
    if (isOut) {
      return AiCreditNotice(
        kind: AiCreditNoticeKind.empty,
        text: [
          'Not enough AI credits.',
          if (renewal.isNotEmpty) renewal,
          'You can still add transactions step by step.',
        ].join(' '),
        offerPremium: !premium,
      );
    }
    if (level == AiCreditLevel.low) {
      return AiCreditNotice(
        kind: AiCreditNoticeKind.low,
        text:
            'You have ${_creditFormat.format(remaining)} AI credits left. '
                    '$renewal'
                .trim(),
        offerPremium: !premium,
      );
    }
    if (!premium && starterRemaining > 0) {
      return AiCreditNotice(
        kind: AiCreditNoticeKind.starter,
        text:
            'You have ${_creditFormat.format(starterRemaining)} free starter AI credits. They never expire.',
        offerPremium: false,
      );
    }
    return null;
  }
}
