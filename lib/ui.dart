import 'dart:convert';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'domain.dart';
import 'pantry_match.dart';
import 'store.dart';

const sage = Color(0xff3e6349);
const ink = Color(0xff222b23);
const cream = Color(0xfff7f5ef);
const softGreen = Color(0xffe6eee2);
const muted = Color(0xff626b5e);

String pantryStatus(KitchenStore s, PantrySuggestion result) {
  if (result.ready) return s.tr('Spremno za kuvanje', 'Ready to cook');
  if (result.missing.isEmpty) return s.tr('Proveri količine', 'Check amounts');
  return s.tr('Nedostaju sastojci', 'Missing ingredients');
}

ThemeData kitchenTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final colors = ColorScheme.fromSeed(seedColor: sage, brightness: brightness)
      .copyWith(
        primary: dark ? const Color(0xffb5d0ad) : sage,
        onPrimary: dark ? const Color(0xff142c1d) : Colors.white,
        surface: dark ? const Color(0xff222922) : const Color(0xfffffdf8),
        onSurface: dark ? const Color(0xffebefe6) : ink,
        onSurfaceVariant: dark ? const Color(0xffb9c3b4) : muted,
        outlineVariant: dark
            ? const Color(0xff3b473e)
            : const Color(0xffe4e5db),
        primaryContainer: dark ? const Color(0xff2e4534) : softGreen,
        onPrimaryContainer: dark
            ? const Color(0xffd1e4c8)
            : const Color(0xff284632),
      );
  final base = ThemeData(
    colorScheme: colors,
    useMaterial3: true,
    brightness: brightness,
  );
  return base.copyWith(
    scaffoldBackgroundColor: dark ? const Color(0xff171d19) : cream,
    textTheme: base.textTheme.copyWith(
      headlineLarge: base.textTheme.headlineLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -1.3,
      ),
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -.8,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -.4,
      ),
      titleMedium: base.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.45),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 12),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        side: BorderSide(color: colors.outlineVariant),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );
}

String slotLabel(KitchenStore s, String key) => switch (key) {
  'breakfast' => s.tr('Doručak', 'Breakfast'),
  'lunch' => s.tr('Ručak', 'Lunch'),
  'dinner' => s.tr('Večera', 'Dinner'),
  _ => s.tr('Užina', 'Snack'),
};
String categoryLabel(KitchenStore s, String key) {
  const sr = [
    'Frižider',
    'Zamrzivač',
    'Ostava',
    'Voće i povrće',
    'Meso i riba',
    'Mlečni proizvodi',
    'Začini i prelivi',
    'Pića',
    'Ostalo',
  ];
  const en = [
    'Refrigerator',
    'Freezer',
    'Pantry',
    'Produce',
    'Meat and fish',
    'Dairy',
    'Spices and condiments',
    'Drinks',
    'Other',
  ];
  final index = categories.indexOf(key);
  return index < 0 ? key : s.tr(sr[index], en[index]);
}

IconData categoryIcon(String key) => switch (key) {
  'fridge' => Icons.kitchen_outlined,
  'freezer' => Icons.ac_unit,
  'pantry' => Icons.inventory_2_outlined,
  'produce' => Icons.eco_outlined,
  'meat' => Icons.set_meal_outlined,
  'dairy' => Icons.egg_outlined,
  'spices' => Icons.grass_outlined,
  'drinks' => Icons.local_drink_outlined,
  _ => Icons.category_outlined,
};
IconData slotIcon(String key) => switch (key) {
  'breakfast' => Icons.wb_sunny_outlined,
  'lunch' => Icons.restaurant_outlined,
  'dinner' => Icons.nightlight_outlined,
  _ => Icons.apple_outlined,
};
const cuisines = [
  'serbian',
  'mediterranean',
  'italian',
  'greek',
  'mexican',
  'french',
  'indian',
  'asian',
  'international',
];
String cuisineLabel(KitchenStore s, String key) {
  const sr = [
    'Srpska',
    'Mediteranska',
    'Italijanska',
    'Grčka',
    'Meksička',
    'Francuska',
    'Indijska',
    'Azijska',
    'Internacionalna',
  ];
  const en = [
    'Serbian',
    'Mediterranean',
    'Italian',
    'Greek',
    'Mexican',
    'French',
    'Indian',
    'Asian',
    'International',
  ];
  final index = cuisines.indexOf(key);
  return index < 0 ? key : s.tr(sr[index], en[index]);
}

