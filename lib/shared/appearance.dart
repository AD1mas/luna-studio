import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'art.dart';
import 'palette.dart';

final appearance = ValueNotifier(ThemeMode.dark);
const modeKey = 'luna.theme';
Future<void> readAppearance() async {
  try {
    final saved = await SharedPreferencesAsync().getString(modeKey);
    appearance.value = ThemeMode.values.firstWhere(
      (m) => m.name == saved,
      orElse: () => ThemeMode.dark,
    );
  } catch (_) {
    appearance.value = ThemeMode.dark;
  }
}

extension LunaColors on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;
  Color get soft => colors.onSurfaceVariant;
  Color get paper => colors.surface;
  Color get violet => colors.primary;
  Color get sea => colors.tertiary;
  Color get warning => LunaPalette.warning;
  bool get night => colors.brightness == Brightness.dark;
}

ThemeData lunaTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final bg = dark ? LunaPalette.ink : LunaPalette.lightBackground;
  final surface = dark ? LunaPalette.panel : LunaPalette.lightSurface;
  final text = dark ? LunaPalette.darkText : LunaPalette.lightText;
  final secondary = dark ? LunaPalette.darkSecondary : LunaPalette.lightSecondary;
  final key = dark ? LunaPalette.lavender : LunaPalette.lightLavender;
  final contrast = dark ? LunaPalette.ink : LunaPalette.white;
  final border = dark ? LunaPalette.darkBorder : LunaPalette.lightBorder;
  final wash = dark ? LunaPalette.darkWash : LunaPalette.lightWash;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: LunaPalette.lavender,
        brightness: brightness,
      ).copyWith(
        primary: key,
        onPrimary: contrast,
        error: dark ? LunaPalette.darkError : LunaPalette.lightError,
        onError: LunaPalette.white,
        errorContainer: dark ? LunaPalette.darkErrorContainer : LunaPalette.lightErrorContainer,
        onErrorContainer: dark ? LunaPalette.darkError : LunaPalette.lightError,
        surface: surface,
        onSurface: text,
        onSurfaceVariant: secondary,
        tertiary: dark ? LunaPalette.mint : LunaPalette.lightMint,
        outline: border,
        surfaceContainer: surface,
        primaryContainer: wash,
        onPrimaryContainer: text,
        secondaryContainer: wash,
        onSecondaryContainer: text,
      );
  final curve = RoundedRectangleBorder(borderRadius: BorderRadius.circular(15));
  final menu = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(19),
    side: BorderSide(color: border),
  );
  final edge = OutlineInputBorder(
    borderRadius: BorderRadius.circular(15),
    borderSide: BorderSide(color: border),
  );
  final type = TextStyle(
    fontFamily: 'OpenSans',
    color: text,
    fontSize: 15,
    height: 1.45,
  );
  return ThemeData(
    fontFamily: 'OpenSans',
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    canvasColor: surface,
    cardColor: surface,
    dividerColor: border,
    hoverColor: key.withAlpha(23),
    focusColor: key.withAlpha(40),
    highlightColor: key.withAlpha(30),
    splashColor: key.withAlpha(32),
    textSelectionTheme: TextSelectionThemeData(
      selectionColor: key.withAlpha(69),
      selectionHandleColor: key,
      cursorColor: key,
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 350),
      textStyle: const TextStyle(
        color: Colors.white,
        fontSize: 14,
        fontFamily: 'OpenSans',
      ),
      decoration: BoxDecoration(
        color: LunaPalette.tooltipBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: LunaPalette.tooltipBorder),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: text,
      centerTitle: false,
      titleSpacing: 10,
      titleTextStyle: type.copyWith(fontSize: 18, fontWeight: FontWeight.w600),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      titleTextStyle: type.copyWith(
        color: key,
        fontWeight: FontWeight.bold,
        fontSize: 21,
      ),
      contentTextStyle: type,
      shape: menu,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: surface,
      surfaceTintColor: Colors.transparent,
      position: PopupMenuPosition.under,
      shape: menu,
      elevation: 10,
      textStyle: type,
      labelTextStyle: WidgetStatePropertyAll(type),
      menuPadding: const EdgeInsets.symmetric(vertical: 8),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: secondary,
    ),
    drawerTheme: DrawerThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
    ),
    listTileTheme: ListTileThemeData(
      textColor: text,
      iconColor: secondary,
      selectedColor: key,
      selectedTileColor: wash,
    ),
    expansionTileTheme: ExpansionTileThemeData(
      tilePadding: const EdgeInsets.symmetric(horizontal: 12),
      childrenPadding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
      expandedAlignment: Alignment.centerLeft,
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: LunaPalette.tooltipBackground,
      actionTextColor: LunaPalette.mint,
      contentTextStyle: type.copyWith(color: LunaPalette.white),
      shape: curve,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(44, 46),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: curve,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(44, 46),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: curve,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: key,
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: curve,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.all(10),
        shape: curve,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? const Color(0xff211e2c) : surface,
      hoverColor: key.withAlpha(12),
      labelStyle: type.copyWith(color: secondary),
      hintStyle: type.copyWith(color: secondary),
      floatingLabelStyle: type.copyWith(color: key),
      enabledBorder: edge,
      focusedBorder: edge.copyWith(
        borderSide: BorderSide(color: key, width: 1.7),
      ),
      border: edge,
    ),
  );
}

