import 'app_language.dart';

class UserSettings {
  UserSettings({
    required this.appLanguage,
    required this.hiddenSubjects,
    required this.additionalScheduleIds,
  });

  final AppLanguage appLanguage;
  final Set<String> hiddenSubjects;
  final Set<int> additionalScheduleIds;
}