String difficultyLabel(KitchenStore s, String key) => switch (key) {
  'medium' => s.tr('Srednje', 'Moderate'),
  'advanced' => s.tr('Zahtevno', 'Advanced'),
  _ => s.tr('Lako', 'Easy'),
};
String allergenLabel(KitchenStore s, String key) {
  const sr = [
    'gluten',
    'mleko',
    'jaja',
    'soja',
    'riba',
    'orašasti plodovi',
    'kikiriki',
    'susam',
    'senf',
    'celer',
    'rakovi',
    'sulfiti',
    'lupina',
    'mekušci',
  ];
  final index = allergens.indexOf(key);
  return index < 0 ? key : s.tr(sr[index], key);
}

String equipmentLabel(KitchenStore s, String key) {
  const names = <String, (String, String)>{
    'pan': ('tiganj', 'skillet'),
    'pot': ('šerpa', 'pot'),
    'bowl': ('činija', 'bowl'),
    'oven': ('rerna', 'oven'),
    'tray': ('pleh', 'baking tray'),
    'fridge': ('frižider', 'refrigerator'),
    'board': ('daska', 'cutting board'),
    'blender': ('mikser', 'blender'),
    'grater': ('rende', 'grater'),
    'toaster': ('toster', 'toaster'),
  };
  final entry = names[key];
  return entry == null ? key : s.tr(entry.$1, entry.$2);
}

String matchLabel(KitchenStore s, MatchResult value) => switch (value.status) {
  'ready' => s.tr('Spremno za kuvanje', 'Ready to cook'),
  'almost' => s.tr('Skoro spremno', 'Almost ready'),
  _ => s.tr('Potrebna kupovina', 'Requires shopping'),
};
String clockText(DateTime date) =>
    '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
String friendlyDate(KitchenStore s, DateTime date, {bool short = false}) {
  const weekdaysSr = [
    'Ponedeljak',
    'Utorak',
    'Sreda',
    'Četvrtak',
    'Petak',
    'Subota',
    'Nedelja',
  ];
  const weekdaysEn = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  const monthsSr = [
    'jan',
    'feb',
    'mar',
    'apr',
    'maj',
    'jun',
    'jul',
    'avg',
    'sep',
    'okt',
    'nov',
    'dec',
  ];
  const monthsEn = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final weekday = s.tr(
    weekdaysSr[date.weekday - 1],
    weekdaysEn[date.weekday - 1],
  );
  final month = s.tr(monthsSr[date.month - 1], monthsEn[date.month - 1]);
  return short ? '${date.day}. $month' : '$weekday, ${date.day}. $month';
}

class PageBody extends StatelessWidget {
  const PageBody({required this.children, super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final padding = box.maxWidth >= 900
          ? 36.0
          : box.maxWidth >= 600
          ? 25.0
          : 16.0;
      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(padding, 26, padding, 34),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1330),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      );
    },
  );
}

class PageHeading extends StatelessWidget {
  const PageHeading(
    this.title, {
    this.detail,
    this.actions = const [],
    super.key,
  });
  final String title;
  final String? detail;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 19),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.headlineLarge),
          if (detail != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                detail!,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (actions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Wrap(spacing: 8, runSpacing: 8, children: actions),
            ),
        ],
      ),
    );
  }
}

class SectionHeading extends StatelessWidget {
  const SectionHeading(this.title, {this.action, super.key});
  final String title;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 11),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      children: [
        Text(
          title,
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        ?action,
      ],
    ),
  );
}

