import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../constants/branding.dart';
import '../services/auth_api.dart';
import '../services/exports_api.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  final _currency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );
  late int _year;
  AnnualReport? _report;
  bool _loading = true;
  String? _working;
  String? _error;

  @override
  void initState() {
    super.initState();
    _year = DateTime.now().year;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final report = await getAnnualReport(_year);
      if (mounted) {
        setState(() => _report = report);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is ApiException
              ? error.message
              : 'Could not load the annual report.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _shareDownload({
    required String key,
    required String filename,
    required Future<ApiDownload> Function() download,
  }) async {
    setState(() {
      _working = key;
      _error = null;
    });
    try {
      final result = await download();
      final directory = await getTemporaryDirectory();
      final file = File('${directory.path}/$filename');
      await file.writeAsBytes(result.bytes, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: result.contentType)],
          subject: filename,
          text: 'Sensitive financial export from ${Branding.productName}. Store and share it carefully.',
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is ApiException
              ? error.message
              : 'Could not prepare the export.',
        );
      }
    } finally {
      if (mounted) setState(() => _working = null);
    }
  }

  Future<void> _shareJson() async {
    final report = _report;
    if (report == null) return;
    setState(() => _working = 'json');
    try {
      final directory = await getTemporaryDirectory();
      final filename = 'hisabniti-tax-report-${report.year}.json';
      final file = File('${directory.path}/$filename');
      await file.writeAsString(
        const JsonEncoder.withIndent('  ').convert({
          'year': report.year,
          'period': {'from': report.periodFrom, 'to': report.periodTo},
          'totals': {
            'income': report.income,
            'expenses': report.expenses,
            'transfers': report.transfers,
            'transactionCount': report.transactionCount,
          },
          'categories': [
            for (final item in report.categories)
              {
                'type': item.type,
                'category': item.category,
                'transactionCount': item.transactionCount,
                'amount': item.amount,
              },
          ],
          'generatedAt': report.generatedAt?.toIso8601String(),
        }),
        flush: true,
      );
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/json')],
          subject: filename,
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not prepare the report data.');
      }
    } finally {
      if (mounted) setState(() => _working = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppShell(
      title: 'Reports',
      sub: 'Annual summaries, exports and data portability',
      selectedId: 'reports',
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 104),
          children: [
            _intro(),
            if (_error != null) ...[const SizedBox(height: 12), _errorCard()],
            const SizedBox(height: 12),
            _summary(),
            const SizedBox(height: 12),
            _breakdown(),
            const SizedBox(height: 12),
            _exports(),
          ],
        ),
      ),
    );
  }

  Widget _intro() => FinCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'ANNUAL FINANCIAL SUMMARY',
          style: textStyle(
            AppTextSizes.caption,
            weight: FontWeight.w800,
            color: AppColors.primary,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Understand your year and keep a copy of your data',
          style: ink(AppTextSizes.title, weight: FontWeight.w700),
        ),
        const SizedBox(height: 7),
        Text(
          'Exports contain sensitive financial information. Save and share downloaded files carefully.',
          style: muted(AppTextSizes.small),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<int>(
          initialValue: _year,
          decoration: const InputDecoration(labelText: 'Report year'),
          items: [
            for (
              var year = DateTime.now().year;
              year >= DateTime.now().year - 7;
              year--
            )
              DropdownMenuItem(value: year, child: Text('$year')),
          ],
          onChanged: _working != null
              ? null
              : (value) {
                  if (value == null || value == _year) return;
                  setState(() => _year = value);
                  _load();
                },
        ),
      ],
    ),
  );

  Widget _summary() {
    final report = _report;
    final values = [
      ('Income', report?.income, AppColors.successInk),
      ('Expenses', report?.expenses, AppColors.dangerInk),
      (
        'Net',
        report == null ? null : report.income - report.expenses,
        AppColors.primary,
      ),
      ('Transactions', report?.transactionCount.toDouble(), AppColors.ink),
    ];
    return LayoutBuilder(
      builder: (context, constraints) => Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final value in values)
            SizedBox(
              width: constraints.maxWidth >= 640
                  ? (constraints.maxWidth - 30) / 4
                  : (constraints.maxWidth - 10) / 2,
              child: FinCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(value.$1, style: muted(AppTextSizes.small)),
                    const SizedBox(height: 7),
                    Text(
                      _loading || value.$2 == null
                          ? '—'
                          : value.$1 == 'Transactions'
                          ? '${value.$2!.toInt()}'
                          : _currency.format(value.$2),
                      style: textStyle(
                        AppTextSizes.title,
                        weight: FontWeight.w700,
                        color: value.$3,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _breakdown() {
    final items = (_report?.categories ?? const <AnnualReportCategory>[])
        .where((item) => item.type == 'income' || item.type == 'expense')
        .toList();
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Income and expense breakdown',
            style: ink(AppTextSizes.title, weight: FontWeight.w700),
          ),
          if (_report != null)
            Text(
              '${_report!.periodFrom} to ${_report!.periodTo}',
              style: muted(AppTextSizes.small),
            ),
          const SizedBox(height: 10),
          if (_loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              ),
            )
          else if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'No income or expense activity is available for $_year.',
                style: muted(AppTextSizes.small),
              ),
            )
          else
            for (final item in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(
                  item.type == 'income'
                      ? Icons.south_west_rounded
                      : Icons.north_east_rounded,
                  color: item.type == 'income'
                      ? AppColors.success
                      : AppColors.danger,
                ),
                title: Text(item.category),
                subtitle: Text(
                  '${item.transactionCount} transaction${item.transactionCount == 1 ? '' : 's'}',
                ),
                trailing: Text(
                  _currency.format(item.amount),
                  style: ink(AppTextSizes.body, weight: FontWeight.w700),
                ),
              ),
          if (_report?.generatedAt != null) ...[
            const Divider(),
            Text(
              'Generated ${DateFormat.yMMMd().add_jm().format(_report!.generatedAt!.toLocal())}',
              style: muted(AppTextSizes.caption),
            ),
          ],
        ],
      ),
    );
  }

  Widget _exports() => FinCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Download your records',
          style: ink(AppTextSizes.title, weight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'Use your device share sheet to save a copy or send it to another app.',
          style: muted(AppTextSizes.small),
        ),
        const SizedBox(height: 14),
        _exportTile(
          icon: Icons.table_view_outlined,
          title: 'All transactions (CSV)',
          subtitle: 'Complete transaction history for spreadsheets or backup.',
          keyName: 'csv',
          onTap: () => _shareDownload(
            key: 'csv',
            filename: 'hisabniti-transactions-all.csv',
            download: downloadTransactionsCsv,
          ),
        ),
        _exportTile(
          icon: Icons.picture_as_pdf_outlined,
          title: '$_year financial summary (PDF)',
          subtitle:
              'Annual totals and leading categories in a portable document.',
          keyName: 'pdf',
          onTap: () => _shareDownload(
            key: 'pdf',
            filename: 'hisabniti-financial-summary-$_year.pdf',
            download: () => downloadAnnualSummaryPdf(_year),
          ),
        ),
        _exportTile(
          icon: Icons.data_object_rounded,
          title: '$_year report data (JSON)',
          subtitle: 'Structured annual data for archives or tax preparation.',
          keyName: 'json',
          onTap: _shareJson,
        ),
      ],
    ),
  );

  Widget _exportTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required String keyName,
    required VoidCallback onTap,
  }) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon, color: AppColors.primary),
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: _working == keyName
        ? const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.ios_share_rounded),
    enabled: _working == null && !_loading,
    onTap: onTap,
  );

  Widget _errorCard() => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.danger.withValues(alpha: .08),
      borderRadius: AppRadii.control,
    ),
    child: Text(
      _error!,
      style: textStyle(AppTextSizes.small, color: AppColors.dangerInk),
    ),
  );
}
