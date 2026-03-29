import 'dart:convert';

import 'package:excel/excel.dart' as excel;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() => runApp(const CallLogApp());

class CallLogApp extends StatelessWidget {
  const CallLogApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'GM Read Phone',
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF0B7A75),
        brightness: Brightness.dark,
      ),
      scaffoldBackgroundColor: const Color(0xFF081318),
      useMaterial3: true,
    ),
    home: const CallLogHomePage(),
  );
}

class CallLogHomePage extends StatefulWidget {
  const CallLogHomePage({super.key});

  @override
  State<CallLogHomePage> createState() => _CallLogHomePageState();
}

class _CallLogHomePageState extends State<CallLogHomePage> {
  static const _channel = MethodChannel('gm_read_phone/call_log');
  bool _loading = true, _exporting = false, _hasPermission = false;
  String _query = '';
  String? _error;
  DateTime? _fromDate, _toDate;
  List<CallEntry> _entries = const [];

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _hasPermission =
          await _channel.invokeMethod<bool>('hasCallLogPermission') ?? false;
      if (_hasPermission) await _load();
      if (mounted && !_hasPermission) setState(() => _loading = false);
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message ?? 'Failed to initialize.';
      });
    }
  }

  Future<void> _requestPermission() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _hasPermission =
          await _channel.invokeMethod<bool>('requestCallLogPermission') ??
          false;
      if (_hasPermission) {
        await _load();
      } else if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Android did not grant call log access yet.';
        });
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message ?? 'Permission request failed.';
      });
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw =
          await _channel.invokeListMethod<Map<Object?, Object?>>(
            'getCallLogs',
          ) ??
          <Map<Object?, Object?>>[];
      final entries = raw.map(CallEntry.fromMap).toList()
        ..sort((a, b) => b.date.compareTo(a.date));
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loading = false;
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message ?? 'Failed to load call history.';
      });
    }
  }

  List<CallEntry> get _filteredEntries {
    final textQuery = _query.trim().toLowerCase();
    final phoneQuery = normalizePhone(_query);
    final from = _fromDate == null ? null : _startOfDay(_fromDate!);
    final to = _toDate == null ? null : _endOfDay(_toDate!);
    if (textQuery.isEmpty && phoneQuery.isEmpty && from == null && to == null) {
      return _entries;
    }
    return _entries.where((entry) {
      final textMatch =
          textQuery.isEmpty || entry.searchText.contains(textQuery);
      final phoneMatch =
          phoneQuery.isEmpty ||
          entry.phoneTokens.any((token) => token.contains(phoneQuery));
      final fromMatch = from == null || !entry.date.isBefore(from);
      final toMatch = to == null || !entry.date.isAfter(to);
      return textMatch && phoneMatch && fromMatch && toMatch;
    }).toList();
  }

  List<ContactSummary> get _summaries {
    final groups = <String, List<CallEntry>>{};
    for (final entry in _filteredEntries) {
      groups.putIfAbsent(entry.groupKey, () => []).add(entry);
    }
    final items = groups.values.map(ContactSummary.fromEntries).toList()
      ..sort((a, b) => b.totalSeconds.compareTo(a.totalSeconds));
    return items;
  }

  Future<void> _showExports() async {
    if (_exporting || (_summaries.isEmpty && _filteredEntries.isEmpty)) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ExportTile(
              label: 'Summary CSV with ;',
              onTap: () => _startExport(ExportKind.summaryCsv),
            ),
            _ExportTile(
              label: 'Summary XLSX',
              onTap: () => _startExport(ExportKind.summaryXlsx),
            ),
            _ExportTile(
              label: 'History CSV with ;',
              onTap: () => _startExport(ExportKind.historyCsv),
            ),
            _ExportTile(
              label: 'History XLSX',
              onTap: () => _startExport(ExportKind.historyXlsx),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final initial = isFrom
        ? (_fromDate ?? DateTime.now())
        : (_toDate ?? _fromDate ?? DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isFrom) {
        _fromDate = picked;
        if (_toDate != null && picked.isAfter(_toDate!)) {
          _toDate = picked;
        }
      } else {
        _toDate = picked;
        if (_fromDate != null && picked.isBefore(_fromDate!)) {
          _fromDate = picked;
        }
      }
    });
  }

  Future<void> _startExport(ExportKind kind) async {
    Navigator.of(context).pop();
    final rows = switch (kind) {
      ExportKind.summaryCsv || ExportKind.summaryXlsx => summaryRows(
        _summaries,
        fromDate: _fromDate,
        toDate: _toDate,
      ),
      ExportKind.historyCsv || ExportKind.historyXlsx => historyRows(
        _filteredEntries,
        fromDate: _fromDate,
        toDate: _toDate,
      ),
    };
    if (rows.length <= 1) return;
    final stamp = _stamp();
    final fileName = switch (kind) {
      ExportKind.summaryCsv => 'call_summary_$stamp.csv',
      ExportKind.summaryXlsx => 'call_summary_$stamp.xlsx',
      ExportKind.historyCsv => 'call_history_$stamp.csv',
      ExportKind.historyXlsx => 'call_history_$stamp.xlsx',
    };
    final mime = switch (kind) {
      ExportKind.summaryCsv ||
      ExportKind.historyCsv => 'text/csv; charset=utf-8',
      _ => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    };
    final bytes = switch (kind) {
      ExportKind.summaryCsv || ExportKind.historyCsv => csvBytes(rows, ';'),
      ExportKind.summaryXlsx => workbookBytes('Summary', rows),
      ExportKind.historyXlsx => workbookBytes('History', rows),
    };
    setState(() {
      _exporting = true;
      _error = null;
    });
    try {
      final saved =
          await _channel.invokeMethod<String>('saveFileToDownloads', {
            'fileName': fileName,
            'mimeType': mime,
            'bytes': bytes,
          }) ??
          'Downloads/$fileName';
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('File saved: $saved')));
      }
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? 'Export failed.');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  String _stamp() {
    final n = DateTime.now();
    return '${n.year}${n.month.toString().padLeft(2, '0')}${n.day.toString().padLeft(2, '0')}_${n.hour.toString().padLeft(2, '0')}${n.minute.toString().padLeft(2, '0')}${n.second.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final entries = _filteredEntries, summaries = _summaries;
    final totals = Totals.fromEntries(entries);
    final canExport = summaries.isNotEmpty || entries.isNotEmpty;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('GM Read Phone'),
          actions: [
            IconButton(
              onPressed: _loading || !_hasPermission ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
            IconButton(
              onPressed: !_hasPermission || _exporting || !canExport
                  ? null
                  : _showExports,
              icon: _exporting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download_rounded),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Summary'),
              Tab(text: 'History'),
            ],
          ),
        ),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              _Header(
                hasPermission: _hasPermission,
                summaryCount: summaries.length,
                totals: totals,
              ),
              const SizedBox(height: 12),
              TextField(
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: 'Filter by name or phone number',
                  helperText: 'Phone search ignores +30, spaces and dashes.',
                  prefixIcon: const Icon(Icons.search_rounded),
                  filled: true,
                  fillColor: const Color(0xFF112029),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _DateButton(
                      label: _fromDate == null
                          ? 'From date'
                          : 'From ${formatDateOnly(_fromDate!)}',
                      onPressed: () => _pickDate(isFrom: true),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _DateButton(
                      label: _toDate == null
                          ? 'To date'
                          : 'To ${formatDateOnly(_toDate!)}',
                      onPressed: () => _pickDate(isFrom: false),
                    ),
                  ),
                  const SizedBox(width: 10),
                  IconButton(
                    onPressed: (_fromDate == null && _toDate == null)
                        ? null
                        : () => setState(() {
                            _fromDate = null;
                            _toDate = null;
                          }),
                    tooltip: 'Clear dates',
                    icon: const Icon(Icons.clear_rounded),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                _Error(_error!),
              ],
              const SizedBox(height: 12),
              Expanded(child: _body(entries, summaries)),
            ],
          ),
        ),
        floatingActionButton: _hasPermission
            ? FloatingActionButton.extended(
                onPressed: _exporting || !canExport ? null : _showExports,
                icon: const Icon(Icons.table_view_rounded),
                label: const Text('Export'),
              )
            : FloatingActionButton.extended(
                onPressed: _loading ? null : _requestPermission,
                icon: const Icon(Icons.lock_open_rounded),
                label: const Text('Grant Access'),
              ),
      ),
    );
  }

  Widget _body(List<CallEntry> entries, List<ContactSummary> summaries) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (!_hasPermission) {
      return _Permission(onPressed: _requestPermission);
    }
    if (_entries.isEmpty) {
      return const Center(child: Text('No call history found.'));
    }
    return TabBarView(
      children: [
        summaries.isEmpty
            ? const _Empty('No contacts match the current filter.')
            : _SummaryList(items: summaries, onExport: _showExports),
        entries.isEmpty
            ? const _Empty('No calls match the current filter.')
            : _HistoryList(items: entries),
      ],
    );
  }
}

