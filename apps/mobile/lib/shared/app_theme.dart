import 'package:flutter/material.dart';

abstract final class AppPalette {
  static const canvas = Color(0xfff4f3ef);
  static const surface = Color(0xffffffff);
  static const surfaceSoft = Color(0xfffaf9f6);
  static const ink = Color(0xff202522);
  static const inkSoft = Color(0xff5d655f);
  static const inkFaint = Color(0xff777e78);
  static const line = Color(0xffe2e3dd);
  static const lineStrong = Color(0xffc9cdc5);
  static const roast = Color(0xff315b49);
  static const roastDeep = Color(0xff244938);
  static const crema = Color(0xffeaf1ec);
  static const cremaDark = Color(0xffdce8df);
  static const turquoise = Color(0xff1aa49b);
  static const warning = Color(0xff8a5a12);
  static const warningBg = Color(0xfffff4dc);
  static const danger = Color(0xffa3372b);
  static const dangerBg = Color(0xfffbecea);
  static const success = Color(0xff276447);
  static const successBg = Color(0xffe9f4ed);
  static const blue = Color(0xff4b5e8c);
  static const blueBg = Color(0xffedf0f8);
}

class CafePageTransitionsBuilder extends PageTransitionsBuilder {
  const CafePageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;

    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, .025),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}

ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppPalette.roast,
    primary: AppPalette.roast,
    secondary: AppPalette.turquoise,
    surface: AppPalette.surface,
    error: AppPalette.danger,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppPalette.canvas,
    fontFamily: 'Roboto',
  );

  return base.copyWith(
    materialTapTargetSize: MaterialTapTargetSize.padded,
    dialogTheme: DialogThemeData(
      backgroundColor: AppPalette.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: const BorderSide(color: AppPalette.line),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppPalette.surface,
      modalBackgroundColor: AppPalette.surface,
      surfaceTintColor: Colors.transparent,
      modalElevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: BorderSide(color: AppPalette.line),
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: CafePageTransitionsBuilder(),
        TargetPlatform.iOS: CafePageTransitionsBuilder(),
        TargetPlatform.linux: CafePageTransitionsBuilder(),
        TargetPlatform.macOS: CafePageTransitionsBuilder(),
        TargetPlatform.windows: CafePageTransitionsBuilder(),
      },
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppPalette.canvas,
      foregroundColor: AppPalette.ink,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: AppPalette.ink,
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -.55,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppPalette.surface,
      indicatorColor: AppPalette.crema,
      indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      elevation: 0,
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
          )),
    ),
    navigationRailTheme: const NavigationRailThemeData(
      backgroundColor: AppPalette.surface,
      indicatorColor: AppPalette.crema,
      indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      selectedIconTheme: IconThemeData(color: AppPalette.roast),
      unselectedIconTheme: IconThemeData(color: AppPalette.inkFaint),
      labelType: NavigationRailLabelType.all,
      groupAlignment: -.45,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppPalette.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: const BorderSide(color: AppPalette.lineStrong),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: const BorderSide(color: AppPalette.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: const BorderSide(color: AppPalette.roast, width: 1.5),
      ),
      hintStyle: const TextStyle(color: AppPalette.inkFaint, fontSize: 13),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
    ),
    popupMenuTheme: PopupMenuThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        ),
      ),
    ),
    datePickerTheme: DatePickerThemeData(
      shape: const RoundedRectangleBorder(),
      rangePickerShape: const RoundedRectangleBorder(),
      dayShape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
      yearShape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
      weekdayStyle: const TextStyle(color: AppPalette.inkSoft),
    ),
    timePickerTheme: TimePickerThemeData(
      shape: const RoundedRectangleBorder(),
      dayPeriodShape: const RoundedRectangleBorder(),
      hourMinuteShape: const RoundedRectangleBorder(),
    ),
    searchBarTheme: SearchBarThemeData(
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      ),
    ),
    searchViewTheme: SearchViewThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
    ),
    dividerTheme: const DividerThemeData(color: AppPalette.line, thickness: 1),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppPalette.ink,
      contentTextStyle: const TextStyle(color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      showCloseIcon: true,
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    ),
    cardTheme: CardThemeData(
      color: AppPalette.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: const BorderSide(color: AppPalette.line),
      ),
    ),
  );
}
