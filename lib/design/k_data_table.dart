import 'package:flutter/material.dart';

import 'klonn_tokens.dart';
import 'components.dart';

/// Column definition for [KDataTable].
class KColumn<T> {
  final String label;
  final double width; // flex weight
  final String? Function(T row)? value; // plain text used for sorting/search
  final Widget Function(T row) cell;
  final bool sortable;
  final bool numeric;
  final String? filterKey; // groups values into filter chips
  final String? filterOptionsLabel;

  const KColumn({
    required this.label,
    required this.cell,
    this.value,
    this.width = 1,
    this.sortable = true,
    this.numeric = false,
    this.filterKey,
    this.filterOptionsLabel,
  });
}

/// A premium, fully custom data table.
/// Features: sortable columns, global search, per-column filter chips,
/// pagination, density control, row selection, configurable columns,
/// empty state, and a blended (no floating shadow) presentation.
class KDataTable<T> extends StatefulWidget {
  final List<T> rows;
  final List<KColumn<T>> columns;
  final String searchHint;
  final KDensity density;
  final ValueChanged<KDensity>? onDensityChanged;
  final void Function(T row)? onRowTap;
  final Widget Function(T row)? trailingActions;

  /// Width reserved for the trailing action cell. Screens with labelled row
  /// actions can widen this without changing the shared default.
  final double trailingWidth;
  final List<Widget>? toolbarActions;
  final bool selectable;
  final void Function(List<T> selected)? onSelectionChanged;
  final String emptyTitle;
  final String emptyMessage;
  final int initialRowsPerPage;

  const KDataTable({
    super.key,
    required this.rows,
    required this.columns,
    this.searchHint = 'Search…',
    this.density = KDensity.comfortable,
    this.onDensityChanged,
    this.onRowTap,
    this.trailingActions,
    this.trailingWidth = 60,
    this.toolbarActions,
    this.selectable = false,
    this.onSelectionChanged,
    this.emptyTitle = 'Nothing here yet',
    this.emptyMessage = 'Try adjusting your filters or add a new record.',
    this.initialRowsPerPage = 8,
  });

  @override
  State<KDataTable<T>> createState() => _KDataTableState<T>();
}

class _KDataTableState<T> extends State<KDataTable<T>> {
  final _search = TextEditingController();
  String _searchText = '';
  int? _sortIndex;
  bool _ascending = true;
  final Map<String, String?> _filters = {};
  KDensity? _density;
  int _page = 0;
  int _rowsPerPage = 8;
  late final List<int> _pageSizeOptions;
  final Set<int> _selected = {};
  final Set<String> _hidden = {};

  KDensity get _effectiveDensity => _density ?? widget.density;