class _Permission extends StatelessWidget {
  const _Permission({required this.onPressed});
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => Center(
    child: FilledButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.lock_open_rounded),
      label: const Text('Request Permission'),
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header({
    required this.hasPermission,
    required this.summaryCount,
    required this.totals,
  });
  final bool hasPermission;
  final int summaryCount;
  final Totals totals;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xFF0E5B5D), Color(0xFF0B2431)],
      ),
      borderRadius: BorderRadius.circular(24),
    ),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        Text(hasPermission ? 'Contacts: $summaryCount' : 'Grant permission.'),
        if (hasPermission) ...[
          _Chip('Calls: ${totals.count}'),
          _Chip('Incoming: ${totals.incomingText}'),
          _Chip('Outgoing: ${totals.outgoingText}'),
          _Chip('Total Talk: ${totals.totalText}'),
        ],
      ],
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(label),
  );
}

class _DateButton extends StatelessWidget {
  const _DateButton({required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onPressed,
    icon: const Icon(Icons.date_range_rounded),
    label: Text(label),
  );
}

class _SummaryList extends StatelessWidget {
  const _SummaryList({required this.items, required this.onExport});
  final List<ContactSummary> items;
  final VoidCallback onExport;
  @override
  Widget build(BuildContext context) => ListView.separated(
    itemCount: items.length + 1,
    separatorBuilder: (_, _) => const SizedBox(height: 10),
    itemBuilder: (context, index) {
      if (index == 0) {
        return ListTile(
          tileColor: const Color(0xFF10202A),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: const Text(
            'Search also works for +30-prefixed numbers. Exports use the current filter.',
          ),
          trailing: FilledButton(
            onPressed: onExport,
            child: const Text('Export'),
          ),
        );
      }
      final item = items[index - 1];
      return ListTile(
        tileColor: const Color(0xFF112029),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(item.displayName),
        subtitle: Text(item.phoneNumber),
        trailing: Text(item.totalText),
      );
    },
  );
}

class _HistoryList extends StatelessWidget {
  const _HistoryList({required this.items});
  final List<CallEntry> items;
  @override
  Widget build(BuildContext context) => ListView.separated(
    itemCount: items.length,
    separatorBuilder: (_, _) => const SizedBox(height: 10),
    itemBuilder: (context, index) {
      final item = items[index];
      return ListTile(
        tileColor: const Color(0xFF112029),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(item.displayName),
        subtitle: Text('${item.typeLabel} • ${item.formattedDate}'),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [Text(item.formattedDuration), Text(item.phoneNumber)],
        ),
      );
    },
  );
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Center(child: Text(text));
}

