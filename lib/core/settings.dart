import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Identifiant du serveur Discord ouvert par la tuile « Discord ».
/// À renseigner ici pour avoir une valeur par défaut (modifiable aussi dans Réglages).
const String kDefaultDiscordServerId = '1378749282177515722';

/// Date de début de notre histoire (compteur de l'accueil).
final DateTime kTogetherSince = DateTime.utc(2017, 6, 1);

/// Appli d'agenda ouverte par la tuile « Agenda ».
enum CalendarApp {
  google('Google Agenda', 'com.google.android.calendar', null),
  outlook('Outlook', 'com.microsoft.office.outlook', 'ms-outlook://events');

  const CalendarApp(this.label, this.package, this.deepLink);

  final String label;
  final String package;

  /// Lien ouvrant directement la vue agenda (Outlook s'ouvre sinon sur les mails).
  final String? deepLink;
}

/// Qui utilise ce téléphone (pour les applis partagées du couple).
enum Person {
  axel('Axel'),
  lena('Léna');

  const Person(this.label);
  final String label;

  Person get other => this == axel ? lena : axel;
}

/// Couleur de base par défaut (vert sauge doux).
const int kDefaultSeedColor = 0xFF6B8E7F;

/// Couleurs proposées dans les Réglages (tons doux et sobres).
const List<Color> kSeedChoices = <Color>[
  Color(0xFF6B8E7F), // sauge
  Color(0xFF7C93B0), // bleu brume
  Color(0xFF8E7CB3), // lavande
  Color(0xFFB07C8E), // vieux rose
  Color(0xFFC49A6C), // sable
  Color(0xFFB5715D), // terre cuite
  Color(0xFF5E9CA0), // lagon
  Color(0xFF7A7F87), // ardoise
];

const String _kSeedColorKey = 'settings.seedColor';
const String _kThemeModeKey = 'settings.themeMode';
const String _kDiscordKey = 'settings.discordServerId';
const String _kHiddenTilesKey = 'settings.hiddenTiles';
const String _kCalendarKey = 'settings.calendarApp';
const String _kMeKey = 'settings.me';
const String _kFavoritesKey = 'settings.favorites';
const String _kBabyBirthKey = 'settings.babyBirth';
const String _kBabyNameKey = 'settings.babyName';

class AppSettings extends ChangeNotifier {
  AppSettings._(
    this._prefs, {
    required int seedColor,
    required ThemeMode themeMode,
    required String discordServerId,
    required List<String> hiddenTiles,
    required List<String> favorites,
    required CalendarApp calendarApp,
    required Person? me,
  })  : _seedColor = seedColor,
        _themeMode = themeMode,
        _discordServerId = discordServerId,
        _hiddenTiles = hiddenTiles,
        _favorites = favorites,
        _calendarApp = calendarApp,
        _me = me;

  final SharedPreferences _prefs;

  int _seedColor;
  ThemeMode _themeMode;
  String _discordServerId;
  List<String> _hiddenTiles;
  List<String> _favorites;
  CalendarApp _calendarApp;
  Person? _me;