class KitchenPanel extends StatelessWidget {
  const KitchenPanel({
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color,
    super.key,
  });
  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(20);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .035),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Material(
        color: color ?? theme.colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class ResponsiveCards extends StatelessWidget {
  const ResponsiveCards({
    required this.children,
    this.minCard = 250,
    this.maxColumns = 3,
    super.key,
  });
  final List<Widget> children;
  final double minCard;
  final int maxColumns;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 14.0;
      final count = math.min(
        maxColumns,
        math.max(1, ((box.maxWidth + gap) / (minCard + gap)).floor()),
      );
      final width = (box.maxWidth - gap * (count - 1)) / count;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: children
            .map((child) => SizedBox(width: width, child: child))
            .toList(),
      );
    },
  );
}

class LabelPill extends StatelessWidget {
  const LabelPill(this.label, {this.icon, this.attention = false, super.key});
  final String label;
  final IconData? icon;
  final bool attention;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = attention
        ? theme.colorScheme.tertiaryContainer
        : theme.colorScheme.primaryContainer;
    final text = attention
        ? theme.colorScheme.onTertiaryContainer
        : theme.colorScheme.onPrimaryContainer;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: text),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: text,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class RecipePhoto extends StatelessWidget {
  const RecipePhoto(
    this.recipe, {
    this.height = 175,
    this.radius = 14,
    super.key,
  });
  final Json recipe;
  final double height;
  final double radius;
  @override
  Widget build(BuildContext context) {
    final value = asText(recipe, 'photo');
    final colors = Theme.of(context).colorScheme;
    final fallback = ColoredBox(
      color: colors.primaryContainer,
      child: Center(
        child: Icon(
          Icons.ramen_dining_rounded,
          size: 47,
          color: colors.onPrimaryContainer,
        ),
      ),
    );
    Widget picture = fallback;
    if (value.startsWith('assets/photos/')) {
      picture = Image.asset(
        value,
        fit: BoxFit.cover,
        width: double.infinity,
        height: height,
        errorBuilder: (_, _, _) => fallback,
      );
    } else if (value.startsWith('base64:')) {
      try {
        picture = Image.memory(
          base64Decode(value.substring(7)),
          cacheWidth: 1200,
          fit: BoxFit.cover,
          width: double.infinity,
          height: height,
          errorBuilder: (_, _, _) => fallback,
        );
      } on FormatException {
        picture = fallback;
      }
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(width: double.infinity, height: height, child: picture),
    );
  }
}

Widget emptyPanel(
  BuildContext context,
  IconData icon,
  String title, {
  String? detail,
  Widget? action,
}) => KitchenPanel(
  child: Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      children: [
        Icon(icon, size: 33, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: 8),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (detail != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(detail, textAlign: TextAlign.center),
          ),
        if (action != null)
          Padding(padding: const EdgeInsets.only(top: 12), child: action),
      ],
    ),
  ),
);

void notifyUser(BuildContext context, String message) {
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(SnackBar(content: Text(message)));
}

Future<bool> runChange(
  BuildContext context,
  KitchenStore store,
  Future<void> Function() action, {
  String? success,
  String? error,
}) async {
  try {
    await action();
    if (context.mounted && success != null) notifyUser(context, success);
    return true;
  } catch (_) {
    if (context.mounted) {
      notifyUser(
        context,
        error ??
            store.tr(
              'Promena nije sačuvana. Proveri podatke i pokušaj ponovo.',
              'The change could not be saved. Check the values and try again.',
            ),
      );
    }
    return false;
  }
}

Future<bool> confirm(
  BuildContext context,
  KitchenStore s,
  String title,
  String body, {
  String? label,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.tr('Otkaži', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(label ?? s.tr('Potvrdi', 'Confirm')),
          ),
        ],
      ),
    ) ??
    false;

Future<String?> promptText(
  BuildContext context,
  KitchenStore s,
  String title,
  String label, {
  String initial = '',
  bool secret = false,
  TextInputType? keyboardType,
}) async {
  final controller = TextEditingController(text: initial);
  try {
    return await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          obscureText: secret,
          keyboardType: keyboardType,
          decoration: InputDecoration(labelText: label),
          onSubmitted: (_) => Navigator.pop(dialog, controller.text.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(s.tr('Otkaži', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, controller.text.trim()),
            child: Text(s.tr('Sačuvaj', 'Save')),
          ),
        ],
      ),
    );
  } finally {
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
  }
}