class _Error extends StatelessWidget {
  const _Error(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFF40212B),
      borderRadius: BorderRadius.circular(18),
    ),
    child: Text(text),
  );
}

class _ExportTile extends StatelessWidget {
  const _ExportTile({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) =>
      ListTile(title: Text(label), onTap: onTap);
}

class CallEntry {
  const CallEntry({
    required this.id,
    required this.phoneNumber,
    required this.cachedName,
    required this.durationSeconds,
    required this.callType,
    required this.date,
  });
  factory CallEntry.fromMap(Map<Object?, Object?> map) => CallEntry(
    id: '${map['id'] ?? ''}',
    phoneNumber: readText(map['number'], 'Unknown number'),
    cachedName: readText(map['cachedName'], ''),
    durationSeconds: (map['duration'] as num?)?.toInt() ?? 0,
    callType: (map['type'] as num?)?.toInt() ?? 0,
    date: DateTime.fromMillisecondsSinceEpoch(
      (map['date'] as num?)?.toInt() ?? 0,
    ),
  );

  final String id, phoneNumber, cachedName;
  final int durationSeconds, callType;
  final DateTime date;

  String get displayName => cachedName.isNotEmpty ? cachedName : phoneNumber;
  List<String> get phoneTokens => phoneVariants(phoneNumber);
  String get searchText =>
      '$displayName $phoneNumber ${phoneTokens.join(' ')}'.toLowerCase();
  String get groupKey => primaryPhoneToken;
  String get primaryPhoneToken => phoneTokens.first;
  String get typeLabel => switch (callType) {
    1 => 'Incoming',
    2 => 'Outgoing',
    3 => 'Missed',
    5 => 'Rejected',
    6 => 'Blocked',
    _ => 'Other',
  };
  String get formattedDuration => formatDuration(durationSeconds);
  String get formattedDate => formatDateTime(date);
}

class ContactSummary {
  const ContactSummary({
    required this.displayName,
    required this.phoneNumber,
    required this.totalCalls,
    required this.incomingCalls,
    required this.outgoingCalls,
    required this.missedCalls,
    required this.incomingSeconds,
    required this.outgoingSeconds,
    required this.firstCall,
    required this.lastCall,
  });
  factory ContactSummary.fromEntries(List<CallEntry> entries) {
    final sorted = [...entries]..sort((a, b) => b.date.compareTo(a.date));
    var inCalls = 0, outCalls = 0, missed = 0, inSec = 0, outSec = 0;
    final displayName = _bestDisplayName(sorted);
    for (final e in entries) {
      if (e.callType == 1) {
        inCalls++;
        inSec += e.durationSeconds;
      } else if (e.callType == 2) {
        outCalls++;
        outSec += e.durationSeconds;
      } else if (e.callType == 3) {
        missed++;
      }
    }
    return ContactSummary(
      displayName: displayName,
      phoneNumber: sorted.first.primaryPhoneToken,
      totalCalls: entries.length,
      incomingCalls: inCalls,
      outgoingCalls: outCalls,
      missedCalls: missed,
      incomingSeconds: inSec,
      outgoingSeconds: outSec,
      firstCall: sorted.last.date,
      lastCall: sorted.first.date,
    );
  }