  /// Charge les réglages depuis le stockage local.
  static Future<AppSettings> load() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return AppSettings._(
      prefs,
      seedColor: prefs.getInt(_kSeedColorKey) ?? kDefaultSeedColor,
      themeMode: _themeModeFromString(prefs.getString(_kThemeModeKey)),
      discordServerId:
          prefs.getString(_kDiscordKey) ?? kDefaultDiscordServerId,
      hiddenTiles: List<String>.of(
        prefs.getStringList(_kHiddenTilesKey) ?? const <String>[],
      ),
      favorites: List<String>.of(
        prefs.getStringList(_kFavoritesKey) ?? const <String>[],
      ),
      calendarApp: CalendarApp.values.firstWhere(
        (CalendarApp c) => c.name == prefs.getString(_kCalendarKey),
        orElse: () => CalendarApp.google,
      ),
      me: Person.values.where((Person p) => p.name == prefs.getString(_kMeKey)).firstOrNull,
    );
  }

  // ---- Naissance du bébé (partagée entre les deux téléphones) ----

  /// Date et heure de naissance (heure locale), null tant que bébé n'est pas né.
  DateTime? get babyBirth {
    final String? s = _prefs.getString(_kBabyBirthKey);
    return s == null ? null : DateTime.tryParse(s);
  }

  String get babyName => _prefs.getString(_kBabyNameKey) ?? '';

  /// Format partagé : couples/{code}.baby.
  Map<String, Object?> get baby => <String, Object?>{
        'birth': babyBirth?.toIso8601String(),
        'name': babyName,
      };

  /// Appelé quand la naissance est modifiée ici (pour l'autre téléphone).
  void Function(Map<String, Object?> baby)? onBabyEdited;

  Future<void> setBaby(DateTime? birth, String name, {bool edited = true}) async {
    final Map<String, Object?> before = baby;
    if (birth == null) {
      await _prefs.remove(_kBabyBirthKey);
    } else {
      await _prefs.setString(_kBabyBirthKey, birth.toIso8601String());
    }
    if (name.trim().isEmpty) {
      await _prefs.remove(_kBabyNameKey);
    } else {
      await _prefs.setString(_kBabyNameKey, name.trim());
    }
    final Map<String, Object?> after = baby;
    if (before['birth'] == after['birth'] && before['name'] == after['name']) return;
    notifyListeners();
    if (edited) onBabyEdited?.call(after);
  }

  /// Relit les réglages (après une restauration depuis la sauvegarde).
  Future<void> reload() async {
    await _prefs.reload();
    final AppSettings fresh = await load();
    _seedColor = fresh._seedColor;
    _themeMode = fresh._themeMode;
    _discordServerId = fresh._discordServerId;
    _hiddenTiles = fresh._hiddenTiles;
    _favorites = fresh._favorites;
    _calendarApp = fresh._calendarApp;
    _me = fresh._me;
    notifyListeners();
  }

  static ThemeMode _themeModeFromString(String? value) {
    switch (value) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  static String _themeModeToString(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return 'light';
      case ThemeMode.dark:
        return 'dark';
      case ThemeMode.system:
        return 'system';
    }
  }

  int get seedColor => _seedColor;
  ThemeMode get themeMode => _themeMode;
  String get discordServerId => _discordServerId;
  List<String> get hiddenTiles => List<String>.unmodifiable(_hiddenTiles);

  CalendarApp get calendarApp => _calendarApp;

  /// null tant que la personne n'a pas choisi dans les Réglages.
  Person? get me => _me;

  Future<void> setMe(Person value) async {
    if (value == _me) return;
    _me = value;
    notifyListeners();
    await _prefs.setString(_kMeKey, value.name);
  }

  bool isHidden(String id) => _hiddenTiles.contains(id);

  /// Applis favorites, dans l'ordre où elles ont été ajoutées.
  List<String> get favorites => List<String>.unmodifiable(_favorites);
  bool isFavorite(String id) => _favorites.contains(id);

  Future<void> toggleFavorite(String id) async {
    _favorites = _favorites.contains(id)
        ? _favorites.where((String e) => e != id).toList()
        : <String>[..._favorites, id];
    notifyListeners();
    await _prefs.setStringList(_kFavoritesKey, _favorites);
  }

  Future<void> setCalendarApp(CalendarApp value) async {
    if (value == _calendarApp) return;
    _calendarApp = value;
    notifyListeners();
    await _prefs.setString(_kCalendarKey, value.name);
  }

  Future<void> setSeedColor(int value) async {
    if (value == _seedColor) return;
    _seedColor = value;
    notifyListeners();
    await _prefs.setInt(_kSeedColorKey, value);
  }

  Future<void> setThemeMode(ThemeMode value) async {
    if (value == _themeMode) return;
    _themeMode = value;
    notifyListeners();
    await _prefs.setString(_kThemeModeKey, _themeModeToString(value));
  }

  Future<void> setDiscordServerId(String value) async {
    final String trimmed = value.trim();
    if (trimmed == _discordServerId) return;
    _discordServerId = trimmed;
    notifyListeners();
    await _prefs.setString(_kDiscordKey, trimmed);
  }

  Future<void> hideTile(String id) async {
    if (_hiddenTiles.contains(id)) return;
    _hiddenTiles = <String>[..._hiddenTiles, id];
    notifyListeners();
    await _prefs.setStringList(_kHiddenTilesKey, _hiddenTiles);
  }

  Future<void> showTile(String id) async {
    if (!_hiddenTiles.contains(id)) return;
    _hiddenTiles = _hiddenTiles.where((String e) => e != id).toList();
    notifyListeners();
    await _prefs.setStringList(_kHiddenTilesKey, _hiddenTiles);
  }
}