  @override
  void initState() {
    super.initState();
    // A screen may intentionally start with a different page size (chart and
    // Command Center use 6, Entitlement uses 10). The dropdown must always
    // contain the initial value, or Flutter asserts on construction.
    _rowsPerPage = widget.initialRowsPerPage < 1
        ? 8
        : widget.initialRowsPerPage;
    _pageSizeOptions = <int>{6, 8, 10, 15, 25, _rowsPerPage}.toList()..sort();
    _search.addListener(
      () => setState(() {
        _searchText = _search.text.trim().toLowerCase();
        _page = 0;
      }),
    );
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<KColumn<T>> get _visibleColumns =>
      widget.columns.where((c) => !_hidden.contains(c.label)).toList();

  List<T> get _filtered {
    var data = List<T>.from(widget.rows);
    if (_searchText.isNotEmpty) {
      data = data.where((r) {
        return widget.columns.any((c) {
          final v = c.value?.call(r)?.toLowerCase() ?? '';
          return v.contains(_searchText);
        });
      }).toList();
    }
    for (final entry in _filters.entries) {
      if (entry.value == null) continue;
      final col = widget.columns.firstWhere(
        (c) => c.filterKey == entry.key,
        orElse: () => widget.columns.first,
      );
      data = data.where((r) => col.value?.call(r) == entry.value).toList();
    }
    if (_sortIndex != null && _sortIndex! < _visibleColumns.length) {
      final col = _visibleColumns[_sortIndex!];
      data.sort((a, b) {
        final av = col.value?.call(a) ?? '';
        final bv = col.value?.call(b) ?? '';
        final cmp = col.numeric
            ? _num(av).compareTo(_num(bv))
            : av.toLowerCase().compareTo(bv.toLowerCase());
        return _ascending ? cmp : -cmp;
      });
    }
    return data;
  }

  double _num(String s) =>
      double.tryParse(s.replaceAll(RegExp(r'[^0-9.\-]'), '')) ?? 0;

  @override
  Widget build(BuildContext context) {
    final data = _filtered;
    final totalPages = (data.length / _rowsPerPage).ceil().clamp(1, 1 << 30);
    if (_page >= totalPages) _page = totalPages - 1;
    final start = _page * _rowsPerPage;
    final pageRows = data.skip(start).take(_rowsPerPage).toList();
    final filterCols = widget.columns
        .where((c) => c.filterKey != null)
        .toList();

    return Container(
      decoration: BoxDecoration(
        color: KlonnColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: KlonnColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // ---- Toolbar ----
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: KlonnColors.line)),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                SizedBox(
                  width: 250,
                  child: TextField(
                    controller: _search,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: widget.searchHint,
                      prefixIcon: const Icon(
                        Icons.search,
                        size: 15,
                        color: KlonnColors.ink3,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: KlonnColors.line),
                      ),
                    ),
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.selectable && _selected.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Text(
                          '${_selected.length} selected',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: KlonnColors.tealDark,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (widget.toolbarActions != null)
                      ...widget.toolbarActions!,
                    PopupMenuButton<KDensity>(
                      tooltip: 'Row density',
                      icon: const Icon(
                        Icons.format_line_spacing,
                        size: 16,
                        color: KlonnColors.ink2,
                      ),
                      onSelected: (d) {
                        setState(() => _density = d);
                        widget.onDensityChanged?.call(d);
                      },
                      itemBuilder: (_) => [
                        for (final d in KDensity.values)
                          PopupMenuItem(value: d, child: Text(_densityName(d))),
                      ],
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Columns',
                      icon: const Icon(
                        Icons.view_column_outlined,
                        size: 16,
                        color: KlonnColors.ink2,
                      ),
                      onSelected: (label) {
                        setState(() {
                          if (_hidden.contains(label)) {
                            _hidden.remove(label);
                          } else if (_visibleColumns.length > 1) {
                            _hidden.add(label);
                          }
                        });
                      },
                      itemBuilder: (_) => [
                        for (final c in widget.columns)
                          PopupMenuItem<String>(
                            value: c.label,
                            child: Row(
                              children: [
                                Icon(
                                  !_hidden.contains(c.label)
                                      ? Icons.check_box
                                      : Icons.check_box_outline_blank,
                                  size: 15,
                                  color: KlonnColors.teal,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  c.label,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          // ---- Filter chips ----
          if (filterCols.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: KlonnColors.line)),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Filter:', style: KlonnText.cap),
                  for (final c in filterCols) _filterMenu(column: c),
                  if (_filters.values.any((v) => v != null))
                    TextButton(
                      onPressed: () => setState(() {
                        _filters.updateAll((k, v) => null);
                        _page = 0;
                      }),
                      child: const Text(
                        'Clear',
                        style: TextStyle(fontSize: 11),
                      ),
                    ),
                ],
              ),
            ),
          // ---- Table ----
          if (pageRows.isEmpty)
            KEmptyState(
              icon: Icons.inbox_outlined,
              title: widget.emptyTitle,
              message: widget.emptyMessage,
            )
          else
            _buildTable(pageRows),
          // ---- Pagination ----
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: KlonnColors.line)),
            ),
            child: Row(
              children: [
                Text(
                  '${data.isEmpty ? 0 : start + 1}–${(start + pageRows.length).clamp(0, data.length)} of ${data.length}',
                  style: KlonnText.muted,
                ),
                const Spacer(),
                DropdownButton<int>(
                  value: _rowsPerPage,
                  iconSize: 14,
                  style: const TextStyle(fontSize: 11, color: KlonnColors.ink2),
                  underline: const SizedBox.shrink(),
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() {
                      _rowsPerPage = v;
                      _page = 0;
                    });
                  },
                  items: [
                    for (final size in _pageSizeOptions)
                      DropdownMenuItem(
                        value: size,
                        child: Text('$size / page'),
                      ),
                  ],
                ),
                const SizedBox(width: 12),
                IconButton(
                  tooltip: 'Previous page',
                  icon: const Icon(Icons.chevron_left, size: 18),
                  onPressed: _page == 0 ? null : () => setState(() => _page--),
                ),
                Text('${_page + 1} / $totalPages', style: KlonnText.muted),
                IconButton(
                  tooltip: 'Next page',
                  icon: const Icon(Icons.chevron_right, size: 18),
                  onPressed: _page >= totalPages - 1
                      ? null
                      : () => setState(() => _page++),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTable(List<T> pageRows) {
    final cols = _visibleColumns;
    final rowH = _effectiveDensity.rowHeight;
    final pad = _effectiveDensity.cellPadding;
    // Shrink to content when it is narrower than the viewport, but allow the
    // table to grow to the sum of its weighted columns inside the horizontal
    // scroller. Constraining only minWidth leaves the Column under an
    // unbounded maxWidth, which stretches flex children to infinity.
    final wantedWidth =
        cols.fold<double>(0, (w, c) => w + 110 + c.width * 160) + 48;
    return LayoutBuilder(
      builder: (context, constraints) {
        final viewport = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : wantedWidth;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: wantedWidth > viewport ? wantedWidth : viewport,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header
                Container(
                  height: 40,
                  color: KlonnColors.surfaceAlt,
                  child: Row(
                    children: [
                      if (widget.selectable)
                        SizedBox(
                          width: 40,
                          child: Checkbox(
                            value:
                                _selected.isNotEmpty &&
                                _selected.length == pageRows.length,
                            tristate: true,
                            onChanged: (v) => setState(() {
                              final ids = pageRows.map(
                                (r) => widget.rows.indexOf(r),
                              );
                              if (v == true) {
                                _selected.addAll(ids);
                              } else {
                                _selected.removeAll(ids);
                              }
                              widget.onSelectionChanged?.call(
                                _selected.map((i) => widget.rows[i]).toList(),
                              );
                            }),
                          ),
                        ),
                      for (var i = 0; i < cols.length; i++)
                        Expanded(
                          flex: (cols[i].width * 100).round(),
                          child: InkWell(
                            onTap: cols[i].sortable
                                ? () => setState(() {
                                    if (_sortIndex == i) {
                                      _ascending = !_ascending;
                                    } else {
                                      _sortIndex = i;
                                      _ascending = true;
                                    }
                                  })
                                : null,
                            child: Padding(
                              padding: EdgeInsets.symmetric(horizontal: pad),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      cols[i].label.toUpperCase(),
                                      style: KlonnText.cap,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (cols[i].sortable)
                                    Icon(
                                      _sortIndex == i
                                          ? (_ascending
                                                ? Icons.arrow_upward
                                                : Icons.arrow_downward)
                                          : Icons.unfold_more,
                                      size: 13,
                                      color: _sortIndex == i
                                          ? KlonnColors.teal
                                          : KlonnColors.ink3,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (widget.trailingActions != null)
                        SizedBox(width: widget.trailingWidth),
                    ],
                  ),
                ),
                // Rows
                for (var r = 0; r < pageRows.length; r++)
                  Container(
                    height: rowH,
                    decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: KlonnColors.line)),
                    ),
                    child: Material(
                      color:
                          _selected.contains(widget.rows.indexOf(pageRows[r]))
                          ? KlonnColors.tealSoft
                          : (r.isEven
                                ? KlonnColors.surface
                                : KlonnColors.surfaceAlt),
                      child: InkWell(
                        onTap: () => widget.onRowTap?.call(pageRows[r]),
                        child: Row(
                          children: [
                            if (widget.selectable)
                              SizedBox(
                                width: 40,
                                child: Checkbox(
                                  value: _selected.contains(
                                    widget.rows.indexOf(pageRows[r]),
                                  ),
                                  onChanged: (v) => setState(() {
                                    final idx = widget.rows.indexOf(
                                      pageRows[r],
                                    );
                                    if (v == true) {
                                      _selected.add(idx);
                                    } else {
                                      _selected.remove(idx);
                                    }
                                    widget.onSelectionChanged?.call(
                                      _selected
                                          .map((i) => widget.rows[i])
                                          .toList(),
                                    );
                                  }),
                                ),
                              ),
                            for (final c in cols)
                              Expanded(
                                flex: (c.width * 100).round(),
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: pad,
                                    vertical: 6,
                                  ),
                                  child: Align(
                                    alignment: c.numeric
                                        ? Alignment.centerRight
                                        : Alignment.centerLeft,
                                    child: DefaultTextStyle(
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: KlonnColors.ink,
                                        fontFamily: 'Segoe UI',
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                      maxLines: 1,
                                      child: c.cell(pageRows[r]),
                                    ),
                                  ),
                                ),
                              ),
                            if (widget.trailingActions != null)
                              SizedBox(
                                width: widget.trailingWidth,
                                child: widget.trailingActions!(pageRows[r]),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _filterMenu({required KColumn<T> column}) {
    final options = <String>{};
    for (final r in widget.rows) {
      final v = column.value?.call(r);
      if (v != null && v.isNotEmpty) options.add(v);
    }
    final current = _filters[column.filterKey];
    return PopupMenuButton<String?>(
      tooltip: 'Filter by ${column.label}',
      onSelected: (v) => setState(() {
        _filters[column.filterKey!] = v;
        _page = 0;
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: current != null ? KlonnColors.tealSoft : KlonnColors.surface,
          borderRadius: BorderRadius.circular(100),
          border: Border.all(
            color: current != null ? KlonnColors.teal : KlonnColors.line,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              current ?? column.filterOptionsLabel ?? column.label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: current != null
                    ? KlonnColors.tealDark
                    : KlonnColors.ink2,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.keyboard_arrow_down,
              size: 13,
              color: KlonnColors.ink3,
            ),
          ],
        ),
      ),
      itemBuilder: (_) => [
        PopupMenuItem<String?>(
          value: null,
          child: Text(
            'All ${column.label.toLowerCase()}',
            style: const TextStyle(fontSize: 12),
          ),
        ),
        for (final o in (options.toList()..sort()))
          PopupMenuItem<String?>(
            value: o,
            child: Text(o, style: const TextStyle(fontSize: 12)),
          ),
      ],
    );
  }

  String _densityName(KDensity d) => switch (d) {
    KDensity.compact => 'Compact',
    KDensity.comfortable => 'Comfortable',
    KDensity.spacious => 'Spacious',
  };
}