  final String displayName, phoneNumber;
  final int totalCalls,
      incomingCalls,
      outgoingCalls,
      missedCalls,
      incomingSeconds,
      outgoingSeconds;
  final DateTime firstCall, lastCall;
  int get totalSeconds => incomingSeconds + outgoingSeconds;
  String get totalText => formatDuration(totalSeconds);

  static String _bestDisplayName(List<CallEntry> entries) {
    for (final entry in entries) {
      if (entry.cachedName.trim().isNotEmpty) {
        return entry.cachedName;
      }
    }
    return entries.first.phoneNumber;
  }
}

class Totals {
  const Totals(this.count, this.incoming, this.outgoing);
  factory Totals.fromEntries(List<CallEntry> entries) {
    var incoming = 0, outgoing = 0;
    for (final e in entries) {
      if (e.callType == 1) incoming += e.durationSeconds;
      if (e.callType == 2) outgoing += e.durationSeconds;
    }
    return Totals(entries.length, incoming, outgoing);
  }
  final int count, incoming, outgoing;
  String get incomingText => formatDuration(incoming);
  String get outgoingText => formatDuration(outgoing);
  String get totalText => formatDuration(incoming + outgoing);
}

String readText(Object? value, String fallback) {
  final text = '$value'.trim();
  return value == null || text.isEmpty || text == 'null' ? fallback : text;
}

String normalizePhone(String input) {
  var digits = input.replaceAll(RegExp(r'\D'), '');
  if (digits.startsWith('0030')) {
    digits = digits.substring(4);
  }
  if (digits.startsWith('30') && digits.length > 10) {
    digits = digits.substring(2);
  }
  return digits;
}

List<String> phoneVariants(String input) {
  final digits = input.replaceAll(RegExp(r'\D'), '');
  final local = normalizePhone(digits);
  return {local, digits}.where((e) => e.isNotEmpty).toList();
}

List<List<String>> summaryRows(
  List<ContactSummary> items, {
  DateTime? fromDate,
  DateTime? toDate,
}) => [
  ...filterMetaRows(fromDate: fromDate, toDate: toDate),
  [
    'display_name',
    'phone_number',
    'last_call_datetime',
    'first_call_datetime',
    'total_call_count',
    'incoming_call_count',
    'outgoing_call_count',
    'missed_call_count',
    'incoming_duration_seconds',
    'outgoing_duration_seconds',
    'total_duration_seconds',
  ],
  for (final i in items)
    [
      i.displayName,
      i.phoneNumber,
      formatDateTime(i.lastCall),
      formatDateTime(i.firstCall),
      '${i.totalCalls}',
      '${i.incomingCalls}',
      '${i.outgoingCalls}',
      '${i.missedCalls}',
      '${i.incomingSeconds}',
      '${i.outgoingSeconds}',
      '${i.totalSeconds}',
    ],
];

List<List<String>> historyRows(
  List<CallEntry> items, {
  DateTime? fromDate,
  DateTime? toDate,
}) => [
  ...filterMetaRows(fromDate: fromDate, toDate: toDate),
  [
    'display_name',
    'phone_number',
    'normalized_phone',
    'call_type',
    'call_datetime',
    'duration_seconds',
    'duration_text',
    'entry_id',
  ],
  for (final i in items)
    [
      i.displayName,
      i.phoneNumber,
      i.phoneTokens.first,
      i.typeLabel,
      i.formattedDate,
      '${i.durationSeconds}',
      i.formattedDuration,
      i.id,
    ],
];

List<List<String>> filterMetaRows({DateTime? fromDate, DateTime? toDate}) => [
  ['filter_from', fromDate == null ? '' : formatDateOnly(fromDate)],
  ['filter_to', toDate == null ? '' : formatDateOnly(toDate)],
  const [],
];

Uint8List csvBytes(List<List<String>> rows, String delimiter) {
  final bom = Uint8List.fromList(const [0xEF, 0xBB, 0xBF]);
  final text = rows
      .map(
        (row) => row.map((v) => '"${v.replaceAll('"', '""')}"').join(delimiter),
      )
      .join('\n');
  return Uint8List.fromList([...bom, ...utf8.encode(text)]);
}

Uint8List workbookBytes(String sheetName, List<List<String>> rows) {
  final book = excel.Excel.createExcel();
  final sheet = book[sheetName];
  book.delete('Sheet1');
  for (var r = 0; r < rows.length; r++) {
    for (var c = 0; c < rows[r].length; c++) {
      sheet
          .cell(excel.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r))
          .value = excel.TextCellValue(
        rows[r][c],
      );
    }
  }
  return Uint8List.fromList(book.save()!);
}

enum ExportKind { summaryCsv, summaryXlsx, historyCsv, historyXlsx }

DateTime _startOfDay(DateTime date) =>
    DateTime(date.year, date.month, date.day);

DateTime _endOfDay(DateTime date) =>
    DateTime(date.year, date.month, date.day, 23, 59, 59, 999);

String formatDuration(int seconds) {
  final h = seconds ~/ 3600, m = (seconds % 3600) ~/ 60, s = seconds % 60;
  if (h > 0) return '${h}h ${m}m ${s}s';
  if (m > 0) return '${m}m ${s}s';
  return '${s}s';
}

String formatDateTime(DateTime date) {
  final mm = date.month.toString().padLeft(2, '0');
  final dd = date.day.toString().padLeft(2, '0');
  final hh = date.hour.toString().padLeft(2, '0');
  final min = date.minute.toString().padLeft(2, '0');
  return '$dd/$mm/${date.year} $hh:$min';
}

String formatDateOnly(DateTime date) {
  final mm = date.month.toString().padLeft(2, '0');
  final dd = date.day.toString().padLeft(2, '0');
  return '$dd/$mm/${date.year}';
}
