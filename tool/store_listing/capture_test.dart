// Generates store artwork from the app's Flutter pages with synthetic API data.
// Run with: flutter test --no-pub tool/store_listing/capture_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:http/src/client.dart' show runWithClient;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:hisabniti_app/pages/dashboard_page.dart';
import 'package:hisabniti_app/pages/transactions_page.dart';
import 'package:hisabniti_app/pages/budget_page.dart';
import 'package:hisabniti_app/pages/goals_page.dart';
import 'package:hisabniti_app/theme/app_theme.dart';

Map<String, dynamic> fixture(Uri uri) {
  final path = uri.path;
  final transactions = [
    {
      'id': 1,
      'type': 'expense',
      'amount': 1250,
      'note': 'Weekly groceries',
      'category_name': 'Groceries',
      'account': 'Main bank',
      'date': '2027-01-12',
    },
    {
      'id': 2,
      'type': 'income',
      'amount': 85000,
      'note': 'Monthly salary',
      'category_name': 'Salary',
      'account': 'Main bank',
      'date': '2027-01-11',
    },
    {
      'id': 3,
      'type': 'expense',
      'amount': 799,
      'note': 'Internet bill',
      'category_name': 'Utilities',
      'account': 'Main bank',
      'date': '2027-01-10',
    },
    {
      'id': 4,
      'type': 'expense',
      'amount': 450,
      'note': 'Coffee and lunch',
      'category_name': 'Dining',
      'account': 'Main bank',
      'date': '2027-01-09',
    },
    {
      'id': 5,
      'type': 'expense',
      'amount': 2100,
      'note': 'Metro pass',
      'category_name': 'Transport',
      'account': 'Main bank',
      'date': '2027-01-08',
    },
  ];
  dynamic data;
  if (path.endsWith('/dashboard/summary')) {
    data = {
      for (final e in {
        'totalBalance': 124500,
        'totalIncome': 85000,
        'totalExpenses': 28450,
        'accountOutflow': 28450,
        'netCashFlow': 56550,
        'totalSavings': 56550,
        'savingsRate': 66.5,
        'totalLiabilities': 18000,
      }.entries)
        e.key: {
          'value': e.value,
          'previousValue': e.value * .9,
          'changePercent': 11.1,
        },
      'openingBalance': 67950,
    };
  } else if (path.endsWith('/accounts')) {
    data = [
      {
        'id': 1,
        'name': 'Main bank',
        'account_name': 'Main bank',
        'type': 'bank',
        'balance': 124500,
      },
    ];
  } else if (path.endsWith('/transactions')) {
    data = transactions;
  } else if (path.endsWith('/budgets')) {
    data = [
      {
        'id': 1,
        'name': 'Groceries',
        'category_id': 1,
        'category_name': 'Groceries',
        'amount': 10000,
        'used': 6250,
        'spent': 6250,
        'remaining': 3750,
        'progress': 62.5,
        'period': 'monthly',
        'status': 'active',
        'days_remaining': 18,
        'start_date': '2027-01-01',
      },
      {
        'id': 2,
        'name': 'Dining',
        'category_id': 2,
        'category_name': 'Dining',
        'amount': 5000,
        'used': 2100,
        'spent': 2100,
        'remaining': 2900,
        'progress': 42,
        'period': 'monthly',
        'status': 'active',
        'days_remaining': 18,
        'start_date': '2027-01-01',
      },
      {
        'id': 3,
        'name': 'Transport',
        'category_id': 3,
        'category_name': 'Transport',
        'amount': 4000,
        'used': 1200,
        'spent': 1200,
        'remaining': 2800,
        'progress': 30,
        'period': 'monthly',
        'status': 'active',
        'days_remaining': 18,
        'start_date': '2027-01-01',
      },
    ];
  } else if (path.endsWith('/goals')) {
    data = [
      {
        'id': 1,
        'name': 'Emergency fund',
        'icon': '₹',
        'target_amount': 150000,
        'contributed_amount': 90000,
        'priority': 'HIGH',
        'status': 'ACTIVE',
        'color': '#0868B2',
      },
      {
        'id': 2,
        'name': 'Holiday trip',
        'icon': '₹',
        'target_amount': 60000,
        'contributed_amount': 24000,
        'priority': 'MEDIUM',
        'status': 'ACTIVE',
        'color': '#6C5CE7',
      },
    ];
  } else if (path.endsWith('/categories')) {
    data = [
      {'id': 1, 'name': 'Groceries', 'type': 'expense'},
      {'id': 2, 'name': 'Dining', 'type': 'expense'},
      {'id': 3, 'name': 'Transport', 'type': 'expense'},
    ];
  } else if (path.endsWith('/dashboard/expense-category')) {
    data = {
      'total': 28450,
      'items': [
        {
          'id': 1,
          'name': 'Groceries',
          'amount': 12500,
          'percentage': 44,
          'color': '#6C5CE7',
        },
        {
          'id': 2,
          'name': 'Housing',
          'amount': 9500,
          'percentage': 33,
          'color': '#0868B2',
        },
      ],
    };
  } else if (path.endsWith('/dashboard/summary')) {
    data = {};
  } else if (path.endsWith('/financial-health-score')) {
    data = {'score': 78, 'label': 'Good', 'drivers': []};
  } else {
    data = [];
  }
  return {
    'data': data,
    'meta': {'total': data is List ? data.length : 0, 'has_more': false},
  };
}

