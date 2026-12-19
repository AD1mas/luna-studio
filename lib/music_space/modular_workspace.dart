import 'package:material_ui/material_ui.dart';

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

/// Responsive, non-draggable workspace sections.
/// Navigation between the three primary workspaces is owned by the page.
class ModularWorkspace extends StatelessWidget {
  const ModularWorkspace({super.key, required this.panels});

  final List<WorkspacePanelSpec> panels;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final panel in panels)
        Padding(
          key: ValueKey('workspace-panel-${panel.id}'),
          padding: const EdgeInsets.only(bottom: 10),
          child: panel.child,
        ),
    ],
  );
}
