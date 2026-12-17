import 'package:flutter/material.dart';

/// A paleta do admin do Fluux (Porcelana, Azul Mergulho e Mandarina, 60/30/10), com os valores do `globals.css`. A
/// Mandarina é só preenchimento de ação, sempre com o texto escuro (`onAcao`): com branco ela não passa no contraste.
abstract final class Cores {
  static const pagina = Color(0xFFEDF3F2);
  static const superficie = Color(0xFFFCFEFD);
  static const afundado = Color(0xFFE4ECEB);
  static const borda = Color(0xFFD3DFDD);

  static const estrutura = Color(0xFF0B5D7A);
  static const estruturaSuave = Color(0xFFDCEBEF);
  static const estruturaSuaveTinta = Color(0xFF0B4A61);

  static const acao = Color(0xFFFF8C42);
  static const acaoHover = Color(0xFFF57A2C);
  static const onAcao = Color(0xFF0E2730);

  static const tinta = Color(0xFF0E2730);
  static const tinta2 = Color(0xFF26424C);
  static const tinta3 = Color(0xFF4F6870);
  static const tinta4 = Color(0xFF5A7179);

  static const sucesso = Color(0xFF1F7A5C);
  static const sucessoSuave = Color(0xFFE1F0EA);
  static const sucessoTinta = Color(0xFF14523E);
  static const alerta = Color(0xFFB37400);
  static const alertaSuave = Color(0xFFFBEFD8);
  static const alertaTinta = Color(0xFF7A5000);
  static const perigo = Color(0xFFB3261E);
  static const perigoSuave = Color(0xFFFAE3E1);
}

ThemeData temaDoFluux() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: Cores.estrutura,
      primary: Cores.estrutura,
      onPrimary: Colors.white,
      secondary: Cores.acao,
      onSecondary: Cores.onAcao,
      surface: Cores.superficie,
      onSurface: Cores.tinta,
      error: Cores.perigo,
    ),
    scaffoldBackgroundColor: Cores.pagina,
    fontFamily: 'Segoe UI',
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: Cores.tinta, displayColor: Cores.tinta),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Cores.acao,
        foregroundColor: Cores.onAcao,
        minimumSize: const Size(0, 44),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Cores.estrutura,
        side: const BorderSide(color: Cores.borda),
        minimumSize: const Size(0, 44),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: Cores.tinta3, minimumSize: const Size(0, 40)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Cores.superficie,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Cores.borda)),
      enabledBorder:
          OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Cores.borda)),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Cores.estrutura, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : Cores.tinta4),
      trackColor:
          WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Cores.estrutura : Cores.afundado),
    ),
  );
}
