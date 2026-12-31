import '../constants/api.dart';
import 'auth_api.dart';

class AnnualReportCategory {
  final String type;
  final String category;
  final int transactionCount;
  final double amount;

  const AnnualReportCategory({
    required this.type,
    required this.category,
    required this.transactionCount,
    required this.amount,
  });

  factory AnnualReportCategory.fromJson(Map<String, dynamic> json) =>
      AnnualReportCategory(
        type: json['type']?.toString() ?? '',
        category: json['category']?.toString() ?? 'Uncategorized',
        transactionCount: (json['transactionCount'] as num?)?.toInt() ?? 0,
        amount: (json['amount'] as num?)?.toDouble() ?? 0,
      );
}

class AnnualReport {
  final int year;
  final String periodFrom;
  final String periodTo;
  final double income;
  final double expenses;
  final double transfers;
  final int transactionCount;
  final List<AnnualReportCategory> categories;
  final DateTime? generatedAt;

  const AnnualReport({
    required this.year,
    required this.periodFrom,
    required this.periodTo,
    required this.income,
    required this.expenses,
    required this.transfers,
    required this.transactionCount,
    required this.categories,
    required this.generatedAt,
  });

  factory AnnualReport.fromJson(Map<String, dynamic> json) {
    final period = json['period'] is Map
        ? Map<String, dynamic>.from(json['period'] as Map)
        : const <String, dynamic>{};
    final totals = json['totals'] is Map
        ? Map<String, dynamic>.from(json['totals'] as Map)
        : const <String, dynamic>{};
    final categories = json['categories'] is List
        ? (json['categories'] as List)
              .whereType<Map>()
              .map(
                (value) => AnnualReportCategory.fromJson(
                  Map<String, dynamic>.from(value),
                ),
              )
              .toList()
        : const <AnnualReportCategory>[];
    return AnnualReport(
      year: (json['year'] as num?)?.toInt() ?? DateTime.now().year,
      periodFrom: period['from']?.toString() ?? '',
      periodTo: period['to']?.toString() ?? '',
      income: (totals['income'] as num?)?.toDouble() ?? 0,
      expenses: (totals['expenses'] as num?)?.toDouble() ?? 0,
      transfers: (totals['transfers'] as num?)?.toDouble() ?? 0,
      transactionCount: (totals['transactionCount'] as num?)?.toInt() ?? 0,
      categories: categories,
      generatedAt: DateTime.tryParse(json['generatedAt']?.toString() ?? ''),
    );
  }
}

Future<AnnualReport> getAnnualReport(int year) async {
  final response = await apiGet(
    '${ApiConfig.apiBase}/api/v1/exports/tax-report?year=$year',
  );
  final data = response is Map ? response['data'] : null;
  if (data is! Map) {
    throw const ApiException('The annual report is unavailable', 500);
  }
  return AnnualReport.fromJson(Map<String, dynamic>.from(data));
}

Future<ApiDownload> downloadTransactionsCsv() =>
    apiDownload('${ApiConfig.apiBase}/api/v1/exports/transactions.csv');

Future<ApiDownload> downloadAnnualSummaryPdf(int year) =>
    apiDownload('${ApiConfig.apiBase}/api/v1/exports/summary.pdf?year=$year');
