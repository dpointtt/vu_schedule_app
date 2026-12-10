import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'app_language.dart';

class StorageService {
  StorageService._();

  static const String appLanguage = 'appLanguage';
  static const String hiddenSubjectsKey = 'hiddenSubjects';
  static const String additionalScheduleIdsKey = 'additionalScheduleIds';

  static Future<SharedPreferences> _prefs() {
    return SharedPreferences.getInstance();
  }

  static Future<AppLanguage> getAppLanguage() async {
    final prefs = await _prefs();

    final value = prefs.getString(appLanguage);

    if (value == null) {
      return AppLanguage.lithuanian;
    }

    try {
      return AppLanguage.fromJson(jsonDecode(value) as Map<String, dynamic>);
    } catch (_) {
      return AppLanguage.lithuanian;
    }
  }

  static Future<void> setLanguage(AppLanguage value) async {
    final prefs = await _prefs();

    await prefs.setString(appLanguage, jsonEncode(value.toJson()));
  }

  static Future<Set<String>> getHiddenSubjects() async {
    final prefs = await _prefs();
    return (prefs.getStringList(hiddenSubjectsKey) ?? const <String>[]).toSet();
  }

  static Future<void> setHiddenSubjects(Set<String> subjects) async {
    final prefs = await _prefs();
    await prefs.setStringList(hiddenSubjectsKey, subjects.toList());
  }

  static Future<Set<int>> getAdditionalScheduleIds() async {
    final prefs = await _prefs();
    return (prefs.getStringList(additionalScheduleIdsKey) ?? const <String>[])
        .map(int.tryParse)
        .whereType<int>()
        .toSet();
  }

  static Future<void> setAdditionalScheduleIds(Set<int> ids) async {
    final prefs = await _prefs();
    await prefs.setStringList(
      additionalScheduleIdsKey,
      ids.map((id) => id.toString()).toList(),
    );
  }
}