final logoBytes = File('assets/brand/logo_mark.png').readAsBytesSync();

class Artwork extends StatelessWidget {
  const Artwork({
    super.key,
    required this.title,
    required this.subtitle,
    required this.page,
  });
  final String title;
  final String subtitle;
  final Widget page;

  @override
  Widget build(BuildContext context) => Material(
    child: Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xffe8f5ff), Color(0xffb5dff7), Color(0xff80bfe8)],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -110,
            right: -100,
            child: Container(
              width: 250,
              height: 250,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white38, width: 2),
              ),
            ),
          ),
          Positioned(
            top: 23,
            left: 24,
            child: Row(
              children: [
                Image.memory(logoBytes, width: 22, height: 22),
                const SizedBox(width: 7),
                const Text(
                  'HisabNiti',
                  style: TextStyle(
                    fontFamily: 'Artwork',
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: Color(0xff07558f),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            top: 58,
            left: 24,
            right: 20,
            child: Text(
              title,
              style: const TextStyle(
                fontFamily: 'Artwork',
                fontSize: 31,
                height: 1.05,
                fontWeight: FontWeight.bold,
                color: Color(0xff123653),
              ),
            ),
          ),
          Positioned(
            top: 99,
            left: 25,
            right: 20,
            child: Text(
              subtitle,
              style: const TextStyle(
                fontFamily: 'Artwork',
                fontSize: 15,
                color: Color(0xff245573),
              ),
            ),
          ),
          Positioned(
            top: 145,
            left: 35,
            right: 35,
            bottom: -12,
            child: Container(
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: const Color(0xff123653),
                borderRadius: BorderRadius.circular(24),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x550e3b60),
                    blurRadius: 16,
                    offset: Offset(0, 5),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(19),
                child: FittedBox(
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: 405,
                    height: 720,
                    child: MediaQuery(
                      data: const MediaQueryData(
                        size: Size(405, 720),
                        devicePixelRatio: 1,
                      ),
                      child: page,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Render four store images with synthetic data', (tester) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    GoogleFonts.config.allowRuntimeFetching = false;
    final iconLoader = FontLoader('MaterialIcons')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File(
              '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
            ).readAsBytesSync(),
          ),
        ),
      );
    await tester.runAsync(() => iconLoader.load());
    final artworkLoader = FontLoader('Artwork')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File('/System/Library/Fonts/Supplemental/Arial.ttf')
                .readAsBytesSync(),
          ),
        ),
      );
    await tester.runAsync(() => artworkLoader.load());
    tester.view.physicalSize = const Size(405, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final key = GlobalKey();
    final pages = <(String, String, String, Widget)>[
      (
        '01-overview',
        'Your money at a glance',
        'See your financial overview in one place.',
        const DashboardPage(),
      ),
      (
        '02-transactions',
        'Track transactions',
        'Review income and everyday spending.',
        const TransactionsPage(),
      ),
      (
        '03-budgets',
        'Plan your budgets',
        'Keep an eye on category spending.',
        const BudgetPage(),
      ),
      (
        '04-goals',
        'Build savings goals',
        'Track progress toward your milestones.',
        const GoalsPage(),
      ),
    ];
    await runWithClient(
      () async {
        for (final item in [pages.first, ...pages]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              home: RepaintBoundary(
                key: key,
                child: Artwork(
                  title: item.$2,
                  subtitle: item.$3,
                  page: item.$4,
                ),
              ),
            ),
          );
          await tester.runAsync(() async {
            await precacheImage(
              MemoryImage(logoBytes),
              tester.element(find.byType(Artwork)),
            );
          });
          for (var i = 0; i < 12; i++) {
            await tester.pump(const Duration(milliseconds: 150));
          }
          if (item.$1 == '02-transactions') {
            await tester.drag(
              find.byType(TransactionsPage),
              const Offset(0, -320),
            );
          } else if (item.$1 == '04-goals') {
            await tester.drag(find.byType(GoalsPage), const Offset(0, -260));
          }
          for (var i = 0; i < 8; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          await tester.runAsync(() async {
            final boundary =
                key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final image = await boundary.toImage(pixelRatio: 8 / 3);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final output = Directory('store_listing')
              ..createSync(recursive: true);
            File('${output.path}/${item.$1}.png')
                .writeAsBytesSync(bytes!.buffer.asUint8List());
            image.dispose();
          });
          await tester.pumpWidget(const SizedBox.shrink());
        }
      },
      () => MockClient(
        (request) async => http.Response(
          jsonEncode(fixture(request.url)),
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
  });
}
