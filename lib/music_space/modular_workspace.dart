import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class WorkspacePanelSpec {
  const WorkspacePanelSpec({
    required this.id,
    required this.title,
    required this.child,
    this.initialWidth = 1,
  });

  final String id;
  final String title;
  final Widget child;
  final double initialWidth;
}

class ModularWorkspace extends StatefulWidget {
  const ModularWorkspace({super.key, required this.panels});

  final List<WorkspacePanelSpec> panels;

  @override
  State<ModularWorkspace> createState() => _ModularWorkspaceState();
}

class _ModularWorkspaceState extends State<ModularWorkspace> {
  static const _layoutKey = 'backing_workspace_layout_v1';
  static const _gap = 10.0;

  late List<String> _order;
  final Map<String, bool> _collapsed = {};
  final Map<String, double> _widths = {};

  @override
  void initState() {
    super.initState();
    _order = widget.panels.map((panel) => panel.id).toList();
    unawaited(_restoreLayout());
  }

  @override
  void didUpdateWidget(covariant ModularWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    final validIds = widget.panels.map((panel) => panel.id).toSet();
    _order.removeWhere((id) => !validIds.contains(id));
    for (final panel in widget.panels) {
      if (!_order.contains(panel.id)) _order.add(panel.id);
    }
  }

  Future<void> _restoreLayout() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final raw = preferences.getString(_layoutKey);
      if (raw == null) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final validIds = widget.panels.map((panel) => panel.id).toSet();
      final storedOrder = decoded['order'];
      final storedCollapsed = decoded['collapsed'];
      final storedWidths = decoded['widths'];
      if (storedOrder is List) {
        final restored = storedOrder
            .whereType<String>()
            .where(validIds.contains)
            .toList();
        for (final panel in widget.panels) {
          if (!restored.contains(panel.id)) restored.add(panel.id);
        }
        _order = restored;
      }
      if (storedCollapsed is Map) {
        for (final entry in storedCollapsed.entries) {
          if (validIds.contains(entry.key) && entry.value is bool) {
            _collapsed[entry.key as String] = entry.value as bool;
          }
        }
      }
      if (storedWidths is Map) {
        for (final entry in storedWidths.entries) {
          if (validIds.contains(entry.key) && entry.value is num) {
            final width = (entry.value as num).toDouble();
            if (width == 1 || width == .66 || width == .5) {
              _widths[entry.key as String] = width;
            }
          }
        }
      }
      if (mounted) setState(() {});
    } catch (_) {
      // A corrupt or older layout must never prevent the workspace opening.
    }
  }

  void _persistLayout() => unawaited(_writeLayout());

  Future<void> _writeLayout() async {
    try {
      final data = jsonEncode({
        'order': _order,
        'collapsed': _collapsed,
        'widths': _widths,
      });
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(_layoutKey, data);
    } catch (_) {
      // Layout persistence is optional; it must not interrupt editing.
    }
  }

  void _movePanel(String draggedId, String targetId) {
    if (draggedId == targetId) return;
    final from = _order.indexOf(draggedId);
    final to = _order.indexOf(targetId);
    if (from < 0 || to < 0) return;
    setState(() {
      _order.removeAt(from);
      _order.insert(from < to ? to - 1 : to, draggedId);
    });
    _persistLayout();
  }

  void _toggleCollapsed(String id) {
    setState(() => _collapsed[id] = !(_collapsed[id] ?? false));
    _persistLayout();
  }

  void _cycleWidth(WorkspacePanelSpec panel) {
    final current = _widths[panel.id] ?? panel.initialWidth;
    final next = current == 1
        ? .66
        : current == .66
        ? .5
        : 1.0;
    setState(() => _widths[panel.id] = next);
    _persistLayout();
  }

  @override
  Widget build(BuildContext context) {
    final panelsById = {for (final panel in widget.panels) panel.id: panel};
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth;
        return Wrap(
          spacing: _gap,
          runSpacing: _gap,
          children: [
            for (final id in _order)
              if (panelsById.containsKey(id))
                _buildPanel(panelsById[id]!, availableWidth),
          ],
        );
      },
    );
  }

  Widget _buildPanel(WorkspacePanelSpec panel, double availableWidth) {
    final collapsed = _collapsed[panel.id] ?? false;
    final widthFactor = _widths[panel.id] ?? panel.initialWidth;
    final panelWidth = collapsed
        ? (availableWidth < 220 ? availableWidth : 220.0)
        : (availableWidth * widthFactor -
                  (widthFactor < 1 ? _gap * (1 - widthFactor) : 0))
              .clamp(0.0, availableWidth)
              .toDouble();

    Widget dragHandle() => LongPressDraggable<String>(
      data: panel.id,
      delay: const Duration(milliseconds: 180),
      feedback: Material(
        elevation: 8,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: panelWidth.clamp(160.0, 300.0).toDouble(),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Text(panel.title),
          ),
        ),
      ),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Icon(Icons.drag_indicator, size: 20),
      ),
    );

    Widget content() {
      if (collapsed) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            dragHandle(),
            ActionChip(
              avatar: const Icon(Icons.expand_more, size: 18),
              label: Text(panel.title),
              onPressed: () => _toggleCollapsed(panel.id),
            ),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              dragHandle(),
              const Spacer(),
              IconButton(
                tooltip: 'Змінити ширину панелі',
                visualDensity: VisualDensity.compact,
                onPressed: () => _cycleWidth(panel),
                icon: const Icon(Icons.aspect_ratio, size: 19),
              ),
              IconButton(
                tooltip: 'Згорнути панель',
                visualDensity: VisualDensity.compact,
                onPressed: () => _toggleCollapsed(panel.id),
                icon: const Icon(Icons.expand_less, size: 19),
              ),
            ],
          ),
          panel.child,
        ],
      );
    }

    return DragTarget<String>(
      key: ValueKey('workspace-panel-${panel.id}'),
      onAcceptWithDetails: (details) => _movePanel(details.data, panel.id),
      builder: (context, candidates, rejected) => SizedBox(
        width: panelWidth,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          decoration: candidates.isEmpty
              ? null
              : BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.primary,
                    width: 2,
                  ),
                ),
          child: content(),
        ),
      ),
    );
  }
}