class ThemeButton extends StatelessWidget {
  const ThemeButton({super.key});
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Тема оформлення',
    icon: Icon(
      appearance.value == ThemeMode.system
          ? Icons.brightness_auto_outlined
          : context.night
          ? Icons.dark_mode_outlined
          : Icons.light_mode_outlined,
    ),
    onPressed: () async {
      final mode = await showDialog<ThemeMode>(
        context: context,
        builder: (ctx) => LunaDialog(
          title: const Text('Тема оформлення'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final item in [
                (ThemeMode.dark, 'Темна', Icons.dark_mode_outlined),
                (ThemeMode.light, 'Світла', Icons.light_mode_outlined),
                (
                  ThemeMode.system,
                  'Як на пристрої',
                  Icons.brightness_auto_outlined,
                ),
              ])
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  leading: Icon(item.$3),
                  title: Text(item.$2),
                  selected: appearance.value == item.$1,
                  trailing: appearance.value == item.$1
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.pop(ctx, item.$1),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Закрити'),
            ),
          ],
        ),
      );
      if (mode == null) return;
      appearance.value = mode;
      try {
        await SharedPreferencesAsync().setString(modeKey, mode.name);
      } catch (_) {
        if (context.mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Тема діятиме до перезавантаження.')),
          );
      }
    },
  );
}

typedef ActionItem = ({int id, IconData icon, String label});

class ActionList extends StatelessWidget {
  final List<ActionItem> items;
  final String title;
  const ActionList(this.title, this.items, {super.key});
  @override
  Widget build(BuildContext context) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 12, 12),
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        for (final entry in items) actionTile(context, entry),
      ],
    ),
  );
}

Widget actionTile(BuildContext context, ActionItem entry) => ListTile(
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  leading: Icon(
    entry.icon,
    color: entry.icon == Icons.delete_outline
        ? context.colors.error
        : context.violet,
  ),
  title: Text(entry.label),
  onTap: () => Navigator.pop(context, entry.id),
);

class ActionMenu extends StatelessWidget {
  final String title;
  final ValueChanged<int> onSelect;
  final List<ActionItem> items;
  final bool files;
  const ActionMenu(
    this.title,
    this.items,
    this.onSelect, {
    this.files = false,
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    final small = MediaQuery.sizeOf(context).width < 700;
    final child = files
        ? const ListTile(
            leading: Icon(Icons.folder_outlined),
            title: Text('Файли'),
            trailing: Icon(Icons.more_horiz),
          )
        : const SizedBox.square(dimension: 48, child: Icon(Icons.more_horiz));
    if (small)
      return Tooltip(
        message: title,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () async {
            final result = await showModalBottomSheet<int>(
              context: context,
              isScrollControlled: true,
              useSafeArea: true,
              builder: (_) => ActionList(title, items),
            );
            if (context.mounted && result != null) onSelect(result);
          },
          child: child,
        ),
      );
    return PopupMenuButton<int>(
      tooltip: title,
      onSelected: onSelect,
      clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints(minWidth: 260, maxWidth: 320),
      itemBuilder: (ctx) => [
        for (final e in items)
          PopupMenuItem<int>(
            value: e.id,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
            child: Row(
              children: [
                Icon(
                  e.icon,
                  size: 21,
                  color: e.icon == Icons.delete_outline
                      ? ctx.colors.error
                      : ctx.violet,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    e.label,
                    style: TextStyle(color: ctx.colors.onSurface),
                  ),
                ),
              ],
            ),
          ),
      ],
      child: child,
    );
  }
}
